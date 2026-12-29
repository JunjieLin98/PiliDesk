import 'dart:async';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'offline_http.dart';

LoginAccount accountFixture(int id) => LoginAccount(
  cookieJar: BiliCookieJar.fromJson({
    'DedeUserID': '$id',
    'SESSDATA': 'synthetic-session-$id',
    'bili_jct': 'synthetic-csrf-$id',
  }),
  buvid: 'fixture',
);

void main() {
  final http = OfflineHttp(anonymous: true);
  late List<Account> saved;
  late LoginAccount account;
  setUp(() {
    saved = List.of(Accounts.accountMode);
    account = accountFixture(111);
    Accounts.accountMode[AccountType.video.index] = account;
  });
  tearDown(() => Accounts.accountMode.setAll(0, saved));
  Future<void> cachedWbi() => GStorage.localCache.putAll({
    LocalCacheKey.timeStamp: DateTime.now().millisecondsSinceEpoch,
    LocalCacheKey.mixinKey: 'b' * 32,
  });
  Future<bool> boundUrl(AccountRoleScope scope) async {
    final result = await VideoHttp.videoUrl(
      bvid: 'fixture',
      cid: 10,
      qn: 80,
      epid: 8,
      tryLook: false,
      videoType: VideoType.ugc,
      accountScope: scope,
    );
    return result.isSuccess;
  }

  test(
    'role change during uncached WBI signing prevents bound video dispatch',
    () async {
      final started = Completer<void>(), release = Completer<void>();
      final paths = <String>[];
      http.respond = (request) async {
        paths.add(request.path);
        expect(request.path, Api.userInfo);
        started.complete();
        await release.future;
        return Response(
          requestOptions: request,
          data: {
            'code': 0,
            'data': {
              'wbi_img': {
                'img_url': 'https://fixture.invalid/${'a' * 32}.png',
                'sub_url': 'https://fixture.invalid/${'b' * 32}.png',
              },
            },
          },
        );
      };
      final pending = boundUrl(AccountRoleScope(AccountType.video));
      try {
        await started.future.timeout(const Duration(seconds: 3));
        Accounts.accountMode[AccountType.video.index] = accountFixture(222);
        release.complete();
        expect(await pending, isFalse);
        expect(paths, [Api.userInfo]);
      } finally {
        if (!release.isCompleted) release.complete();
        await pending;
      }
    },
  );

  test('bound video fallback preserves the same account object', () async {
    await cachedWbi();
    final paths = <String>[];
    http.respond = (request) {
      paths.add(request.path);
      expect(request.extra['account'], same(account));
      return Response(
        requestOptions: request,
        data: {'code': -404, 'message': 'fixture'},
      );
    };
    expect(await boundUrl(AccountRoleScope(AccountType.video)), isFalse);
    expect(paths, [Api.ugcUrl, Api.ogvUrl]);
  });

  test(
    'late first fallback response may not begin a second account request',
    () async {
      await cachedWbi();
      final started = Completer<void>(), release = Completer<void>();
      final paths = <String>[];
      http.respond = (request) async {
        paths.add(request.path);
        expect(request.extra['account'], same(account));
        started.complete();
        await release.future;
        return Response(
          requestOptions: request,
          data: {'code': -404, 'message': 'fixture'},
        );
      };
      final pending = boundUrl(AccountRoleScope(AccountType.video));
      try {
        await started.future;
        Accounts.accountMode[AccountType.video.index] = accountFixture(222);
        release.complete();
        expect(await pending, isFalse);
        expect(paths, [Api.ugcUrl]);
      } finally {
        if (!release.isCompleted) release.complete();
        await pending;
      }
    },
  );

  test(
    'main and heartbeat requests retain their distinct role authority',
    () async {
      await cachedWbi();
      final main = accountFixture(333), heartbeat = accountFixture(444);
      Accounts.accountMode[AccountType.main.index] = main;
      Accounts.accountMode[AccountType.heartbeat.index] = heartbeat;
      final paths = <String>[];
      http.respond = (request) {
        paths.add(request.path);
        expect(
          request.extra['account'],
          same(request.path == Api.playInfo ? main : heartbeat),
        );
        return Response(
          requestOptions: request,
          data: {'code': -1, 'message': 'fixture'},
        );
      };
      final first = await VideoHttp.playInfo(
        bvid: 'fixture',
        cid: 10,
        accountScope: AccountRoleScope(AccountType.main),
      );
      final second = await VideoHttp.videoIntro(
        bvid: 'fixture',
        accountScope: AccountRoleScope(AccountType.heartbeat),
      );
      expect(first.isSuccess, isFalse);
      expect(second.isSuccess, isFalse);
      expect(paths, [Api.playInfo, Api.videoIntro]);
    },
  );
}
