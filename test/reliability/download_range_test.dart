import 'offline_http.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/services/download/download_manager.dart';
import 'package:PiliPlus/utils/accounts/account.dart' show NoAccount;

// Real production DownloadManager, real file IO and Dio. Only remote HTTP is
// synthetic; no network or user media/downloads.
class FixtureAdapter implements HttpClientAdapter {
  FixtureAdapter(this.respond);
  final ResponseBody Function(RequestOptions) respond;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody response(
  int status,
  List<int> bytes, {
  String? range,
  int? length,
  String? etag,
}) => ResponseBody.fromBytes(
  bytes,
  status,
  headers: {
    'content-length': [(length ?? bytes.length).toString()],
    if (range != null) 'content-range': [range],
    if (etag != null) 'etag': [etag],
  },
);

void main() {
  OfflineHttp();
  late Directory dir;
  late File file;
  late List<Object?> completions;
  late List<(int, int)> progress;
  late FixtureAdapter fixture;
  const fixtureUrl = 'https://fixture.invalid/video.bin';
  const fixtureTag = '"fixture-v1"';
  File receipt() => File('${file.path}.pilidesk-range.json');

  void expectRequests(List<(String, String?)> expected) {
    expect(
      fixture.requests.map((r) => (r.headers['range'], r.headers['if-range'])),
      orderedEquals(expected),
    );
  }

  void expectRangeFailure(String message) {
    expect(
      completions.single,
      isA<FormatException>().having((e) => e.message, 'message', message),
    );
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('pilidesk-range-');
    file = File('${dir.path}/fixture.bin');
    completions = [];
    progress = [];
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  Future<DownloadManager> run(
    List<int> partial,
    ResponseBody Function(RequestOptions) respond, {
    int? receiptTotal,
  }) async {
    await file.writeAsBytes(partial);
    if (receiptTotal != null) {
      await receipt().writeAsString(
        jsonEncode({
          'uriDigest': sha256.convert(utf8.encode(fixtureUrl)).toString(),
          'etag': fixtureTag,
          'total': receiptTotal,
        }),
        flush: true,
      );
    }
    fixture = FixtureAdapter(respond);
    Request.http11Dio.httpClientAdapter = fixture;
    final manager = DownloadManager(
      url: 'https://fixture.invalid/video.bin',
      path: file.path,
      onReceiveProgress: (r, t) => progress.add((r, t)),
      onDone: ([error]) => completions.add(error),
    );
    await manager.task.timeout(const Duration(seconds: 10));
    expect(completions, hasLength(1), reason: 'exactly one terminal callback');
    return manager;
  }

  test('fresh full response completes with exact bytes', () async {
    final manager = await run([], (_) => response(200, [10, 20, 30, 40]));
    expect(manager.status, DownloadStatus.completed);
    expect(await file.readAsBytes(), [10, 20, 30, 40]);
    expect(completions.single, isNull);
    final request = fixture.requests.single;
    expect(request.headers['range'], isNull);
    expect(request.headers['accept-encoding'], 'identity');
    expect(request.extra['account'], isA<NoAccount>());
    expect(request.receiveTimeout, const Duration(seconds: 30));
  });

  test('valid 206 suffix with matching offset yields exact bytes', () async {
    final manager = await run(
      [10, 20],
      (_) => response(206, [30, 40], range: 'bytes 2-3/4', etag: fixtureTag),
      receiptTotal: 4,
    );
    expectRequests([('bytes=2-', fixtureTag)]);
    expect(manager.status, DownloadStatus.completed);
    expect(await file.readAsBytes(), [10, 20, 30, 40]);
    expect(completions.single, isNull);
    expect(progress.first, (2, 4));
    expect(progress.last, (4, 4));
    expect(receipt().existsSync(), isFalse);
  });

  test('ignored Range full 200 must replace stale prefix not append', () async {
    final manager = await run(
      [99, 98],
      (_) => response(200, [10, 20, 30, 40], etag: '"fixture-v2"'),
      receiptTotal: 4,
    );
    expectRequests([('bytes=2-', fixtureTag)]);
    expect(manager.status, DownloadStatus.completed);
    expect(await file.readAsBytes(), [10, 20, 30, 40]);
    expect(completions.single, isNull);
    expect(receipt().existsSync(), isFalse);
  });

  test(
    '206 wrong starting offset must not mark corrupted file complete',
    () async {
      final manager = await run(
        [10, 20],
        (_) =>
            response(206, [20, 30, 40], range: 'bytes 1-3/4', etag: fixtureTag),
        receiptTotal: 4,
      );
      expectRequests([('bytes=2-', fixtureTag), ('bytes=0-', null)]);
      expect(manager.status, DownloadStatus.failDownload);
      expectRangeFailure('Invalid or unverified content range');
      expect(await file.readAsBytes(), [10, 20]);
      expect(receipt().existsSync(), isTrue);
    },
  );

  test('206 malformed Content-Range must not report success', () async {
    final manager = await run(
      [10, 20],
      (_) => response(206, [30, 40], range: 'not-a-range', etag: fixtureTag),
      receiptTotal: 4,
    );
    expectRequests([('bytes=2-', fixtureTag), ('bytes=0-', null)]);
    expect(manager.status, DownloadStatus.failDownload);
    expectRangeFailure('Invalid or unverified content range');
    expect(await file.readAsBytes(), [10, 20]);
    expect(receipt().existsSync(), isTrue);
  });

  test('206 truncated body must not report success', () async {
    final manager = await run(
      [10, 20],
      (_) => response(
        206,
        [30],
        length: 2,
        range: 'bytes 2-3/4',
        etag: fixtureTag,
      ),
      receiptTotal: 4,
    );
    expectRequests([('bytes=2-', fixtureTag)]);
    expect(manager.status, DownloadStatus.failDownload);
    expectRangeFailure('Incomplete response body');
    expect(await file.readAsBytes(), [10, 20, 30]);
    expect(receipt().existsSync(), isTrue);
  });

  test('unverified partial prefix cannot be certified by a matching 206 offset alone', () async {
    final manager = await run([99, 98], (r) {
      final start = r.headers['range'];
      if (start == null || start == 'bytes=0-') {
        return response(200, [10, 20, 30, 40]);
      }
      return response(206, [30, 40], range: 'bytes 2-3/4');
    });
    if (manager.status == DownloadStatus.completed) {
      expect(await file.readAsBytes(), [10, 20, 30, 40]);
    } else {
      expect(completions.single, isNotNull);
    }
  });

  test('206 not covering remainder cannot be marked complete', () async {
    final manager = await run(
      [10, 20],
      (_) => response(206, [30, 40], range: 'bytes 2-3/5', etag: fixtureTag),
      receiptTotal: 5,
    );
    expectRequests([('bytes=2-', fixtureTag), ('bytes=0-', null)]);
    expect(manager.status, DownloadStatus.failDownload);
    expectRangeFailure('Invalid or unverified content range');
    expect(await file.readAsBytes(), [10, 20]);
    expect(receipt().existsSync(), isTrue);
  });

  test(
    '206 body larger than advertised range cannot be marked complete',
    () async {
      final manager = await run(
        [10, 20],
        (_) => response(
          206,
          [30, 40, 50],
          length: 2,
          range: 'bytes 2-3/4',
          etag: fixtureTag,
        ),
        receiptTotal: 4,
      );
      expectRequests([('bytes=2-', fixtureTag)]);
      expect(manager.status, DownloadStatus.failDownload);
      expectRangeFailure('Response exceeds expected byte count');
      expect(await file.readAsBytes(), [10, 20]);
      expect(receipt().existsSync(), isFalse);
    },
  );

  test('a throwing completion consumer is not invoked twice', () async {
    await file.writeAsBytes([]);
    Request.http11Dio.httpClientAdapter = FixtureAdapter(
      (_) => response(200, [10, 20]),
    );
    final manager = DownloadManager(
      url: 'https://fixture.invalid/video.bin',
      path: file.path,
      onReceiveProgress: null,
      onDone: ([error]) {
        completions.add(error);
        throw StateError('synthetic consumer exception');
      },
    );
    try {
      await manager.task;
    } catch (_) {}
    expect(completions, hasLength(1));
    expect(await file.readAsBytes(), [10, 20]);
  });

  test(
    'interrupted known-identity transfer resumes with If-Range and exact bytes',
    () async {
      await file.writeAsBytes([]);
      final first = FixtureAdapter(
        (_) => ResponseBody(
          (() async* {
            yield Uint8List.fromList([10, 20]);
            throw StateError('synthetic link interruption');
          })(),
          200,
          headers: {
            'content-length': ['4'],
            'etag': ['"fixture-v1"'],
          },
        ),
      );
      Request.http11Dio.httpClientAdapter = first;
      final initial = DownloadManager(
        url: 'https://fixture.invalid/video.bin',
        path: file.path,
        onReceiveProgress: null,
        onDone: ([error]) => completions.add(error),
      );
      await initial.task;
      expect(initial.status, DownloadStatus.failDownload);
      expect(await file.readAsBytes(), [10, 20]);
      expect(completions, hasLength(1));
      expect(completions.single, isNotNull);
      completions.clear();
      final resumed = FixtureAdapter((r) {
        expect(r.headers['range'], 'bytes=2-');
        expect(r.headers['if-range'], '"fixture-v1"');
        return ResponseBody.fromBytes(
          [30, 40],
          206,
          headers: {
            'content-length': ['2'],
            'content-range': ['bytes 2-3/4'],
            'etag': ['"fixture-v1"'],
          },
        );
      });
      Request.http11Dio.httpClientAdapter = resumed;
      final next = DownloadManager(
        url: 'https://fixture.invalid/video.bin',
        path: file.path,
        onReceiveProgress: null,
        onDone: ([error]) => completions.add(error),
      );
      await next.task;
      expect(next.status, DownloadStatus.completed);
      expect(await file.readAsBytes(), [10, 20, 30, 40]);
      expect(completions, [null]);
    },
  );

  test('pause during streaming retains partial and never calls successful completion', () async {
    final stream = StreamController<Uint8List>();
    final gotFirst = Completer<void>();
    await file.writeAsBytes([]);
    Request.http11Dio.httpClientAdapter = FixtureAdapter(
      (_) => ResponseBody(
        stream.stream,
        200,
        headers: {
          'content-length': ['4'],
          'etag': ['"fixture-v1"'],
        },
      ),
    );
    final manager = DownloadManager(
      url: 'https://fixture.invalid/video.bin',
      path: file.path,
      onReceiveProgress: (received, total) {
        if (received == 2 && !gotFirst.isCompleted) gotFirst.complete();
      },
      onDone: ([error]) => completions.add(error),
    );
    stream.add(Uint8List.fromList([10, 20]));
    await gotFirst.future.timeout(const Duration(seconds: 5));
    final paused = manager.cancel(isDelete: false);
    unawaited(stream.close());
    await paused.timeout(const Duration(seconds: 5));
    expect(manager.status, DownloadStatus.pause);
    expect(completions, hasLength(1));
    expect(completions.single, isNotNull);
    expect(await file.readAsBytes(), [10, 20]);
  });

  test('a changed ETag on 206 causes a bounded full replacement', () async {
    await file.writeAsBytes([]);
    Request.http11Dio.httpClientAdapter = FixtureAdapter(
      (_) => ResponseBody(
        (() async* {
          yield Uint8List.fromList([99, 98]);
          throw StateError('synthetic interruption');
        })(),
        200,
        headers: {
          'content-length': ['4'],
          'etag': ['"fixture-v1"'],
        },
      ),
    );
    final initial = DownloadManager(
      url: 'https://fixture.invalid/video.bin',
      path: file.path,
      onReceiveProgress: null,
      onDone: ([error]) => completions.add(error),
    );
    await initial.task;
    expect(await file.readAsBytes(), [99, 98]);
    completions.clear();
    final changed = FixtureAdapter((r) {
      if (r.headers['range'] == 'bytes=2-') {
        return ResponseBody.fromBytes(
          [30, 40],
          206,
          headers: {
            'content-length': ['2'],
            'content-range': ['bytes 2-3/4'],
            'etag': ['"fixture-v2"'],
          },
        );
      }
      return ResponseBody.fromBytes(
        [10, 20, 30, 40],
        200,
        headers: {
          'content-length': ['4'],
          'etag': ['"fixture-v2"'],
        },
      );
    });
    Request.http11Dio.httpClientAdapter = changed;
    final next = DownloadManager(
      url: 'https://fixture.invalid/video.bin',
      path: file.path,
      onReceiveProgress: null,
      onDone: ([error]) => completions.add(error),
    );
    await next.task;
    expect(changed.requests, hasLength(2));
    expect(next.status, DownloadStatus.completed);
    expect(await file.readAsBytes(), [10, 20, 30, 40]);
    expect(completions, [null]);
    expect(
      await dir.list().toList(),
      hasLength(1),
      reason: 'completed download leaves no resume metadata',
    );
  });

  test('failure before iterating response releases the stream', () async {
    await file.writeAsBytes([]);
    final canceled = Completer<void>();
    final stream = StreamController<Uint8List>(
      onCancel: () {
        if (!canceled.isCompleted) canceled.complete();
      },
    );
    Request.http11Dio.httpClientAdapter = FixtureAdapter(
      (_) => ResponseBody(
        stream.stream,
        200,
        headers: {
          'content-length': ['2'],
        },
      ),
    );
    final manager = DownloadManager(
      url: 'https://fixture.invalid/video.bin',
      path: file.path,
      onReceiveProgress: (_, _) =>
          throw StateError('synthetic early consumer failure'),
      onDone: ([error]) => completions.add(error),
    );
    await manager.task.timeout(const Duration(seconds: 5));
    expect(manager.status, DownloadStatus.failDownload);
    expect(completions, hasLength(1));
    expect(completions.single, isNotNull);
    try {
      await canceled.future.timeout(const Duration(seconds: 1));
    } finally {
      unawaited(stream.close());
    }
  });

  test(
    'full unknown content length reports exact observed total at normal EOF',
    () async {
      final manager = await run(
        [],
        (_) => ResponseBody.fromBytes([10, 20, 30, 40], 200, headers: {}),
      );
      expect(manager.status, DownloadStatus.completed);
      expect(await file.readAsBytes(), [10, 20, 30, 40]);
      expect(progress.last, (4, 4));
    },
  );

  test('416 may certify a complete receipt only with matching representation and total', () async {
    await file.writeAsBytes([]);
    Request.http11Dio.httpClientAdapter = FixtureAdapter(
      (_) => ResponseBody(
        (() async* {
          yield Uint8List.fromList([10, 20, 30, 40]);
          throw StateError('synthetic failure just before EOF');
        })(),
        200,
        headers: {
          'content-length': ['4'],
          'etag': ['"fixture-v1"'],
        },
      ),
    );
    final initial = DownloadManager(
      url: 'https://fixture.invalid/video.bin',
      path: file.path,
      onReceiveProgress: null,
      onDone: ([error]) => completions.add(error),
    );
    await initial.task;
    expect(initial.status, DownloadStatus.failDownload);
    expect(await file.readAsBytes(), [10, 20, 30, 40]);
    completions.clear();
    Request.http11Dio.httpClientAdapter = FixtureAdapter((r) {
      expect(r.headers['range'], 'bytes=4-');
      expect(r.headers['if-range'], '"fixture-v1"');
      return ResponseBody.fromBytes(
        [],
        416,
        headers: {
          'content-length': ['0'],
          'content-range': ['bytes */4'],
          'etag': ['"fixture-v1"'],
        },
      );
    });
    final next = DownloadManager(
      url: 'https://fixture.invalid/video.bin',
      path: file.path,
      onReceiveProgress: null,
      onDone: ([error]) => completions.add(error),
    );
    await next.task;
    expect(next.status, DownloadStatus.completed);
    expect(await file.readAsBytes(), [10, 20, 30, 40]);
    expect(completions, [null]);
    expect(await dir.list().toList(), hasLength(1));
  });

  test('416 mismatching total must not report success', () async {
    final manager = await run(
      [10, 20],
      (_) => response(416, [], range: 'bytes */8', etag: fixtureTag),
      receiptTotal: 2,
    );
    expectRequests([('bytes=2-', fixtureTag), ('bytes=0-', null)]);
    expect(manager.status, DownloadStatus.failDownload);
    expectRangeFailure('Unverified unsatisfied range');
    expect(await file.readAsBytes(), [10, 20]);
    expect(receipt().existsSync(), isTrue);
  });

  test(
    '416 same size without representation continuity must not certify data',
    () async {
      final manager = await run([
        99,
        98,
      ], (_) => response(416, [], range: 'bytes */2'));
      expect(manager.status, isNot(DownloadStatus.completed));
      expect(completions.single, isNotNull);
    },
  );

  test(
    '416 same size may safely recover by complete 200 replacement',
    () async {
      final manager = await run([99, 98], (r) {
        final start = r.headers['range'];
        if (start == null || start == 'bytes=0-') {
          return response(200, [10, 20]);
        }
        return response(416, [], range: 'bytes */2');
      });
      // If recovery is unavailable, a truthful failure is also safe.
      if (manager.status == DownloadStatus.completed) {
        expect(await file.readAsBytes(), [10, 20]);
        expect(completions.single, isNull);
      } else {
        expect(completions.single, isNotNull);
      }
    },
  );

  test('empty 200 is not a completed media stream', () async {
    final manager = await run([], (_) => response(200, []));
    expect(manager.status, DownloadStatus.failDownload);
    expect(completions.single, isNotNull);
  });

  test(
    'a partial representation mislabelled as a full 200 is rejected',
    () async {
      final manager = await run([
        9,
      ], (_) => response(200, [2, 3], range: 'bytes 1-2/3'));
      expect(manager.status, DownloadStatus.failDownload);
      expect(await file.readAsBytes(), [9]);
      expect(completions.single, isNotNull);
    },
  );

  test('a pause at the last progress callback cannot become success', () async {
    Request.http11Dio.httpClientAdapter = FixtureAdapter(
      (_) => ResponseBody.fromBytes([1, 2, 3], 200),
    );
    late final DownloadManager manager;
    manager = DownloadManager(
      url: 'https://fixture.invalid/video.bin',
      path: file.path,
      onReceiveProgress: (r, t) {
        if (r == 3 && t == 3) unawaited(manager.cancel(isDelete: false));
      },
      onDone: ([error]) => completions.add(error),
    );
    await manager.task;
    expect(manager.status, DownloadStatus.pause);
    expect(completions.single, isNotNull);
  });
}
