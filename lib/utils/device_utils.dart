import 'dart:io' show Platform, exit;
import 'dart:ui' show AppExitResponse, AppExitType;

import 'package:PiliPlus/utils/android/bindings.g.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:flutter/services.dart' show ServicesBinding;
import 'package:flutter/widgets.dart' show WidgetsBinding, Size;
import 'package:nativeapi/nativeapi.dart' as nativeapi show Size;

abstract final class DeviceUtils {
  static final int sdkInt = AndroidHelper.sdkInt();

  static final isChromeOS = Platform.isAndroid && AndroidHelper.isChromeOS;

  static bool get isTablet {
    return size.shortestSide >= 600;
  }

  static Size get size {
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    return view.physicalSize / view.devicePixelRatio;
  }

  static String get platformName => PlatformUtils.isDesktop
      ? 'desktop'
      : isTablet
      ? 'pad'
      : 'phone';

  static Future<void> exitApp() async {
    if (Platform.isWindows) {
      final response = await ServicesBinding.instance.exitApplication(
        AppExitType.required,
      );
      if (response != AppExitResponse.exit) throw StateError('Exit cancelled');
      return;
    }
    exit(0);
  }

  // Linux 的 workArea 不含顶栏、窗口间隙与标题栏，固定 400×720 的最小
  // 尺寸会把窗口顶出屏幕（Wayland 平铺合成器尤其明显）。其余平台维持原行为。
  static nativeapi.Size get desktopMinSize => Platform.isLinux
      ? const nativeapi.Size(width: 0, height: 0)
      : Platform.isWindows
      ? const nativeapi.Size(width: 400, height: 440)
      : const nativeapi.Size(width: 400, height: 720);
}
