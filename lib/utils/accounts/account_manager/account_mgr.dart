// edit from package:dio_cookie_manager
import 'dart:io';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/accounts/api_type.dart';
import 'package:PiliPlus/utils/app_sign.dart';
import 'package:PiliPlus/utils/extension/string_ext.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

// Only a comma immediately followed by a cookie-name token and '='
// separates a coalesced field. Do not split the weekday comma in Expires.
final _setCookieReg = RegExp(r',\s*(?=[^;,=\s]+\s*=)');

Iterable<String> _splitSetCookie(String header) sync* {
  var start = 0;
  var inQuotes = false;
  for (var i = 0; i < header.length; i++) {
    final char = header.codeUnitAt(i);
    if (char == 0x22) {
      inQuotes = !inQuotes;
    } else if (char == 0x2c && !inQuotes) {
      final match = _setCookieReg.matchAsPrefix(header, i);
      if (match == null) continue;
      yield header.substring(start, i);
      start = match.end;
      i = start - 1;
    }
  }
  yield header.substring(start);
}

class AccountManager extends Interceptor {
  AccountManager();

  // Request-scoped caller Cookie, captured before the account jar is merged.
  // RetryInterceptor clears it when the origin changes.
  static const originalCookieKey = '_piliOriginalCookie';

  // Refresh responses may carry new credentials prior to validation and
  // server confirmation. The refresh transaction owns their publication.
  // Only clear identity headers previously applied by this interceptor.
  // A fresh third-party request can still carry caller-owned authorization.
  static const _grpcAppliedKey = '_piliGrpcIdentityApplied';
  static const _grpcIdentity = {
    'authorization',
    'buvid',
    'x-bili-fawkes-req-bin',
    'x-bili-device-bin',
    'x-bili-metadata-bin',
  };

  static const deferCookiePersistenceKey = '_piliDeferCookiePersistence';

  static bool _isAccountOrigin(Uri uri) =>
      uri.scheme == 'https' &&
      (uri.host == 'bilibili.com' || uri.host.endsWith('.bilibili.com'));

  static bool _isAppOrigin(Uri uri) =>
      _isAccountOrigin(uri) && uri.host == 'app.bilibili.com';

  static String getCookies(List<Cookie> cookies) {
    // Sort cookies by path (longer path first).
    cookies.sort((a, b) {
      if (a.path == null && b.path == null) {
        return 0;
      } else if (a.path == null) {
        return -1;
      } else if (b.path == null) {
        return 1;
      } else {
        return b.path!.length.compareTo(a.path!.length);
      }
    });
    return cookies.map((cookie) => '${cookie.name}=${cookie.value}').join('; ');
  }

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (options.extra.remove(_grpcAppliedKey) == true) {
      options.headers.removeWhere(
        (key, _) => _grpcIdentity.contains(key.toLowerCase()),
      );
    }
    final path = options.path;
    // Account credentials are for HTTPS Bilibili origins only. Direct CDN,
    // third-party and deceptive suffix hosts must not bind the main account.
    if (!_isAccountOrigin(options.uri)) {
      options.extra['account'] = const NoAccount();
      return handler.next(options);
    }
    final account = _bindRequestAccount(options);
    if (account is NoAccount) return handler.next(options);
    if (account is LoginAccount && account.isRetired) {
      return handler.reject(
        DioException.requestCancelled(
          requestOptions: options,
          reason: 'Account retired',
        ),
        false,
      );
    }

    if (!account.isLogin && path == Api.heartBeat) {
      return handler.reject(
        DioException.requestCancelled(requestOptions: options, reason: null),
        false,
      );
    }

    final isApp = _isAppOrigin(options.uri);

    if (isApp && options.responseType == ResponseType.bytes) {
      options.headers.removeWhere(
        (key, _) => _grpcIdentity.contains(key.toLowerCase()),
      );
      options.headers.addAll(account.grpcHeaders);
      options.extra[_grpcAppliedKey] = true;
      return handler.next(options);
    }

