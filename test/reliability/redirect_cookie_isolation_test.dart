import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/http/retry_interceptor.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/accounts/account_manager/account_mgr.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _Adapter implements HttpClientAdapter {
  final List<({Uri uri, Map<String, dynamic> headers})> seen = [];
  final ResponseBody Function(int, RequestOptions) response;
  _Adapter(this.response);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    seen.add((uri: options.uri, headers: Map.of(options.headers)));
    return response(seen.length, options);
  }

  @override
  void close({bool force = false}) {}
}

LoginAccount _account() => LoginAccount(
  cookieJar: BiliCookieJar.fromJson({
    'DedeUserID': '123',
    'bili_jct': 'fixture-csrf',
    'SESSDATA': 'fixture-session',
  }),
  buvid: 'fixture-device',
);

class _PersistenceFailure extends LoginAccount {
  _PersistenceFailure()
    : super(
        cookieJar: BiliCookieJar.fromJson({
          'DedeUserID': '246',
          'bili_jct': 'fixture-csrf',
          'SESSDATA': 'fixture-session',
        }),
        buvid: 'fixture-device',
      );

  @override
  Future<void> onChange() async => throw StateError('fixture-private-data');
}

ResponseBody _ok() => ResponseBody.fromString('ok', 200);

Dio _dio(_Adapter adapter, {int retries = 2}) {
  final dio = Dio(BaseOptions(baseUrl: 'https://api.bilibili.com'))
    ..httpClientAdapter = adapter;
  dio.interceptors.addAll([
    RetryInterceptor(dio, retries, 0),
    AccountManager(),
  ]);
  return dio;
}

class _LoopbackOverrides extends HttpOverrides {}

