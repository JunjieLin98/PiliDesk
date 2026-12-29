import 'dart:ffi';
import 'dart:io' show File;
import 'dart:typed_data';
import 'dart:ui' show loadFontFromList;

import 'package:PiliPlus/utils/android/bindings.g.dart';
import 'package:PiliPlus/utils/fontconfig.g.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:ffi/ffi.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart'
    show kDebugMode, defaultTargetPlatform, debugPrint;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:jni/jni.dart';
import 'package:path/path.dart' as path;
import 'package:synchronized/synchronized.dart';
import 'package:win32/win32.dart';

typedef AppFont = ({String? fontFamily, bool isCustom});

abstract final class FontUtils {
  static final _fonts = <String>{};
  static bool _initialized = false;

  static const kFontName = 'customFont.otf';
  static const _kFontExts = ['ttf', 'ttc', 'otf'];

  static AppFont _appFont = _initAppFont();
  static AppFont get appFont => _appFont;
  static set appFont(AppFont value) {
    assert(value.isCustom == _isCutsomFont(value.fontFamily));
    _appFont = value;
  }

  static bool _isCutsomFont(String? fontFamily) {
    return fontFamily?.contains('/') ?? false;
  }

  static AppFont _initAppFont() {
    final String? appFont = GStorage.setting.get(SettingBoxKey.appFont);
    if (_isCutsomFont(appFont)) {
      if (fontFile.existsSync()) {
        return (fontFamily: appFont, isCustom: true);
      } else {
        GStorage.setting.delete(SettingBoxKey.appFont);
        return const (fontFamily: null, isCustom: false);
      }
    } else {
      return (fontFamily: appFont, isCustom: false);
    }
  }

  static String? get fontFamily => _appFont.fontFamily;
  static bool get isCustom => _appFont.isCustom;

  static final fontFile = File(path.join(appSupportDirPath, kFontName));

  static Future<void>? init() {
    if (isCustom) {
      return _readAndLoad();
    }
    return null;
  }

  @pragma('vm:notify-debugger-on-exception')
  static Future<void> _readAndLoad() async {
    try {
      final bytes = await fontFile.readAsBytes();
      await _loadFont(bytes, fontFamily: fontFamily!);
    } catch (_) {}
  }

  static final _fontFileLock = Lock();

  /// Replace a custom font only after a complete staged write. If saving the
  /// corresponding preference fails, restore the prior file before returning.
  static Future<void> saveCustomFont(
    Uint8List bytes, {
    required Future<void> Function() publish,
  }) => _fontFileLock.synchronized(() async {
    if (bytes.isEmpty) throw const FormatException('Empty custom font');
    final target = fontFile;
    final staging = await target.parent.createTemp('.pilidesk-font-');
    final pending = File(path.join(staging.path, 'pending.otf'));
    final backup = File(path.join(staging.path, 'previous.otf'));
    bool hadPrevious = false, replaced = false, preserveBackup = false;
    try {
      await pending.writeAsBytes(bytes, flush: true);
      hadPrevious = target.existsSync();
      if (hadPrevious) await target.copy(backup.path);
      await pending.rename(target.path);
      replaced = true;
      await publish();
    } catch (_) {
      if (replaced) {
        try {
          if (hadPrevious) {
            await backup.rename(target.path);
          } else if (target.existsSync()) {
            await target.delete();
          }
        } catch (_) {
          // If an unexpected external lock blocks rollback, keep the backup
          // instead of deleting the last recoverable font.
          preserveBackup = true;
        }
      }
      rethrow;
    } finally {
      try {
        if (pending.existsSync()) await pending.delete();
        if (!preserveBackup) {
          if (backup.existsSync()) await backup.delete();
          await staging.delete();
        }
      } catch (_) {
        // Cleanup of owned staging artifacts is best effort.
      }
    }
  });

  static Future<bool> removeFontIfExists() =>
      _fontFileLock.synchronized(() async {
        try {
          if (fontFile.existsSync()) await fontFile.delete();
          return true;
        } catch (_) {
          return false;
        }
      });

  @pragma('vm:notify-debugger-on-exception')
  static Future<void> _loadFont(
    Uint8List bytes, {
    required String fontFamily,
  }) async {
    try {
      await loadFontFromList(bytes, fontFamily: fontFamily);
    } catch (_) {}
  }