    options.headers
      ..addAll(account.headers)
      ..['referer'] ??= HttpString.baseUrl;

    // app端不需要管理cookie
    if (isApp) {
      // if (kDebugMode) debugPrint('is app: ${options.path}');
      final dataPtr = (options.method == 'POST' && options.data is Map
          ? (options.data as Map).cast<String, dynamic>()
          : options.queryParameters);
      if (dataPtr.isNotEmpty) {
        if (!account.accessKey.isNullOrEmpty) {
          dataPtr['access_key'] = account.accessKey!;
        }
        AppSign.appSign(dataPtr..remove('sign'));
        // if (kDebugMode) debugPrint(dataPtr.toString());
      }
      return handler.next(options);
    } else {
      void rejectCookieFailure(StackTrace stack) {
        handler.reject(
          DioException(
            requestOptions: options,
            error: StateError('Account cookie preparation failed'),
            stackTrace: stack,
          ),
          true,
        );
      }

      account.cookieJar.loadForRequest(options.uri).then(
        (cookies) {
          try {
            final original = options.extra.putIfAbsent(
              originalCookieKey,
              () => options.headers[HttpHeaders.cookieHeader] as String?,
            ) as String?;
            final explicit =
                original
                    ?.split(';')
                    .map((part) => part.trim())
                    .where((part) => part.isNotEmpty)
                    .map(Cookie.fromSetCookieValue)
                    .toList() ??
                <Cookie>[];
            final explicitNames = <String>{};
            final uniqueExplicit = explicit
                .where((c) => explicitNames.add(c.name))
                .toList();
            final newCookies = getCookies([
              ...uniqueExplicit,
              ...cookies.where(
                (cookie) => !explicitNames.contains(cookie.name),
              ),
            ]);
            options.headers[HttpHeaders.cookieHeader] = newCookies.isNotEmpty
                ? newCookies
                : '';
          } catch (_, stack) {
            rejectCookieFailure(stack);
            return;
          }
          handler.next(options);
        },
        onError: (Object _, StackTrace stack) => rejectCookieFailure(stack),
      );
    }
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    if (_boundRequestAccount(response.requestOptions) case final account?) {
      // Resolve exactly once in both builds. Unexpected persistence failures
      // must not escape an unobserved Future or silently claim success.
      _saveCookies(account, response).then(
        (_) => handler.next(response),
        onError: (Object _, StackTrace stack) => handler.reject(
          DioException(
            requestOptions: response.requestOptions,
            response: response,
            error: StateError('Account cookie persistence failed'),
            stackTrace: stack,
          ),
        ),
      );
    } else {
      handler.next(response);
    }
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final options = err.requestOptions;
    if (options.responseType == ResponseType.stream) {
      return handler.next(err);
    }

    if (options.method != 'POST') toast(err);

