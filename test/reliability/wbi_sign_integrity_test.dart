import 'dart:convert';

import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/wbi_sign.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'offline_http.dart';
import 'wbi_cache_test.dart' show fixture;

void main() {
  final http = OfflineHttp();
  test('corrupt same-day cached 32-character key is refreshed', () async {
    final box = GStorage.localCache;
    await box.putAll({
      LocalCacheKey.timeStamp: DateTime.now().millisecondsSinceEpoch,
      LocalCacheKey.mixinKey: '!' * 32,
    });
    var reads = 0;
    http.respond = (_) {
      reads++;
      return fixture();
    };
    expect(await WbiSign.getWbiKeys(), 'a' * 32);
    expect(reads, 1);
  });
  test(
    'failed metadata returns no invalid signature or parameter mutation',
    () async {
      http.respond = (_) => fixture(valid: false);
      final params = <String, Object>{'mid': 123};
      await expectLater(WbiSign.makSign(params), throwsStateError);
      expect(params, {'mid': 123});
    },
  );
  test('re-signing excludes stale w_rid', () {
    final key = 'a' * 32;
    final params = <String, Object>{'foo': 'example', 'w_rid': 'stale'};
    WbiSign.encWbi(params, key);
    final expected = md5
        .convert(utf8.encode('foo=example&wts=${params['wts']}$key'))
        .toString();
    expect(params['w_rid'], expected);
  });

  test('China midnight refreshes even while UTC date is unchanged', () async {
    final box = GStorage.localCache;
    await box.putAll({
      LocalCacheKey.timeStamp: DateTime.utc(
        2026,
        12,
        29,
        15,
        59,
        59,
      ).millisecondsSinceEpoch,
      LocalCacheKey.mixinKey: 'b' * 32,
    });
    var reads = 0;
    http.respond = (_) {
      reads++;
      return fixture();
    };
    expect(
      await WbiSign.getWbiKeys(now: DateTime.utc(2026, 12, 29, 16)),
      'a' * 32,
    );
    expect(reads, 1);
  });

  test(
    'UTC midnight does not refresh during the same China calendar day',
    () async {
      final box = GStorage.localCache;
      await box.putAll({
        LocalCacheKey.timeStamp: DateTime.utc(
          2026,
          12,
          29,
          23,
          59,
          59,
        ).millisecondsSinceEpoch,
        LocalCacheKey.mixinKey: 'b' * 32,
      });
      var reads = 0;
      http.respond = (_) {
        reads++;
        return fixture();
      };
      expect(
        await WbiSign.getWbiKeys(now: DateTime.utc(2026, 12, 30)),
        'b' * 32,
      );
      expect(reads, 0);
    },
  );
}