void main() {
  late Directory boxDir;
  setUpAll(() async {
    boxDir = await Directory.systemTemp.createTemp('pili-redirect-fixture-');
    Hive.init(boxDir.path);
    GStorage.regAdapter();
    Accounts.account = await Hive.openBox<LoginAccount>('account');
  });
  tearDownAll(() async {
    await Hive.close();
    await boxDir.delete(recursive: true);
  });
  test(
    'cross-origin redirect never forwards session headers or prior query',
    () async {
      final adapter = _Adapter(
        (n, _) => n == 1
            ? ResponseBody.fromString(
                '',
                302,
                headers: {
                  'location': ['https://third-party.invalid/target?new=1'],
                },
              )
            : _ok(),
      );
      final dio = _dio(adapter);
      addTearDown(() => dio.close(force: true));
      await dio.get<String>(
        '/test',
        queryParameters: {'old': 'fixture-argument'},
        options: Options(
          extra: {'account': _account()},
          headers: {'authorization': 'fixture-authorization'},
        ),
      );
      expect(adapter.seen, hasLength(2));
      expect(adapter.seen.first.headers['cookie'], contains('fixture-session'));
      final second = adapter.seen.last;
      expect(second.uri.host, 'third-party.invalid');
      for (final name in [
        'cookie',
        'authorization',
        'x-bili-mid',
        'x-bili-aurora-eid',
      ]) {
        expect(second.headers[name], isNull, reason: name);
      }
      expect(second.uri.queryParameters, {'new': '1'});
    },
  );

  test(
    'same-origin network retry does not duplicate account cookies',
    () async {
      final adapter = _Adapter((n, options) {
        if (n < 3) {
          throw DioException.connectionTimeout(
            timeout: const Duration(milliseconds: 1),
            requestOptions: options,
          );
        }
        return _ok();
      });
      final dio = _dio(adapter);
      addTearDown(() => dio.close(force: true));
      await dio.get<String>(
        '/test',
        options: Options(extra: {'account': _account()}),
      );
      expect(adapter.seen, hasLength(3));
      for (final request in adapter.seen) {
        final cookie = request.headers['cookie'] as String;
        expect('SESSDATA='.allMatches(cookie), hasLength(1));
        expect('DedeUserID='.allMatches(cookie), hasLength(1));
        expect('bili_jct='.allMatches(cookie), hasLength(1));
      }
    },
  );

  test(
    'direct foreign origin does not receive Bilibili account identity',
    () async {
      final adapter = _Adapter((_, _) => _ok());
      final dio = _dio(adapter);
      addTearDown(() => dio.close(force: true));
      await dio.get<String>(
        'https://bilibili.com.invalid/media',
        options: Options(extra: {'account': _account()}),
      );
      final h = adapter.seen.single.headers;
      expect(h['cookie'], isNull);
      expect(h['x-bili-mid'], isNull);
      expect(h['x-bili-aurora-eid'], isNull);
    },
  );

  test('same-origin redirect retains only intended query and one cookie even with retries disabled', () async {
    final adapter = _Adapter((n, options) {
      expect(
        options.followRedirects,
        isFalse,
        reason: 'the adapter must not bypass the redirect policy',
      );
      return n == 1
          ? ResponseBody.fromString(
              '',
              302,
              headers: {
                'location': ['/same?new=1'],
              },
            )
          : _ok();
    });
    final dio = _dio(adapter, retries: 0);
    addTearDown(() => dio.close(force: true));
    await dio.get<String>(
      '/test',
      queryParameters: {'old': 'discard'},
      options: Options(
        extra: {'account': _account()},
        headers: {'cookie': 'custom=value'},
      ),
    );
    expect(adapter.seen.last.uri.queryParameters, {'new': '1'});
    final h = adapter.seen.last.headers;
    expect(h['x-bili-mid'], '123');
    expect('SESSDATA='.allMatches(h['cookie'] as String), hasLength(1));
    expect('custom='.allMatches(h['cookie'] as String), hasLength(1));
  });

  test(
    'caller disabling redirects receives redirect response without follow-up',
    () async {
      final adapter = _Adapter(
        (_, _) => ResponseBody.fromString(
          '',
          302,
          headers: {
            'location': ['https://third-party.invalid/target'],
          },
        ),
      );
      final dio = _dio(adapter);
      addTearDown(() => dio.close(force: true));
      final response = await dio.head<String>(
        '/test',
        options: Options(
          followRedirects: false,
          validateStatus: (code) => code != null && code < 400,
          extra: {'account': const NoAccount()},
        ),
      );
      expect(response.statusCode, 302);
      expect(adapter.seen, hasLength(1));
    },
  );

  test('cross-origin POST redirect cannot replay request body', () async {
    final adapter = _Adapter(
      (_, _) => ResponseBody.fromString(
        '',
        307,
        headers: {
          'location': ['https://third-party.invalid/target'],
        },
      ),
    );
    final dio = _dio(adapter);
    addTearDown(() => dio.close(force: true));
    await expectLater(
      dio.post<String>(
        '/test',
        data: {'value': 'fixture'},
        options: Options(extra: {'account': const NoAccount()}),
      ),
      throwsA(isA<DioException>()),
    );
    expect(adapter.seen, hasLength(1));
  });

  test('HTTPS downgrade is not followed', () async {
    final adapter = _Adapter(
      (_, _) => ResponseBody.fromString(
        '',
        302,
        headers: {
          'location': ['http://api.bilibili.com/insecure'],
        },
      ),
    );
    final dio = _dio(adapter);
    addTearDown(() => dio.close(force: true));
    await expectLater(
      dio.get<String>(
        '/test',
        options: Options(extra: {'account': const NoAccount()}),
      ),
      throwsA(isA<DioException>()),
    );
    expect(adapter.seen, hasLength(1));
  });

  test(
    'stream redirects preserve range and public referer, not credentials',
    () async {
      var redirectClosed = false;
      final adapter = _Adapter(
        (n, _) => n == 1
            ? ResponseBody.fromString(
                '',
                302,
                headers: {
                  'location': ['https://media.invalid/stream'],
                },
                onClose: () => redirectClosed = true,
              )
            : _ok(),
      );
      final dio = _dio(adapter);
      addTearDown(() => dio.close(force: true));
      final response = await dio.get<ResponseBody>(
        '/test',
        options: Options(
          responseType: ResponseType.stream,
          extra: {'account': _account()},
          headers: {'range': 'bytes=10-', 'authorization': 'fixture-auth'},
        ),
      );
      await response.data!.stream.drain<void>();
      expect(redirectClosed, isTrue);
      expect(adapter.seen.last.headers['range'], 'bytes=10-');
      expect(adapter.seen.last.headers['referer'], 'https://www.bilibili.com');
      expect(adapter.seen.last.headers['authorization'], isNull);
      expect(adapter.seen.last.headers['cookie'], isNull);
    },
  );

  test('redirect cookies stay at their issuing origin', () async {
    final account = _account();
    final adapter = _Adapter(
      (n, _) => n == 1
          ? ResponseBody.fromString(
              '',
              302,
              headers: {
                'location': ['https://foreign.invalid/next'],
                'set-cookie': ['fixture_cookie=new-value; Path=/; Secure'],
              },
            )
          : _ok(),
    );
    final dio = _dio(adapter);
    addTearDown(() => dio.close(force: true));
    await dio.get<String>(
      '/test',
      options: Options(extra: {'account': account}),
    );
    final originCookies = await account.cookieJar.loadForRequest(
      Uri.parse('https://api.bilibili.com/'),
    );
    final foreignCookies = await account.cookieJar.loadForRequest(
      Uri.parse('https://foreign.invalid/'),
    );
    expect(
      originCookies.where((c) => c.name == 'fixture_cookie').single.value,
      'new-value',
    );
    expect(foreignCookies, isEmpty);
    expect(adapter.seen.last.headers['cookie'], isNull);
  });

  test('ordinary same-origin Set-Cookie is available on next hop', () async {
    final account = _account();
    final adapter = _Adapter(
      (n, _) => n == 1
          ? ResponseBody.fromString(
              '',
              302,
              headers: {
                'location': ['/next'],
                'set-cookie': ['fixture_cookie=new-value; Path=/; Secure'],
              },
            )
          : _ok(),
    );
    final dio = _dio(adapter);
    addTearDown(() => dio.close(force: true));
    await dio.get<String>(
      '/test',
      options: Options(extra: {'account': account}),
    );
    expect(
      adapter.seen.last.headers['cookie'],
      contains('fixture_cookie=new-value'),
    );
  });

  test('multiple Location values fail without another request', () async {
    final adapter = _Adapter(
      (_, _) => ResponseBody.fromString(
        '',
        302,
        headers: {
          'location': ['https://a.invalid/', 'https://b.invalid/'],
        },
      ),
    );
    final dio = _dio(adapter);
    addTearDown(() => dio.close(force: true));
    await expectLater(
      dio.get<String>(
        '/test',
        options: Options(extra: {'account': const NoAccount()}),
      ),
      throwsA(isA<DioException>()),
    );
    expect(adapter.seen, hasLength(1));
  });

  test('explicit foreign credentials are not stripped from first-hop NoAccount requests', () async {
    final adapter = _Adapter((_, _) => _ok());
    final dio = _dio(adapter);
    addTearDown(() => dio.close(force: true));
    await dio.get<String>(
      'https://example.invalid/',
      options: Options(
        extra: {'account': const NoAccount()},
        headers: {'authorization': 'fixture-only'},
      ),
    );
    expect(adapter.seen.single.headers['authorization'], 'fixture-only');
    expect(adapter.seen.single.headers['x-bili-mid'], isNull);
  });

  test(
    'real loopback HTTP adapter does not bypass cross-port redirect policy',
    () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final target = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final source = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() async {
          await source.close(force: true);
          await target.close(force: true);
        });
        final destination = Completer<HttpRequest>();
        target.listen((request) async {
          destination.complete(request);
          request.response.write('ok');
          await request.response.close();
        });
        source.listen((request) async {
          request.response.statusCode = 302;
          request.response.headers.set(
            'location',
            'http://127.0.0.1:${target.port}/ok?new=1',
          );
          await request.response.close();
        });
        final dio = Dio();
        addTearDown(() => dio.close(force: true));
        dio.interceptors.addAll([
          RetryInterceptor(dio, 0, 0),
          AccountManager(),
        ]);
        final response = await dio
            .get<String>(
              'http://127.0.0.1:${source.port}/start',
              queryParameters: {'old': 'discard'},
              options: Options(
                extra: {'account': const NoAccount()},
                headers: {
                  'cookie': 'fixture=private',
                  'authorization': 'fixture-only',
                  'x-bili-mid': '123',
                },
              ),
            )
            .timeout(const Duration(seconds: 5));
        expect(response.data, 'ok');
        final received = await destination.future;
        expect(received.uri.queryParameters, {'new': '1'});
        expect(received.headers.value('cookie'), isNull);
        expect(received.headers.value('authorization'), isNull);
        expect(received.headers.value('x-bili-mid'), isNull);
      }, _LoopbackOverrides());
    },
  );
  test('malformed response cookie does not reject valid HTTP or lose sibling cookie', () async {
    final account = _account();
    final adapter = _Adapter(
      (_, _) => ResponseBody.fromString(
        'ok',
        200,
        headers: {
          'set-cookie': ['not-a-cookie', 'fixture_good=ok; Path=/; Secure'],
        },
      ),
    );
    final dio = _dio(adapter);
    addTearDown(() => dio.close(force: true));
    final result = await dio.get<String>(
      '/test',
      options: Options(extra: {'account': account}),
    );
    expect(result.data, 'ok');
    final cookies = await account.cookieJar.loadForRequest(
      Uri.parse('https://api.bilibili.com/'),
    );
    expect(cookies.where((c) => c.name == 'fixture_good').single.value, 'ok');
  });

  test(
    'malformed redirect cookie cannot prevent next hop carrying valid sibling',
    () async {
      final account = _account();
      final adapter = _Adapter(
        (n, _) => n == 1
            ? ResponseBody.fromString(
                '',
                302,
                headers: {
                  'location': ['/next'],
                  'set-cookie': [
                    'not-a-cookie',
                    'fixture_good=ok; Path=/; Secure',
                  ],
                },
              )
            : _ok(),
      );
      final dio = _dio(adapter);
      addTearDown(() => dio.close(force: true));
      final result = await dio.get<String>(
        '/test',
        options: Options(extra: {'account': account}),
      );
      expect(result.data, 'ok');
      expect(adapter.seen, hasLength(2));
      expect(adapter.seen.last.headers['cookie'], contains('fixture_good=ok'));
    },
  );

  test(
    'coalesced Set-Cookie preserves RFC Expires comma and independent token',
    () async {
      final account = _account();
      final adapter = _Adapter(
        (_, _) => ResponseBody.fromString(
          'ok',
          200,
          headers: {
            'set-cookie': [
              'expiry_fixture=first; Expires=Wed, 21 Oct 2037 07:28:00 GMT, sibling_fixture=second; Path=/; Secure',
            ],
          },
        ),
      );
      final dio = _dio(adapter);
      addTearDown(() => dio.close(force: true));
      await dio.get<String>(
        '/test',
        options: Options(extra: {'account': account}),
      );
      final cookies = await account.cookieJar.loadForRequest(
        Uri.parse('https://api.bilibili.com/'),
      );
      expect(
        cookies.where((c) => c.name == 'expiry_fixture').single.value,
        'first',
      );
      expect(
        cookies.where((c) => c.name == 'sibling_fixture').single.value,
        'second',
      );
    },
  );
  test(
    'quoted malformed values cannot create fabricated sibling cookies',
    () async {
      final account = _account();
      final adapter = _Adapter(
        (_, _) => ResponseBody.fromString(
          'ok',
          200,
          headers: {
            'set-cookie': [
              'quoted_fixture="alpha, embedded_fixture=bad"; Path=/, real_fixture=ok; Path=/',
            ],
          },
        ),
      );
      final dio = _dio(adapter);
      addTearDown(() => dio.close(force: true));
      await dio.get<String>(
        '/test',
        options: Options(extra: {'account': account}),
      );
      final cookies = await account.cookieJar.loadForRequest(
        Uri.parse('https://api.bilibili.com/'),
      );
      expect(cookies.where((c) => c.name == 'embedded_fixture'), isEmpty);
      expect(cookies.where((c) => c.name == 'real_fixture').single.value, 'ok');
    },
  );

  test('unexpected cookie persistence error resolves request once without raw details', () async {
    final adapter = _Adapter(
      (_, _) => ResponseBody.fromString(
        'ok',
        200,
        headers: {
          'set-cookie': ['fixture_good=ok; Path=/'],
        },
      ),
    );
    final dio = _dio(adapter, retries: 0);
    addTearDown(() => dio.close(force: true));
    await expectLater(
      dio.get<String>(
        '/test',
        options: Options(extra: {'account': _PersistenceFailure()}),
      ),
      throwsA(
        isA<DioException>().having(
          (e) => e.error.toString(),
          'sanitized error',
          isNot(contains('fixture-private-data')),
        ),
      ),
    );
    expect(adapter.seen, hasLength(1));
  });

  test(
    'error-response cookie persistence preserves original HTTP error',
    () async {
      final adapter = _Adapter(
        (_, _) => ResponseBody.fromString(
          'denied',
          403,
          headers: {
            'set-cookie': ['fixture_good=ok; Path=/'],
          },
        ),
      );
      final dio = _dio(adapter, retries: 0);
      addTearDown(() => dio.close(force: true));
      await expectLater(
        dio.post<String>(
          '/test',
          options: Options(extra: {'account': _PersistenceFailure()}),
        ),
        throwsA(
          isA<DioException>().having(
            (e) => e.response?.statusCode,
            'HTTP status',
            403,
          ),
        ),
      );
      expect(adapter.seen, hasLength(1));
    },
  );

  test(
    'malformed explicit request cookie fails closed without leaking its value',
    () async {
      final adapter = _Adapter((_, _) => _ok());
      final dio = _dio(adapter, retries: 0);
      addTearDown(() => dio.close(force: true));
      await expectLater(
        dio.post<String>(
          '/test',
          options: Options(
            extra: {'account': _account()},
            headers: {'cookie': 'fixture-private-data'},
          ),
        ),
        throwsA(
          isA<DioException>().having(
            (e) => e.error.toString(),
            'sanitized error',
            isNot(contains('fixture-private-data')),
          ),
        ),
      );
      expect(adapter.seen, isEmpty);
    },
  );
}
