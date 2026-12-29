import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/utils/font_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;
  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('pilidesk-font-fixture-');
    appSupportDirPath = root.path;
  });
  tearDownAll(() async {
    await root.delete(recursive: true);
  });

  test('custom font removal exposes a completion Future and removes only the intended file', () async {
    final font = FontUtils.fontFile;
    final peer = File.fromUri(root.uri.resolve('unrelated.bin'));
    await font.writeAsBytes([1, 2, 3]);
    await peer.writeAsBytes([4]);
    expect(await FontUtils.removeFontIfExists(), isTrue);
    expect(font.existsSync(), isFalse);
    expect(peer.readAsBytesSync(), [4]);
  });
  test(
    'custom font publication restores previous bytes if settings write fails',
    () async {
      final font = FontUtils.fontFile;
      await font.writeAsBytes([8, 9]);
      var publishes = 0;
      await expectLater(
        FontUtils.saveCustomFont(
          Uint8List.fromList([1, 2, 3]),
          publish: () {
            publishes++;
            expect(font.readAsBytesSync(), [1, 2, 3]);
            return Future<void>.error(StateError('fixture settings failure'));
          },
        ),
        throwsStateError,
      );
      expect(publishes, 1);
      expect(font.readAsBytesSync(), [8, 9]);
      expect(
        root.listSync().whereType<Directory>().where(
          (d) => d.path.contains('.pilidesk-font-'),
        ),
        isEmpty,
      );
      await FontUtils.saveCustomFont(
        Uint8List.fromList([4, 5]),
        publish: () async {
          publishes++;
          expect(font.readAsBytesSync(), [4, 5]);
        },
      );
      expect(publishes, 2);
      expect(font.readAsBytesSync(), [4, 5]);
    },
  );

  test(
    'locked Windows target does not destroy prior font or publish new settings',
    () async {
      final font = FontUtils.fontFile;
      await font.writeAsBytes([7, 8]);
      final handle = await font.open();
      var published = false;
      try {
        await expectLater(
          FontUtils.saveCustomFont(
            Uint8List.fromList([3, 4]),
            publish: () async {
              published = true;
            },
          ),
          throwsA(isA<FileSystemException>()),
        );
        expect(published, isFalse);
        expect(font.readAsBytesSync(), [7, 8]);
        expect(await FontUtils.removeFontIfExists(), isFalse);
        expect(font.readAsBytesSync(), [7, 8]);
      } finally {
        await handle.close();
      }
      expect(await FontUtils.removeFontIfExists(), isTrue);
      expect(font.existsSync(), isFalse);
    },
    skip: !Platform.isWindows,
  );
}
