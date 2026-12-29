import 'dart:io' show Cookie, Platform;

import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/web_navigation_policy.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:webview_all_linux/webview_all_linux.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart';

abstract final class LinuxCookieManager {
  static bool isBiliDomain(String url) =>
      WebNavigationPolicy.isBiliHttps(WebNavigationPolicy.webUri(url));

  static List<Cookie> getCookies([Account? account]) {
    final targetAccount = account ?? Accounts.main;
    return targetAccount.cookieJar.toList();
  }

  static Future<void> deleteAllCookies() async {
    if (!Platform.isLinux) return;
    try {
      await LinuxWebViewCookieManager(
        const LinuxWebViewCookieManagerCreationParams(),
      ).clearCookies();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('LinuxCookieManager: deleteAllCookies failed: $e');
      }
    }
  }

  /// Matches the original Linux cache action, which cleared all website data.
  static Future<void> clearAllWebsiteData() async {
    final result = await LinuxWebViewDataManager(
      const LinuxWebViewDataManagerCreationParams(),
    ).clearAllWebsiteData();
    if (!result.isComplete) {
      final errors = result.failures.values.toSet().join('; ');
      throw StateError(errors.isEmpty ? '未能清理全部网站数据' : errors);
    }
  }

  // Keep credentials in the native cookie store, never in injectable JS.
  static List<WebViewCookie> scopedCookies(
    String url,
    Iterable<Cookie> cookies,
  ) {
    if (!isBiliDomain(url)) return [];
    final result = <WebViewCookie>[];
    final now = DateTime.now();
    for (final cookie in cookies) {
      final domain = (cookie.domain ?? '.bilibili.com').toLowerCase();
      final host = domain.replaceFirst(RegExp(r'^\.'), '');
      if (!WebNavigationPolicy.isBiliHost(host) ||
          (cookie.maxAge != null && cookie.maxAge! <= 0) ||
          (cookie.expires != null && !cookie.expires!.isAfter(now))) {
        continue;
      }
      final value = WebViewCookie(
        name: cookie.name,
        value: cookie.value,
        domain: domain,
        path: cookie.path ?? '/',
        expires: cookie.expires,
        isSecure: true,
        isHttpOnly: cookie.httpOnly || cookie.name.toLowerCase() == 'sessdata',
        sameSite: WebViewCookieSameSite.lax,
      );
      try {
        value.validate();
        result.add(value);
      } on ArgumentError {
        // Invalid cookie attributes are not sent or logged.
      }
    }
    return result;
  }

  static Future<void> setSessionCookies(
    LinuxWebViewController controller,
    String url,
  ) async {
    if (!isBiliDomain(url)) return;
    final account = Accounts.main;
    final cookies = scopedCookies(url, getCookies(account));
    final manager = controller.createSessionCookieManager();
    if (!(await manager.getCapabilities()).setHttpOnly) {
      throw StateError('Secure native cookie support unavailable');
    }
    for (final cookie in cookies) {
      if (!identical(Accounts.main, account)) {
        throw StateError('Account changed during cookie preparation');
      }
      await manager.setCookie(cookie);
    }
    if (!identical(Accounts.main, account)) {
      throw StateError('Account changed during cookie preparation');
    }
  }
}