  @pragma('vm:notify-debugger-on-exception')
  static Future<Map<String, Uint8List>?> pickFonts() async {
    try {
      final files = await FilePicker.pickFiles(
        type: .custom,
        allowedExtensions: _kFontExts,
      );
      if (files.isNotEmpty) {
        final Map<String, Uint8List> fonts = {};
        final now = DateTime.now().millisecondsSinceEpoch.toString();

        Future<void> loadFont(file) async {
          final name = '$now/${path.basenameWithoutExtension(file.name)}';
          final bytes = await file.readAsBytes();
          await _loadFont(bytes, fontFamily: name);
          fonts[name] = bytes;
        }

        await Future.wait(files.map(loadFont));
        return fonts;
      }
    } catch (_) {
      if (kDebugMode) rethrow;
    }
    return null;
  }

  static Set<String> getFont() {
    if (_initialized) return _fonts;
    _initialized = true;
    if (!switch (defaultTargetPlatform) {
      .android => _initAndroid(),
      .windows => _initWindows(),
      .linux => _initLinux(),
      _ => true,
    }) {
      // TODO: ios/macos CTFontManagerCopyAvailableFontFamilyNames
      SmartDialog.showToast('加载系统字体失败');
    }
    return _fonts;
  }

  static int _enumFontCallback(
    Pointer<LOGFONT> lpelfe,
    Pointer<TEXTMETRIC> lpntme,
    int fontType,
    int lParam,
  ) {
    final familyName = lpelfe.ref.lfFaceName;
    if (familyName.startsWith('@')) return 1;
    _fonts.add(lpelfe.ref.lfFaceName);
    return 1;
  }

  @pragma('vm:prefer-inline')
  static bool _initWindows() {
    final hdc = GetDC(null);

    final logfont = calloc<LOGFONT>();
    logfont.ref.lfCharSet = DEFAULT_CHARSET;
    logfont.ref.lfFaceName = '';

    try {
      final result = EnumFontFamiliesEx(
        hdc,
        logfont,
        Pointer.fromFunction(_enumFontCallback, 0),
        const LPARAM(0),
        0,
      );

      return result != 0;
    } finally {
      calloc.free(logfont);
      ReleaseDC(null, hdc);
    }
  }

  @pragma('vm:prefer-inline')
  static bool _initLinux() {
    final FontConfig fc;
    try {
      fc = FontConfig(DynamicLibrary.open('libfontconfig.so.1'));
    } catch (e) {
      if (kDebugMode) debugPrint('无法加载 Fontconfig 库: $e');
      return false;
    }

    final config = fc.FcInitLoadConfigAndFonts();
    if (config == nullptr) {
      if (kDebugMode) debugPrint('Fontconfig 初始化失败');
      return false;
    }

    final fontSet = fc.FcConfigGetFonts(config, FcSetName.FcSetSystem);
    if (fontSet == nullptr) {
      if (kDebugMode) debugPrint('无法获取系统字体集');
      fc.FcConfigDestroy(config);
      return false;
    }

    final nfont = fontSet.ref.nfont;
    final family = FC_FAMILY.toNativeUtf8().cast<Char>();
    for (int i = 0; i < nfont; i++) {
      final pattern = fontSet.ref.fonts[i];
      if (pattern == nullptr) continue;

      final outPtr = calloc<Pointer<UnsignedChar>>();

      try {
        final result = fc.FcPatternGetString(pattern, family, 0, outPtr);

        if (result == 0) {
          final strPtr = outPtr.value;
          if (strPtr != nullptr) {
            _fonts.add(strPtr.cast<Utf8>().toDartString());
          }
        }
      } finally {
        calloc.free(outPtr);
      }
    }
    calloc.free(family);
    fc.FcConfigDestroy(config);

    return true;
  }

  @pragma('vm:prefer-inline')
  static bool _initAndroid() {
    final fontFamilies = AndroidHelper.fontFamilies();
    if (fontFamilies != null) {
      try {
        final length = fontFamilies.length;
        for (var i = 0; i < length; i++) {
          _fonts.add(fontFamilies[i]!.toDartString(releaseOriginal: true));
        }
        return true;
      } finally {
        fontFamilies.release();
      }
    }
    return false;
  }
}