    if (err.response case final res?) {
      if (_boundRequestAccount(options) case final account?) {
        _saveCookies(account, res).then(
          (_) => handler.next(err),
          // Keep the original request failure. Cookie parsing/persistence
          // must never replace its status or reveal raw header contents.
          onError: (Object _, StackTrace _) => handler.next(err),
        );
        return;
      }
    }
    return handler.next(err);
  }

  // A request-URL may include an access key, a signed query, userinfo or
  // path token. Diagnostics need the server, not the credentials.
  static String diagnosticEndpoint(Uri uri) {
    if ((uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
      return '[request endpoint]';
    }
    return uri.origin;
  }

  static void toast(DioException err) {
    // Deliberate cancellation (including a retired account) is not a user error.
    if (err.type == DioExceptionType.cancel) return;
    const skipShow = [
      'heartbeat',
      'history/report',
      'roomEntryAction',
      'seg.so',
      'online/total',
      'github',
      'hdslb.com',
      'biliimg.com',
      'site/getCoin',
    ];
    String url = err.requestOptions.uri.toString();
    final label = diagnosticEndpoint(err.requestOptions.uri);
    if (kDebugMode) debugPrint('ApiInterceptor: ${err.type.name} $label');
    if (skipShow.any(url.contains) ||
        (url.contains('skipSegments') && err.requestOptions.method == 'GET')) {
      // skip
    } else {
      dioError(err).then((res) => SmartDialog.showToast('$res\n$label'));
    }
  }

  static Future<void> _saveCookies(Account account, Response response) async {
    // Set-Cookie belongs to the response origin, never to the Location host.
    final originalUri = response.requestOptions.uri;
    final realUri = originalUri.resolveUri(response.realUri);
    if (!_isAccountOrigin(realUri)) return;
    final setCookies = response.headers[HttpHeaders.setCookieHeader];
    if (setCookies == null || setCookies.isEmpty) return;
    final cookies = <Cookie>[];
    for (final header in setCookies) {
      for (final part in _splitSetCookie(header)) {
        final candidate = part.trim();
        if (candidate.isEmpty) continue;
        try {
          final cookie = Cookie.fromSetCookieValue(candidate);
          if (cookie.name.isNotEmpty) cookies.add(cookie);
        } on HttpException {
          // Ignore only the malformed field. Never log its contents.
        } on FormatException {
          // Malformed cookie value or attribute.
        } on ArgumentError {
          // Invalid cookie name/value.
        }
      }
    }
    if (cookies.isEmpty) return;
    await account.cookieJar.saveFromResponse(realUri, cookies);
    await account.onChange();
  }

  static Future<void> persistRedirectCookies(Response response) async {
    if (_boundRequestAccount(response.requestOptions) case final account?) {
      await _saveCookies(account, response);
    }
  }

  static Account _findAccount(String path) =>
      ApiType.isolatedLoginApi.contains(path)
      ? const NoAccount()
      : ApiType.loginApi.contains(path)
      ? AnonymousAccount()
      : Accounts.get(
          AccountType.values.firstWhere(
            (i) => ApiType.apiTypeSet[i]?.contains(path) == true,
            orElse: () => AccountType.main,
          ),
        );

  static Account _bindRequestAccount(RequestOptions options) {
    assert(options.extra['account'] is Account?);
    return options.extra['account'] ??= _findAccount(options.path);
  }

  static Account? _boundRequestAccount(RequestOptions options) {
    final account = options.extra['account'] as Account?;
    if (account == null ||
        options.extra[deferCookiePersistenceKey] == true ||
        (account is LoginAccount && account.isRetired) ||
        account is NoAccount ||
        !_isAccountOrigin(options.uri) ||
        _isAppOrigin(options.uri)) {
      return null;
    }
    return account;
  }

  static Future<String> dioError(DioException error) async {
    switch (error.type) {
      case .badCertificate:
        return '证书有误！';
      case .badResponse:
        return '服务器异常，请稍后重试！';
      case .cancel:
        return '请求已被取消，请重新请求';
      case .connectionError:
        return '连接错误，请检查网络设置';
      case .connectionTimeout:
        return '网络连接超时，请检查网络设置';
      case .receiveTimeout:
        return '响应超时，请稍后重试！';
      case .sendTimeout:
        return '发送请求超时，请检查网络设置';
      case .transformTimeout:
        return '转换响应数据超时！';
      case .unknown:
        String desc;
        try {
          desc = PlatformUtils.isMobile
              ? (await Connectivity().checkConnectivity()).first.desc
              : '';
        } catch (_) {
          desc = '';
        }
        return '$desc网络异常 (${error.error.runtimeType})';
    }
  }
}

extension _ConnectivityResultExt on ConnectivityResult {
  String get desc => const ['蓝牙', 'Wi-Fi', '局域', '流量', '无', '代理', '其他'][index];
}
