import 'dart:io' show Cookie, Platform;

import 'package:PiliPlus/desktop/windows/web_session.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/services/logger.dart' show logger;
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/linux_cookie_manager.dart';
import 'package:PiliPlus/utils/path_utils.dart' show appSupportDirPath;
import 'package:PiliPlus/utils/request_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:PiliPlus/utils/web_navigation_policy.dart';
import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart' show Digest;
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as web;
import 'package:get/get.dart';
import 'package:path/path.dart' as path;

abstract final class LoginUtils {
  static final windowsWeb = WindowsWebSession<web.WebViewEnvironment>(
    create: () async {
      if (await web.WebViewEnvironment.getAvailableVersion() == null) {
        throw StateError('WebView2 unavailable');
      }
      return web.WebViewEnvironment.create(
        settings: web.WebViewEnvironmentSettings(
          userDataFolder: path.join(appSupportDirPath, 'flutter_inappwebview'),
        ),
      );
    },
    prime: (profile) => _replaceCookies(Accounts.main, profile),
  );

  static Future<void> _mobileCookieTail = Future.value();

  static Future<void> _mobileCookieOperation(
    Future<void> Function() operation,
  ) {
    final result = _mobileCookieTail.then((_) => operation());
    _mobileCookieTail = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  // A domain attribute may start with a dot, but a URL host may not.
  static Uri? cookieOrigin(Cookie cookie) {
    final domain = (cookie.domain ?? '.bilibili.com').toLowerCase();
    final host = domain.replaceFirst(RegExp(r'^\.'), '');
    final cookiePath = cookie.path ?? '/';
    if (!WebNavigationPolicy.isBiliHost(host) || !cookiePath.startsWith('/')) {
      return null;
    }
    final uri = Uri(scheme: 'https', host: host, path: cookiePath);
    return WebNavigationPolicy.isBiliHttps(uri) ? uri : null;
  }

  static Future<void> setWebCookie([Account? account]) async {
    final owner = account ?? Accounts.main;
    if (!identical(Accounts.main, owner) || Platform.isLinux) return;
    try {
      if (Platform.isWindows) {
        await windowsWeb.ifActive((profile) => _replaceCookies(owner, profile));
      } else {
        await _mobileCookieOperation(() => _replaceCookies(owner, null));
      }
    } catch (_) {
      // The Windows session marks a failed mutation for re-prime and the
      // frame waits for the next successful open. Native login still works.
      logger.w('Unable to synchronize embedded browser session');
    }
  }

  static Future<void> _clearCookies(web.WebViewEnvironment? profile) async {
    final manager = web.CookieManager.instance(webViewEnvironment: profile);
    if (!await manager.deleteAllCookies()) {
      throw StateError('Embedded browser cookie clear failed');
    }
  }

  static Future<void> _replaceCookies(
    Account owner,
    web.WebViewEnvironment? profile,
  ) async {
    if (!identical(Accounts.main, owner)) return;
    // This is the app's isolated WebView store, not the user's desktop browser.
    // Do not retain previous-account cookies that are absent in the new jar.
    await _clearCookies(profile);
    final manager = web.CookieManager.instance(webViewEnvironment: profile);
    for (final cookie in owner.cookieJar.toList()) {
      if (!identical(Accounts.main, owner)) {
        throw StateError('Account changed during cookie synchronization');
      }
      final origin = cookieOrigin(cookie);
      if (origin == null) continue;
      if (!await manager.setCookie(
        url: web.WebUri.uri(origin),
        name: cookie.name,
        value: cookie.value,
        path: cookie.path ?? '/',
        domain: cookie.domain ?? '.bilibili.com',
        isSecure: true,
        isHttpOnly: cookie.httpOnly || cookie.name.toLowerCase() == 'sessdata',
      )) {
        throw StateError('Embedded browser cookie write failed');
      }
    }
    if (!identical(Accounts.main, owner)) {
      throw StateError('Account changed during cookie synchronization');
    }
  }

  static Future<void> _clearWebCookie(Account owner) async {
    try {
      if (!identical(Accounts.main, owner)) return;
      if (Platform.isLinux) {
        await LinuxCookieManager.deleteAllCookies();
      } else if (Platform.isWindows) {
        await windowsWeb.clearOnLogout((profile) async {
          if (identical(Accounts.main, owner)) await _clearCookies(profile);
        });
      } else {
        await _mobileCookieOperation(() async {
          if (identical(Accounts.main, owner)) await _clearCookies(null);
        });
      }
    } catch (_) {
      // If WebView2 is unavailable, native logout can still complete. A
      // later successful open clears the disk profile before seeding it.
      logger.w('Unable to clear embedded browser session');
    }
  }

  // Call synchronously at selection change, before awaited network/box work.
  static Future<void> prepareMainAccount(Account owner) async {
    if (!identical(Accounts.main, owner)) return;
    final synchronization = owner.isLogin
        ? setWebCookie(owner)
        : _clearWebCookie(owner);
    if (Get.isRegistered<AccountService>()) {
      Get.find<AccountService>()
        ..face.value = ''
        ..isLogin.value = false;
    }
    GlobalData().coins = null;
    await Future.wait([
      synchronization,
      GStorage.userInfo.delete('userInfoCache'),
    ]);
  }

  static Future<void> onLoginMain([
    Account? account,
    bool syncCookies = true,
  ]) async {
    final owner = account ?? Accounts.main;
    if (!owner.isLogin || !identical(Accounts.main, owner)) return;
    try {
      if (syncCookies) await prepareMainAccount(owner);
      if (!identical(Accounts.main, owner)) return;
      final res = await UserHttp.userInfo(owner);
      if (!identical(Accounts.main, owner)) return;
      if (res case Success(:final response)) {
        if (response.isLogin != true || response.mid != owner.mid) return;
        if (Get.isRegistered<AccountService>()) {
          final service = Get.find<AccountService>()
            ..face.value = response.face ?? '';
          if (service.isLogin.value) {
            service.isLogin.refresh();
          } else {
            service.isLogin.value = true;
          }
        }
        if (response != Pref.userInfoCache) {
          await GStorage.userInfo.put('userInfoCache', response);
        }
        if (identical(Accounts.main, owner)) {
          await RequestUtils.syncHistoryStatus();
        }
      } else if (res.toString() == '账号未登录') {
        await Accounts.deleteAll({owner});
      } else {
        logger.w('Unable to load selected account information');
      }
    } catch (_) {
      logger.w('Unable to load selected account information');
    }
  }

  static Future<void> onLogoutMain([Account? account]) async {
    final owner = account ?? Accounts.main;
    if (!owner.isLogin && identical(Accounts.main, owner)) {
      await prepareMainAccount(owner);
    }
  }

  static String generateBuvid() {
    final md5Str = Digest(
      List.generate(16, (_) => Utils.random.nextInt(256)),
    ).toString().toUpperCase();
    return 'XY${md5Str[2]}${md5Str[12]}${md5Str[22]}$md5Str';
  }

  // static String getUUID() {
  //   return const Uuid().v4().replaceAll('-', '');
  // }

  // static String generateBuvid() {
  //   String uuid = getUUID() + getUUID();
  //   return 'XY${uuid.substring(0, 35).toUpperCase()}';
  // }

  static String genDeviceId() {
    // https://github.com/bilive/bilive_client/blob/2873de0532c54832f5464a4c57325ad9af8b8698/bilive/lib/app_client.ts#L62
    final time = DateTime.now();

    final List<int> bytes = [
      ...Iterable.generate(16, (_) => Utils.random.nextInt(256)),
      _dec2bcd(time.year ~/ 100),
      _dec2bcd(time.year % 100),
      _dec2bcd(time.month),
      _dec2bcd(time.day),
      _dec2bcd(time.hour),
      _dec2bcd(time.minute),
      _dec2bcd(time.second),
      ...Iterable.generate(8, (_) => Utils.random.nextInt(256)),
    ];
    final check = (bytes.sum & 0xFF).toRadixString(16).padLeft(2, '0');

    return Digest(bytes).toString() + check;
  }

  static int _dec2bcd(int dec) {
    assert(0 <= dec && dec < 100);
    return ((dec ~/ 10) << 4) | (dec % 10);
  }
}
