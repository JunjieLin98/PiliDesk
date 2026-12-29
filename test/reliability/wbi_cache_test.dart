import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'offline_http.dart';

import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/wbi_sign.dart';

// Synthetic metadata only; no real session, auth key, signed request or server.
Response<dynamic> fixture({bool valid = true, String keyChar = 'a'}) =>
    Response<dynamic>(
      requestOptions: RequestOptions(path: '/fixture'),
      data: {
        'data': {
          'wbi_img': valid
              ? {
                  'img_url': 'https://fixture.invalid/${keyChar * 32}.png',
                  'sub_url': 'https://fixture.invalid/${keyChar * 32}.png',
                }
              : <String, String>{},
        },
      },
    );

void main() {
  final http = OfflineHttp();
  late Box box;
  late int reads;
  final expected = 'a' * 32;

  setUp(() {
    box = GStorage.localCache;
    reads = 0;
    http.respond = (_) {
      reads++;
      return fixture();
    };
  });

  test(
    'same calendar day reuses valid persisted cache without fetch',
    () async {
      await box.put(
        LocalCacheKey.timeStamp,
        DateTime.now().millisecondsSinceEpoch,
      );
      await box.put(LocalCacheKey.mixinKey, expected);
      expect(await WbiSign.getWbiKeys(), expected);
      expect(reads, 0);
    },
  );

  test(
    'same day-of-month in previous year is stale and must refresh',
    () async {
      final now = DateTime.now();
      final stale = DateTime(now.year - 1, now.month, now.day);
      await box.put(LocalCacheKey.timeStamp, stale.millisecondsSinceEpoch);
      await box.put(LocalCacheKey.mixinKey, 'b' * 32);
      expect(await WbiSign.getWbiKeys(), expected);
      expect(reads, 1);
    },
  );

  test(
    'transport failure does not memoize rejected future or mark cache fresh',
    () async {
      http.respond = (_) {
        if (++reads == 1) throw StateError('synthetic transport failure');
        return fixture();
      };
      try {
        await WbiSign.getWbiKeys();
      } catch (_) {}
      expect(
        box.get(LocalCacheKey.timeStamp),
        isNull,
        reason: 'only a valid fetched result may become fresh',
      );
      expect(await WbiSign.getWbiKeys(), expected);
      expect(reads, 2);
    },
  );

  test(
    'a rejected transport future cannot poison the next invocation',
    () async {
      http.respond = (_) {
        if (++reads == 1) throw StateError('synthetic transport failure');
        return fixture();
      };
      try {
        await WbiSign.getWbiKeys();
      } catch (_) {}
      expect(await WbiSign.getWbiKeys(), expected);
      expect(reads, 2);
    },
  );

  test('after successful fetch crossing date revalidates rather than retaining a future', () async {
    expect(await WbiSign.getWbiKeys(), expected);
    final now = DateTime.now();
    await box.put(
      LocalCacheKey.timeStamp,
      now.subtract(const Duration(days: 1)).millisecondsSinceEpoch,
    );
    http.respond = (_) {
      reads++;
      return fixture(keyChar: 'b');
    };
    expect(await WbiSign.getWbiKeys(), 'b' * 32);
    expect(reads, 2);
  });

  test('malformed response does not prevent retry on same day', () async {
    http.respond = (_) => fixture(valid: ++reads > 1);
    try {
      await WbiSign.getWbiKeys();
    } catch (_) {}
    expect(await WbiSign.getWbiKeys(), expected);
    expect(reads, 2);
  });

  test('concurrent calls share one in-flight request, later read uses persisted result', () async {
    final pending = Completer<Response<dynamic>>();
    http.respond = (_) {
      reads++;
      return pending.future;
    };
    final a = Future<String>.value(WbiSign.getWbiKeys());
    final b = Future<String>.value(WbiSign.getWbiKeys());
    await Future<void>.delayed(Duration.zero);
    pending.complete(fixture());
    expect(await a, expected);
    expect(await b, expected);
    expect(reads, 1);
    expect(await WbiSign.getWbiKeys(), expected);
    expect(reads, 1);
  });

  test('empty persisted key is not a valid successful cache', () async {
    await box.put(
      LocalCacheKey.timeStamp,
      DateTime.now().millisecondsSinceEpoch,
    );
    await box.put(LocalCacheKey.mixinKey, '');
    expect(await WbiSign.getWbiKeys(), expected);
    expect(reads, 1);
  });

  test('corrupt persisted timestamp is treated as a miss', () async {
    await box.put(LocalCacheKey.timeStamp, 9000000000000000);
    await box.put(LocalCacheKey.mixinKey, 'b' * 32);
    expect(await WbiSign.getWbiKeys(), expected);
    expect(reads, 1);
  });
  test(
    'an empty cache result releases all waiters for a fresh retry',
    () async {
      http.respond = (_) => fixture(valid: ++reads > 1);
      final keys = await Future.wait(
        List.generate(4, (_) => Future<String>.value(WbiSign.getWbiKeys())),
      );
      expect(keys, everyElement(''));
      expect(reads, 1);
      expect(box.get(LocalCacheKey.timeStamp), isNull);
      expect(await WbiSign.getWbiKeys(), expected);
      expect(reads, 2);
    },
  );
}
