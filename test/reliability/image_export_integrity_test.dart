import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/utils/cache_manager.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/image_export.dart';
import 'package:cached_network_image_ce/cached_network_image.dart'
    show DefaultCacheManager;
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as path;

import 'offline_http.dart';

class FixtureCache extends Fake implements DefaultCacheManager {
  final files = <String, File>{};
  @override
  Future<File> getSingleFile(
    String url, {
    String? key,
    Map<String, String>? headers,
  }) async {
    final file = files[url];
    if (file == null) throw StateError('synthetic cache miss');
    return file;
  }
}

class FixturePicker extends FilePickerPlatform {
  late Directory out;
  File? exact;
  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    final file = exact;
    if (file == null) return null;
    await file.writeAsBytes(bytes);
    return file.uri;
  }

  @override
  Future<Uri?> pickDirectory({
    String? dialogTitle,
    String? initialDirectory,
    AndroidOptions androidOptions = const AndroidOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => out.uri;
}

void main() {
  OfflineHttp();
  final cache = FixtureCache();
  final picker = FixturePicker();
  late Directory root;
  late Directory cacheDir;
  late FilePickerPlatform original;
  setUpAll(() {
    CacheManager.manager = cache;
    original = FilePickerPlatform.instance;
    FilePickerPlatform.instance = picker;
  });
  tearDownAll(() {
    FilePickerPlatform.instance = original;
  });
  setUp(() async {
    root = await Directory.systemTemp.createTemp('pili-image-export-fixture-');
    cacheDir = await Directory(path.join(root.path, 'cache')).create();
    picker.out = await Directory(path.join(root.path, 'out')).create();
    cache.files.clear();
    picker.exact = null;
    ImageUtils.silentDownImg = true;
  });
  tearDown(() async {
    await root.delete(recursive: true);
  });
  Future<void> mount(WidgetTester tester) async {
    await tester.pumpWidget(
      GetMaterialApp(
        builder: FlutterSmartDialog.init(),
        home: const Scaffold(body: Text('fixture')),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<File> fixture(String url, String name, String contents) async {
    final file = await File(path.join(cacheDir.path, name))
        .writeAsString(contents);
    cache.files[url] = file;
    return file;
  }

  testWidgets(
    'bulk image save preserves original cache files and existing output',
    (tester) async {
      await mount(tester);
      await tester.runAsync(() async {
        const a = 'https://fixture.invalid/a/cover.jpg';
        const b = 'https://fixture.invalid/b/COVER.jpg';
        final first = await fixture(a, 'hash1', 'image-one');
        final second = await fixture(b, 'hash2', 'image-two');
        final existing = await File(path.join(picker.out.path, 'cover.jpg'))
            .writeAsString('user-file');
        final success = await ImageUtils.downloadImg([a, b]);
        expect(success, isTrue);
        expect(first.existsSync(), isTrue);
        expect(second.existsSync(), isTrue);
        expect(await existing.readAsString(), 'user-file');
        expect(await picker.out.list().length, 3);
      });
      await tester.pump(const Duration(seconds: 4));
      SmartDialog.dismiss();
      await tester.pumpAndSettle();
    },
  );

  testWidgets('one failed fetch never deletes another shared cache original', (
    tester,
  ) async {
    await mount(tester);
    await tester.runAsync(() async {
      const a = 'https://fixture.invalid/a.png';
      final first = await fixture(a, 'hash', 'cached');
      final success = await ImageUtils.downloadImg([
        a,
        'https://fixture.invalid/missing.png',
      ]);
      expect(success, isFalse);
      // Let Future.wait cleanup finish, if the legacy code invoked it.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(first.existsSync(), isTrue);
      expect(await first.readAsString(), 'cached');
    });
    await tester.pump(const Duration(seconds: 4));
    SmartDialog.dismiss();
    await tester.pumpAndSettle();
  });

  test('Windows names and path components are sanitized', () {
    expect(ImageExport.safeName('CON.png'), '_CON.png');
    expect(ImageExport.safeName('NUL'), '_NUL');
    expect(ImageExport.safeName('lpt9.tar.gz'), '_lpt9.tar.gz');
    expect(ImageExport.safeName('CONIN\$.jpg'), '_CONIN\$.jpg');
    expect(ImageExport.safeName('a<b>c:d"e|f?g*.png'), 'a_b_c_d_e_f_g_.png');
    expect(ImageExport.safeName('../../escape.jpg'), 'escape.jpg');
    expect(ImageExport.safeName('..'), 'image');
    expect(ImageExport.safeName('photo. '), 'photo');
  });

  testWidgets('explicit save to same source path preserves its bytes', (
    tester,
  ) async {
    await mount(tester);
    await tester.runAsync(() async {
      final source = await fixture(
        'https://fixture.invalid/source.jpg',
        'hash',
        'original',
      );
      picker.exact = source;
      await ImageUtils.saveFileImg(
        filePath: source.path,
        fileName: 'source.jpg',
      );
      expect(await source.readAsString(), 'original');
    });
    await tester.pump(const Duration(seconds: 4));
    SmartDialog.dismiss();
    await tester.pumpAndSettle();
  });

  testWidgets('explicit save retains generic source, even when output exists', (
    tester,
  ) async {
    await mount(tester);
    await tester.runAsync(() async {
      final source = await fixture(
        'https://fixture.invalid/source.jpg',
        'hash',
        'original',
      );
      final output = await File(path.join(picker.out.path, 'chosen.jpg'))
          .writeAsString('old');
      picker.exact = output;
      await ImageUtils.saveFileImg(
        filePath: source.path,
        fileName: 'source.jpg',
      );
      expect(await source.readAsString(), 'original');
      expect(await output.readAsString(), 'original');
    });
    await tester.pump(const Duration(seconds: 4));
    SmartDialog.dismiss();
    await tester.pumpAndSettle();
  });
}
