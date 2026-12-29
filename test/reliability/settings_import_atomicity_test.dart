import 'dart:io';
import 'dart:async';

import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/settings_import_transaction.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class ControlledBox extends Fake implements Box<dynamic> {
  ControlledBox(this._name, Map<dynamic, dynamic> initial)
    : contents = Map.of(initial);
  final String _name;
  final Map<dynamic, dynamic> contents;
  bool failNextPut = false, failEveryPut = false, failNextDelete = false;
  Completer<void>? writeGate;
  final firstWrite = Completer<void>();
  @override
  String get name => _name;
  @override
  Iterable<dynamic> get keys => contents.keys;
  @override
  Map<dynamic, dynamic> toMap() => Map.of(contents);
  @override
  Future<void> putAll(Map<dynamic, dynamic> entries) async {
    if (!firstWrite.isCompleted) firstWrite.complete();
    await writeGate?.future;
    contents.addAll(entries);
    if (failNextPut || failEveryPut) {
      failNextPut = false;
      throw StateError('fixture put failed');
    }
  }

  @override
  Future<void> deleteAll(Iterable<dynamic> keys) async {
    for (final key in keys) {
      contents.remove(key);
    }
    if (failNextDelete) {
      failNextDelete = false;
      throw StateError('fixture delete failed');
    }
  }
}

void main() {
  late Directory dir;
  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp(
      'pili-settings-import-fixture-',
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
    await GStorage.setting.put('fixture-settings', 'old-setting');
    await GStorage.video.put('fixture-video', 'old-video');
  });
  void expectOriginal() {
    expect(GStorage.setting.toMap(), {'fixture-settings': 'old-setting'});
    expect(GStorage.video.toMap(), {'fixture-video': 'old-video'});
  }

  test('missing video section cannot clear either settings box', () async {
    await expectLater(
      GStorage.importAllJsonSettings({
        'setting': {'new': 'value'},
      }),
      throwsA(anything),
    );
    expectOriginal();
  });
  test(
    'malformed video section cannot modify the valid setting section',
    () async {
      await expectLater(
        GStorage.importAllJsonSettings({
          'setting': {'new': 'value'},
          'video': [],
        }),
        throwsA(anything),
      );
      expectOriginal();
    },
  );
  test('non-JSON nested value is rejected before any mutation', () async {
    await expectLater(
      GStorage.importAllJsonSettings({
        'setting': {
          'new': {1: 'bad key'},
        },
        'video': {'new-video': 'value'},
      }),
      throwsA(anything),
    );
    expectOriginal();
  });
  test('valid settings import replaces previous keys in both boxes', () async {
    await GStorage.importAllJsonSettings({
      'setting': {
        'new-setting': [
          true,
          5,
          null,
          {'key': 'value'},
        ],
      },
      'video': {'new-video': 42},
    });
    expect(GStorage.setting.toMap(), {
      'new-setting': [
        true,
        5,
        null,
        {'key': 'value'},
      ],
    });
    expect(GStorage.video.toMap(), {'new-video': 42});
  });
  test('second box write failure restores both snapshots', () async {
    final a = ControlledBox('setting', {'old': 'one'});
    final b = ControlledBox('video', {'old': 'two'})..failNextPut = true;
    final importer = SettingsImportTransaction();
    await expectLater(
      importer.apply(a, b, {
        'setting': {'new': 1},
        'video': {'new': 2},
      }),
      throwsA(
        isA<SettingsImportException>().having(
          (e) => e.rollbackFailed,
          'rollback failed',
          false,
        ),
      ),
    );
    expect(a.toMap(), {'old': 'one'});
    expect(b.toMap(), {'old': 'two'});
  });
  test('delete failure restores original keys and values', () async {
    final a = ControlledBox('setting', {'old': 'one'})..failNextDelete = true;
    final b = ControlledBox('video', {'old': 'two'});
    await expectLater(
      SettingsImportTransaction().apply(a, b, {
        'setting': {'new': 1},
        'video': {'new': 2},
      }),
      throwsA(isA<SettingsImportException>()),
    );
    expect(a.toMap(), {'old': 'one'});
    expect(b.toMap(), {'old': 'two'});
  });
  test(
    'persistent rollback failure is reported rather than claiming restored',
    () async {
      final a = ControlledBox('setting', {'old': 'one'});
      final b = ControlledBox('video', {'old': 'two'})..failEveryPut = true;
      await expectLater(
        SettingsImportTransaction().apply(a, b, {
          'setting': {'new': 1},
          'video': {'new': 2},
        }),
        throwsA(
          isA<SettingsImportException>().having(
            (e) => e.rollbackFailures,
            'rollback failures',
            ['video'],
          ),
        ),
      );
      expect(a.toMap(), {'old': 'one'});
    },
  );
  test('overlapping imports serialize and queued input is cloned', () async {
    final a = ControlledBox('setting', {'old': 'one'})
      ..writeGate = Completer<void>();
    final b = ControlledBox('video', {'old': 'two'});
    final importer = SettingsImportTransaction();
    final first = importer.apply(a, b, {
      'setting': {'first': 1},
      'video': {'first': 2},
    });
    await a.firstWrite.future;
    final nested = <dynamic>[3];
    final second = importer.apply(a, b, {
      'setting': {'second': nested},
      'video': {'second': 4},
    });
    nested.add(99);
    expect(b.toMap(), {'old': 'two'});
    a.writeGate!.complete();
    await Future.wait([first, second]);
    expect(a.toMap(), {
      'second': [3],
    });
    expect(b.toMap(), {'second': 4});
  });
}
