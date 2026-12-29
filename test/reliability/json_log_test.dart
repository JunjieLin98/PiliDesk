import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/services/logger.dart';
import 'package:PiliPlus/utils/json_file_handler.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:catcher_2/catcher_2.dart';
import 'package:flutter_test/flutter_test.dart';

Report sample() => Report(
  StateError('https://example.com/path?access_key=SYNTHETIC_TOKEN'),
  StackTrace.fromString(
    '#0      run (package:PiliPlus/utils/test.dart:10:20)\n'
    '#1      local (file:///C:/Users/SYNTHETIC_USER/test.dart:1:2)',
  ),
  DateTime.utc(2026, 12, 29),
  {'deviceName': 'SYNTHETIC_DEVICE'},
  {'access_token': 'SYNTHETIC_TOKEN'},
  {'Build Time': 'SYNTHETIC_BUILD', 'MPV Api Version': '2.5'},
  null,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late File file;
  late JsonFileHandler handler;

  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('pilidesk-log-fixture-');
    appSupportDirPath = temp.path;
    file = await LoggerUtils.getLogsPath();
    handler = (await JsonFileHandler.init())!;
  });
  tearDownAll(() async {
    await temp.delete(recursive: true);
  });

  test(
    'stored crash report excludes credentials and device identity',
    () async {
      expect(await handler.handle(sample()), isTrue);
      final raw = await file.readAsString();
      expect(raw, isNot(contains('SYNTHETIC_')));
      final json = jsonDecode(raw.trim()) as Map<String, dynamic>;
      expect(json['error'], contains('StateError'));
      expect(
        json['stackTrace'],
        contains('package:PiliPlus/utils/test.dart:10:20'),
      );
      expect(json['customParameters'], containsPair('MPV Api Version', '2.5'));
    },
  );
  test('append bounds a legacy oversized file to two MiB', () async {
    await JsonFileHandler.add((raf) async {
      await raf.truncate(0);
      await raf.setPosition(0);
      return raf.writeString(List.filled(2 * 1024 * 1024 + 1, 'x').join());
    });
    expect(await handler.handle(sample()), isTrue);
    expect(await file.length(), lessThanOrEqualTo(2 * 1024 * 1024));
  });
  test('one failed operation cannot poison later valid writes', () async {
    await expectLater(
      JsonFileHandler.add((_) async => throw StateError('synthetic failure')),
      throwsStateError,
    );
    expect(await handler.handle(sample()), isTrue);
    expect(await file.readAsString(), contains('StateError'));
  });
  test(
    'legacy and malformed history cannot leak through displayed reports',
    () async {
      await JsonFileHandler.clear();
      final old = {
        'error': 'https://example.com/?csrf=SYNTHETIC_OLD',
        'stackTrace':
            '#0      run (package:PiliPlus/utils/test.dart:10:20)\n'
            '#1      local (file:///C:/Users/SYNTHETIC_USER/test.dart:1:2)',
        'dateTime': '2026-12-29T00:00:00Z',
        'deviceParameters': {
          'username': 'SYNTHETIC_DEVICE',
          'numberOfCores': 8,
        },
        'applicationParameters': {
          'version': '0.1.0',
          'authorization': 'SYNTHETIC_AUTH',
        },
        'customParameters': {
          'Commit Hash': 'a123456',
          'session': 'SYNTHETIC_SESSION',
        },
      };
      await JsonFileHandler.add(
        (raf) => raf.writeString(
          '${jsonEncode(old)}\nmalformed SYNTHETIC_PARSE\n',
        ),
      );
      final reports = await JsonFileHandler.readReports();
      expect(reports, hasLength(2));
      expect(reports.first.error, 'Unreadable diagnostic entry omitted');
      expect(reports.last.error, 'Legacy diagnostic (message omitted)');
      expect(reports.last.stackTrace.toString(), contains('package:PiliPlus/'));
      expect(reports.last.deviceParameters, {'numberOfCores': 8});
      expect(reports.last.applicationParameters, {'version': '0.1.0'});
      expect(reports.last.customParameters, {'Commit Hash': 'a123456'});
      expect(reports.join('\n'), isNot(contains('SYNTHETIC_')));
    },
  );

  test('history reads a bounded tail and returns at most 200 records', () async {
    await JsonFileHandler.clear();
    await JsonFileHandler.add((raf) async {
      await raf.writeString(List.filled(2 * 1024 * 1024 + 1, 'x').join());
      await raf.writeString('\n');
      for (var i = 0; i < 205; i++) {
        await raf.writeString(
          '${jsonEncode({
            'error': 'StateError',
            'privacyVersion': 1,
            'dateTime': DateTime.utc(2026, 12, 29).add(Duration(seconds: i)).toIso8601String(),
          })}\n',
        );
      }
      return raf;
    });
    final reports = await JsonFileHandler.readReports();
    expect(reports, hasLength(200));
    expect(reports.first.dateTime, DateTime.utc(2026, 12, 29, 0, 3, 24));
    expect(reports.last.dateTime, DateTime.utc(2026, 12, 29, 0, 0, 5));
    expect(reports.every((r) => r.error == 'StateError'), isTrue);
  });

  test(
    'clear and subsequent append are serialized in invocation order',
    () async {
      final firstWrite = handler.handle(sample());
      final clearing = LoggerUtils.clearLogs();
      final nextWrite = handler.handle(
        Report(
          ArgumentError('SYNTHETIC'),
          null,
          DateTime.utc(2026, 12, 29),
          const {},
          const {},
          const {},
          null,
        ),
      );
      expect(await firstWrite, isTrue);
      expect(await clearing, isTrue);
      expect(await nextWrite, isTrue);
      final reports = await JsonFileHandler.readReports();
      expect(reports, hasLength(1));
      expect(reports.single.error.toString(), contains('ArgumentError'));
    },
  );
}
