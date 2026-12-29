import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/utils/config_archive.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:hive_ce/hive.dart';

Uint8List fixture([List<ArchiveFile> additional = const []]) {
  final archive = Archive()
    ..add(
      ArchiveFile.string(
        'meta.json',
        jsonEncode({
          'type': 'data_archive',
          'formatVersion': 65536,
          'appName': 'synthetic foreign app',
        }),
      ),
    );
  for (final entry in additional) {
    archive.add(entry);
  }
  return Uint8List.fromList(ZipEncoder().encodeBytes(archive));
}

int findHeader(
  Uint8List zip,
  int signature,
  int lengthOffset,
  int nameOffset,
  String name,
) {
  final data = ByteData.sublistView(zip);
  for (var i = 0; i + nameOffset + name.length <= zip.length; i++) {
    if (data.getUint32(i, Endian.little) != signature ||
        data.getUint16(i + lengthOffset, Endian.little) != name.length) {
      continue;
    }
    if (utf8.decode(
          zip.sublist(i + nameOffset, i + nameOffset + name.length),
          allowMalformed: true,
        ) ==
        name) {
      return i;
    }
  }
  throw StateError('header not found');
}

Future<void> rejectBeforeWarning(Uint8List bytes) async {
  var warnings = 0;
  await expectLater(
    ConfigArchive.import(
      bytes,
      onWarning: (_) async {
        warnings++;
        return false;
      },
    ),
    throwsA(anything),
  );
  expect(warnings, 0);
}

void main() {
  test('valid unknown regular file preserves warning cancellation', () async {
    var warnings = 0;
    final result = await ConfigArchive.import(
      fixture([ArchiveFile.string('future.json', '{}')]),
      onWarning: (_) async {
        warnings++;
        return false;
      },
    );
    expect(result, isNull);
    expect(warnings, 1);
  });

  test('aggregate declared size includes unknown file and metadata', () async {
    final bytes = fixture([ArchiveFile.string('future.json', '{}')]);
    final data = ByteData.sublistView(bytes);
    final local = findHeader(bytes, 0x04034b50, 26, 30, 'future.json');
    final central = findHeader(bytes, 0x02014b50, 28, 46, 'future.json');
    data
      ..setUint32(local + 22, 64 * 1024 * 1024, Endian.little)
      ..setUint32(central + 24, 64 * 1024 * 1024, Endian.little);
    await rejectBeforeWarning(bytes);
  });

  test(
    'duplicate central names cannot silently overwrite prior entry',
    () async {
      final bytes = fixture([
        ArchiveFile.string('first.json', '{}'),
        ArchiveFile.string('other.json', '{}'),
      ]);
      final local = findHeader(bytes, 0x04034b50, 26, 30, 'other.json');
      final central = findHeader(bytes, 0x02014b50, 28, 46, 'other.json');
      bytes
        ..setRange(local + 30, local + 40, utf8.encode('first.json'))
        ..setRange(central + 46, central + 56, utf8.encode('first.json'));
      await rejectBeforeWarning(bytes);
    },
  );

  test('symlink rejected before metadata warning', () async {
    final bytes = fixture([ArchiveFile.string('future.json', 'demo')]);
    final data = ByteData.sublistView(bytes);
    final central = findHeader(bytes, 0x02014b50, 28, 46, 'future.json');
    data
      ..setUint16(central + 4, (3 << 8) | 20, Endian.little)
      ..setUint32(central + 38, 0xa1ff << 16, Endian.little);
    await rejectBeforeWarning(bytes);
  });

  test('corrupt later recognized entry rejected before warning', () async {
    final bytes = fixture([ArchiveFile.string('search.json', '["demo"]')]);
    final data = ByteData.sublistView(bytes);
    final local = findHeader(bytes, 0x04034b50, 26, 30, 'search.json');
    final extraLength = data.getUint16(local + 28, Endian.little);
    final nameLength = data.getUint16(local + 26, Endian.little);
    bytes[local + 30 + nameLength + extraLength] ^= 0xff;
    await rejectBeforeWarning(bytes);
  });

  test(
    'malformed recognized JSON rejected before any warning or writes',
    () async {
      await rejectBeforeWarning(
        fixture([
          ArchiveFile.string('search.json', '{not-json'),
        ]),
      );
    },
  );

  group('actual temporary settings boxes', () {
    late Directory dir;
    setUpAll(() async {
      dir = await Directory.systemTemp.createTemp(
        'pili-config-archive-fixture-',
      );
      Hive.init(dir.path);
      GStorage.setting = await Hive.openBox<dynamic>('setting');
      GStorage.video = await Hive.openBox<dynamic>('video');
    });
    tearDownAll(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });
    setUp(() async {
      await GStorage.setting.clear();
      await GStorage.video.clear();
      await GStorage.setting.put('fixture', 'old-setting');
      await GStorage.video.put('fixture', 'old-video');
    });
    ArchiveFile newSettings() => ArchiveFile.string(
      'setting.json',
      '{"setting":{"fixture":"new-setting"},"video":{"fixture":"new-video"}}',
    );

    test('valid archive imports both boxes', () async {
      final result = await ConfigArchive.import(
        fixture([newSettings()]),
        onWarning: (_) async => true,
      );
      expect(result, '');
      expect(GStorage.setting.get('fixture'), 'new-setting');
      expect(GStorage.video.get('fixture'), 'new-video');
    });
    test('later corrupt JSON cannot partially import valid settings', () async {
      await expectLater(
        ConfigArchive.import(
          fixture([newSettings(), ArchiveFile.string('search.json', '{bad')]),
          onWarning: (_) async => true,
        ),
        throwsA(anything),
      );
      expect(GStorage.setting.get('fixture'), 'old-setting');
      expect(GStorage.video.get('fixture'), 'old-video');
    });
  });
}
