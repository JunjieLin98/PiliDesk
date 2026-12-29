import 'dart:async';
import 'dart:typed_data';

import 'package:PiliPlus/http/retry_interceptor.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class RetryFixtureAdapter implements HttpClientAdapter {
  RetryFixtureAdapter({this.failAlways = true});
  final bool failAlways;
  int calls = 0;
  final firstAttempt = Completer<void>();
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    if (!firstAttempt.isCompleted) firstAttempt.complete();
    if (failAlways || calls == 1) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'fixture ambiguous connection failure',
      );
    }
    return ResponseBody.fromString(
      '{"ok":true}',
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Dio makeDio(RetryFixtureAdapter adapter, {int delay = 5}) {
  final dio = Dio(BaseOptions(baseUrl: 'https://fixture.invalid'))
    ..httpClientAdapter = adapter;
  dio.interceptors.add(RetryInterceptor(dio, 2, delay));
  addTearDown(() => dio.close(force: true));
  return dio;
}

void main() {
  test('ambiguous failed POST is never replayed', () async {
    final adapter = RetryFixtureAdapter();
    final dio = makeDio(adapter);
    await expectLater(
      dio.post<dynamic>('/fixture', data: {'mutation': 'fixture'}),
      throwsA(isA<DioException>()),
    );
    expect(adapter.calls, 1);
  });
  test('bodyless GET retries transient failure and succeeds once', () async {
    final adapter = RetryFixtureAdapter(failAlways: false);
    final dio = makeDio(adapter);
    final res = await dio.get<dynamic>('/fixture');
    expect(res.data, {'ok': true});
    expect(adapter.calls, 2);
  });
  test('non-replayable body never enters retry backoff even on GET', () async {
    final adapter = RetryFixtureAdapter();
    final dio = makeDio(adapter);
    await expectLater(
      dio.request<dynamic>(
        '/fixture',
        data: FormData.fromMap({'field': 'fixture'}),
        options: Options(method: 'GET'),
      ),
      throwsA(
        isA<DioException>()
            .having((e) => e.type, 'type', DioExceptionType.connectionError)
            .having(
              (e) => e.requestOptions.extra['_rt'] ?? 0,
              'retry count',
              0,
            ),
      ),
    );
    expect(adapter.calls, 1);
  });
  test(
    'cancel during backoff cancels timer promptly and never retries',
    () async {
      final adapter = RetryFixtureAdapter();
      final dio = makeDio(adapter, delay: 2000);
      final token = CancelToken();
      final timers = <Timer>[];
      final zone = Zone.current.fork(
        specification: ZoneSpecification(
          createTimer: (self, parent, zone, duration, callback) {
            final timer = parent.createTimer(zone, duration, callback);
            if (duration == const Duration(seconds: 2)) timers.add(timer);
            return timer;
          },
        ),
      );
      final request = zone.run(
        () => dio.get<dynamic>('/fixture', cancelToken: token),
      );
      final completed = expectLater(
        request.timeout(const Duration(milliseconds: 600)),
        throwsA(
          isA<DioException>().having(
            (e) => e.type,
            'type',
            DioExceptionType.cancel,
          ),
        ),
      );
      try {
        await adapter.firstAttempt.future;
        await Future<void>.delayed(const Duration(milliseconds: 25));
        expect(timers, hasLength(1));
        token.cancel('fixture cancel');
        await completed;
        await Future<void>.delayed(Duration.zero);
        expect(timers.single.isActive, isFalse);
        expect(adapter.calls, 1);
      } finally {
        for (final timer in timers) {
          timer.cancel();
        }
      }
    },
  );
  for (final method in ['POST', 'PUT', 'PATCH', 'DELETE']) {
    test('bodyless $method is not retried after ambiguous failure', () async {
      final adapter = RetryFixtureAdapter();
      final dio = makeDio(adapter);
      await expectLater(
        dio.request<dynamic>('/fixture', options: Options(method: method)),
        throwsA(isA<DioException>()),
      );
      expect(adapter.calls, 1);
    });
  }
  test('safe GET respects exact retry budget', () async {
    final adapter = RetryFixtureAdapter();
    final dio = makeDio(adapter);
    await expectLater(
      dio.get<dynamic>('/fixture'),
      throwsA(isA<DioException>()),
    );
    expect(adapter.calls, 3);
  });
}
