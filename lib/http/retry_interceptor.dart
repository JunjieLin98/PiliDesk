import 'dart:async';
import 'dart:io' show TlsException;

import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/accounts/account_manager/account_mgr.dart';
import 'package:dio/dio.dart';
import 'package:http2/http2.dart';

class RetryInterceptor extends Interceptor {
  final Dio _client;
  final int _count;
  final int _delay;

  static const _manualRedirects = '_piliFollowRedirects';
  static const _redirectCodes = {301, 302, 303, 307, 308};
  static const _safeRetryMethods = {'GET', 'HEAD', 'OPTIONS'};
  // Cross-origin redirects may need range playback and ordinary negotiation,
  // but must not inherit caller credentials, identity headers or referer URLs.
  static const _publicRedirectHeaders = {
    'accept',
    'accept-encoding',
    'accept-language',
    'user-agent',
    'range',
    'if-range',
    'cache-control',
    'connection',
  };

  RetryInterceptor(this._client, this._count, this._delay);

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    // Both the HTTP/1.1 and HTTP/2 adapters can otherwise follow redirects
    // internally, bypassing account isolation and forwarding old parameters.
    options.extra.putIfAbsent(_manualRedirects, () => options.followRedirects);
    options.followRedirects = false;
    if (options.responseType == ResponseType.stream &&
        options.extra[_manualRedirects] == true) {
      // Let Dio close the non-accepted response body at the adapter boundary,
      // before a manual redirect. Range 416 is explicitly accepted by media.
      options.receiveDataWhenStatusError = false;
    }
    handler.next(options);
  }

  static bool _sameOrigin(Uri a, Uri b) =>
      a.scheme == b.scheme && a.host == b.host && a.port == b.port;

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final response = err.response;
    final options = err.requestOptions;
    if (response != null) {
      final status = response.statusCode;
      if (options.extra[_manualRedirects] == true &&
          options.maxRedirects > 0 &&
          _redirectCodes.contains(status)) {
        final locations = response.headers['location'];
        // Reject ambiguous redirect destinations rather than throwing inside
        // an interceptor and leaving the caller's Future unresolved.
        if (locations != null && locations.length == 1) {
          unawaited(_redirect(err, handler, status!, locations.single));
          return;
        }
        if (locations != null) return handler.reject(err);
      }
      return handler.next(err);
    }
    // A redirect is handled above, but automatic transport retry is only
    // appropriate for bodyless, safe reads. An ambiguous POST failure may
    // already have applied its side effect at the server.
    if (options.responseType == ResponseType.stream ||
        options.data != null ||
        !_safeRetryMethods.contains(options.method.toUpperCase()) ||
        options.cancelToken?.isCancelled == true ||
        err.error is TransportConnectionException ||
        err.error is TlsException ||
        err.error is FormatException ||
        err.error is StateError) {
      return handler.next(err);
    }
    final rawCount = options.extra['_rt'];
    final count = rawCount is int && rawCount >= 0 ? rawCount : 0;
    switch (err.type) {
      case DioExceptionType.connectionError:
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.unknown:
        if (count < _count) {
          unawaited(_retry(err, handler, count + 1));
          return;
        }
      default:
        break;
    }
    handler.next(err);
  }

  Future<bool> _waitForRetry(Duration delay, CancelToken? token) {
    if (token?.isCancelled == true) return Future.value(false);
    final completion = Completer<bool>();
    final timer = Timer(delay, () => completion.complete(true));
    token?.whenCancel.then((_) {
      if (!completion.isCompleted) {
        timer.cancel();
        completion.complete(false);
      }
    });
    return completion.future;
  }

  Future<void> _retry(
    DioException error,
    ErrorInterceptorHandler handler,
    int nextCount,
  ) async {
    final options = error.requestOptions;
    final token = options.cancelToken;
    try {
      final elapsed = await _waitForRetry(
        Duration(milliseconds: nextCount * _delay),
        token,
      );
      if (!elapsed || token?.isCancelled == true) {
        handler.reject(
          DioException.requestCancelled(
            requestOptions: options,
            reason: token?.cancelError?.error,
          ),
        );
        return;
      }
      options.extra['_rt'] = nextCount;
      final result = await _client.fetch<dynamic>(options);
      handler.resolve(result);
    } on DioException catch (failure) {
      handler.reject(failure);
    } catch (failure, stack) {
      handler.reject(
        DioException(
          requestOptions: options,
          error: failure,
          stackTrace: stack,
        ),
      );
    }
  }

  Future<void> _redirect(
    DioException error,
    ErrorInterceptorHandler handler,
    int status,
    String location,
  ) async {
    final options = error.requestOptions;
    final response = error.response!;
    try {
      final source = options.uri;
      final reference = Uri.tryParse(location);
      final target = reference == null ? null : source.resolveUri(reference);
      if (target == null ||
          (target.scheme != 'http' && target.scheme != 'https') ||
          target.host.isEmpty ||
          target.userInfo.isNotEmpty ||
          (source.scheme == 'https' && target.scheme != 'https')) {
        return handler.reject(error);
      }
      final crossOrigin = !_sameOrigin(source, target);
      final method = options.method.toUpperCase();
      final toGet =
          (status == 303 && method != 'HEAD') ||
          ((status == 301 || status == 302) && method == 'POST');
      final nextMethod = toGet ? 'GET' : method;
      // Do not replay form bodies, streams or other unsafe operations at a
      // different origin. A standard GET conversion discards the old body.
      if (crossOrigin && nextMethod != 'GET' && nextMethod != 'HEAD') {
        return handler.reject(error);
      }
      if (!toGet && (options.data is Stream || options.data is FormData)) {
        return handler.reject(error);
      }
      await AccountManager.persistRedirectCookies(response);
      final headers = Map<String, dynamic>.of(options.headers);
      final extra = Map<String, dynamic>.of(options.extra);
      if (crossOrigin) {
        headers.removeWhere(
          (name, value) =>
              !_publicRedirectHeaders.contains(name.toLowerCase()) &&
              !(name.toLowerCase() == 'referer' && value == HttpString.baseUrl),
        );
        extra
          ..remove(AccountManager.originalCookieKey)
          ..['account'] = const NoAccount();
      }
      final next = options.copyWith(
        path: target.toString(),
        queryParameters: <String, dynamic>{},
        method: nextMethod,
        headers: headers,
        extra: extra,
        maxRedirects: options.maxRedirects - 1,
      );
      if (toGet || crossOrigin) {
        next.data = null;
        next.headers.removeWhere(
          (name, _) =>
              name.toLowerCase() == 'content-length' ||
              name.toLowerCase() == 'content-type' ||
              name.toLowerCase() == 'transfer-encoding',
        );
      }
      final result = await _client.fetch(next);
      result.redirects.insert(0, RedirectRecord(status, nextMethod, target));
      result.isRedirect = true;
      handler.resolve(result);
    } on DioException catch (failure) {
      handler.next(failure);
    } catch (failure, stack) {
      handler.reject(
        DioException(
          requestOptions: options,
          error: failure,
          stackTrace: stack,
        ),
      );
    }
  }

  RetryInterceptor copyWith({Dio? client, int? count, int? delay}) =>
      .new(client ?? _client, count ?? _count, delay ?? _delay);
}
