import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/login_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/accounts/account_manager/account_mgr.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'offline_http.dart';

LoginAccount fixture(int mid) => LoginAccount(
  cookieJar: BiliCookieJar.fromJson({
    'DedeUserID': '$mid',
    'SESSDATA': 'fixture-session-$mid',
    'bili_jct': 'fixture-csrf-$mid',
  }),
  buvid: 'fixture-buvid',
);

void main() {
  final http = OfflineHttp(anonymous: true);
  late List<Account> savedModes;
  setUpAll(() async {
    GStorage.regAdapter();
    Accounts.account = await Hive.openBox<LoginAccount>('account');
    savedModes = List.of(Accounts.accountMode);
  });
  setUp(() async {
    await Accounts.account.clear();
    Request.dio.interceptors
      ..clear()
      ..add(AccountManager());
  });
  tearDown(() {
    Accounts.accountMode.setAll(0, savedModes);
  });

  test(
    'stale original account deletion must not delete same-UID replacement',
    () async {
      final old = fixture(222), replacement = fixture(222);
      await Accounts.account.put('222', old);
      expect(old.mid, 222);
      await Accounts.account.put('222', replacement);
      await old.delete();
      expect(identical(Accounts.account.get('222'), replacement), isTrue);
    },
  );

  test('late user-info response from a previous main must not overwrite coin state', () async {
    final a = fixture(111), b = fixture(222);
    Accounts.accountMode[AccountType.main.index] = a;
    final gate = Completer<void>(), started = Completer<void>();
    http.respond = (options) async {
      started.complete();
      await gate.future;
      return Response(
        requestOptions: options,
        data: {
          'code': 0,
          'data': {'isLogin': true, 'mid': 111, 'money': 1.0},
        },
      );
    };
    final pending = UserHttp.userInfo();
    await started.future.timeout(const Duration(seconds: 5));
    Accounts.accountMode[AccountType.main.index] = b;
    GlobalData().coins = 99;
    gate.complete();
    await pending;
    expect(GlobalData().coins, 99);
  });
  test(
    'same UID re-login preserves selected roles and retires old request owner',
    () async {
      final old = fixture(222), replacement = fixture(222);
      old.type.addAll({AccountType.video, AccountType.recommend});
      await Accounts.account.put('222', old);
      Accounts.accountMode[AccountType.video.index] = old;
      Accounts.accountMode[AccountType.recommend.index] = old;
      await Accounts.installLogin(replacement);
      expect(replacement.type, {AccountType.video, AccountType.recommend});
      expect(identical(Accounts.video, replacement), isTrue);
      expect(
        identical(Accounts.get(AccountType.recommend), replacement),
        isTrue,
      );
      expect(old.onChange(), isNull);
      await Accounts.deleteAll({old});
      expect(identical(Accounts.account.get('222'), replacement), isTrue);
      expect(identical(Accounts.video, replacement), isTrue);
    },
  );

  test(
    'native cookie URL uses a valid HTTPS host without broadening scope',
    () {
      final cookie = Cookie('SESSDATA', 'fixture')
        ..domain = '.bilibili.com'
        ..path = '/';
      expect(
        LoginUtils.cookieOrigin(cookie).toString(),
        'https://bilibili.com/',
      );
      cookie
        ..domain = 'www.bilibili.com'
        ..path = '/notes';
      expect(
        LoginUtils.cookieOrigin(cookie).toString(),
        'https://www.bilibili.com/notes',
      );
      for (final domain in [
        'bilibili.com.fixture.invalid',
        '..bilibili.com',
        'a..bilibili.com',
        'evil.invalid',
      ]) {
        cookie.domain = domain;
        expect(LoginUtils.cookieOrigin(cookie), isNull, reason: domain);
      }
    },
  );
  test(
    'batch role selection publishes both roles before asynchronous work',
    () async {
      final old = fixture(222), a = fixture(333), b = fixture(444);
      old.type.addAll({AccountType.video, AccountType.recommend});
      a.activated = b.activated = true;
      await Accounts.account.putAll({'222': old, '333': a, '444': b});
      Accounts.accountMode[AccountType.video.index] = old;
      Accounts.accountMode[AccountType.recommend.index] = old;
      final pending = Accounts.setModes({
        AccountType.video: a,
        AccountType.recommend: b,
      });
      expect(identical(Accounts.video, a), isTrue);
      expect(identical(Accounts.get(AccountType.recommend), b), isTrue);
      await pending;
      expect(old.type, isEmpty);
      expect(a.type, {AccountType.video});
      expect(b.type, {AccountType.recommend});
    },
  );
  test(
    'retired explicit account cannot send old credentials to transport',
    () async {
      final old = fixture(222)..retire();
      var requests = 0;
      http.respond = (options) {
        requests++;
        return Response(requestOptions: options, data: {'code': 0});
      };
      await expectLater(
        Request.dio.get(
          Api.userInfo,
          options: Options(extra: {'account': old}),
        ),
        throwsA(
          isA<DioException>().having(
            (error) => error.type,
            'type',
            DioExceptionType.cancel,
          ),
        ),
      );
      expect(requests, 0);
    },
  );
}
