import 'dart:convert';
import 'dart:typed_data';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/login.dart';
import 'package:PiliPlus/http/retry_interceptor.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/pages/login/controller.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/accounts/account_manager/account_mgr.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'offline_http.dart';

class _LoginAdapter implements HttpClientAdapter {
  int exchangeStatus = 200;
  final requests =
      <({String path, Map<String, dynamic> headers, Object? account})>[];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    requests.add((
      path: options.path,
      headers: Map.of(options.headers),
      account: options.extra['account'],
    ));
    expect(options.path, anyOf(Api.webExchangeCookie, Api.safeCenterSecVerify));
    return ResponseBody.fromString(
      jsonEncode({
        'code': 0,
        'data': {'code': 'fixture'},
      }),
      options.path == Api.webExchangeCookie ? exchangeStatus : 200,
      headers: {
        'content-type': ['application/json'],
        if (exchangeStatus == 302 && options.path == Api.webExchangeCookie)
          'location': ['https://www.bilibili.com/'],
        'set-cookie': [
          'DedeUserID=222; Domain=.bilibili.com; Path=/; Secure',
          'SESSDATA=new-fixture==; Domain=.bilibili.com; Path=/; Secure',
          'bili_jct=new-csrf; Domain=.bilibili.com; Path=/; Secure',
        ],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

LoginAccount _owner() => LoginAccount(
  cookieJar: BiliCookieJar.fromJson({
    'DedeUserID': '111',
    'SESSDATA': 'old-fixture',
    'bili_jct': 'old-csrf',
  }),
  buvid: 'fixture-device',
);

Future<Map<String, String>> _cookies(Account account) async => {
  for (final c in await account.cookieJar.loadForRequest(
    Uri.parse('https://passport.bilibili.com/'),
  ))
    c.name: c.value,
};

void main() {
  OfflineHttp(anonymous: true);
  late _LoginAdapter adapter;
  late Account savedMain;
  setUpAll(() async {
    GStorage.regAdapter();
    Accounts.account = await Hive.openBox<LoginAccount>('account');
    savedMain = Accounts.main;
  });
  setUp(() async {
    await Accounts.account.clear();
    await AnonymousAccount().cookieJar.deleteAll();
    adapter = _LoginAdapter();
    final dio = Request.dio;
    dio
      ..httpClientAdapter = adapter
      ..interceptors.clear()
      ..interceptors.addAll([RetryInterceptor(dio, 0, 0), AccountManager()]);
  });
  tearDown(() {
    Accounts.accountMode[AccountType.main.index] = savedMain;
  });

  for (final loggedIn in [true, false]) {
    test(
      'risk-control login exchange never alters ${loggedIn ? 'signed-in' : 'guest'} account',
      () async {
        final owner = _owner();
        final guest = AnonymousAccount();
        Accounts.accountMode[AccountType.main.index] = loggedIn ? owner : guest;
        final oldOwner = await _cookies(owner);
        final oldGuest = await _cookies(guest);
        final result = await LoginHttp.webExchangeCookie(
          source: 'main_web',
          code: 'fixture-only',
          goUrl: 'https://www.bilibili.com/',
        );
        expect(result['status'], isTrue);
        expect(result['cookies']['SESSDATA'], 'new-fixture==');
        expect(await _cookies(owner), oldOwner);
        expect(await _cookies(guest), oldGuest);
        expect(adapter.requests.single.headers['cookie'], isNull);
        expect(adapter.requests.single.account, isA<NoAccount>());
        expect(Accounts.account.isEmpty, isTrue);
      },
    );
  }

  test(
    'risk-control verification request does not bind the existing user',
    () async {
      final owner = _owner();
      Accounts.accountMode[AccountType.main.index] = owner;
      final old = await _cookies(owner);
      final result = await LoginHttp.safeCenterSecVerify(
        tmpCode: 'fixture',
        captchaKey: 'fixture',
        code: 'fixture',
      );
      expect(result['status'], isTrue);
      expect(await _cookies(owner), old);
      expect(adapter.requests.single.headers['cookie'], isNull);
      expect(adapter.requests.single.account, isA<NoAccount>());
    },
  );

  test('pasted cookie validation normalizes whitespace and preserves embedded equals', () {
    final header = LoginPageController.validateCookie(
      '  DedeUserID=222 ; SESSDATA=fixture== ; bili_jct=csrf; ; ',
    );
    expect(header, 'DedeUserID=222; SESSDATA=fixture==; bili_jct=csrf');
  });

  test('cookie exchange consumes its redirect response without sending another request', () async {
    adapter.exchangeStatus = 302;
    final owner = _owner();
    Accounts.accountMode[AccountType.main.index] = owner;
    final old = await _cookies(owner);
    final result = await LoginHttp.webExchangeCookie(
      source: 'main_web',
      code: 'fixture',
      goUrl: 'https://www.bilibili.com/',
    );
    expect(result['status'], isTrue);
    expect(result['cookies']['SESSDATA'], 'new-fixture==');
    expect(adapter.requests, hasLength(1));
    expect(await _cookies(owner), old);
  });

  test(
    'endpoint classification protects callers that omit explicit account',
    () async {
      final owner = _owner();
      Accounts.accountMode[AccountType.main.index] = owner;
      final old = await _cookies(owner);
      await Request.dio.post<dynamic>(
        Api.safeCenterSecVerify,
        data: {'fixture': 'fixture'},
      );
      expect(adapter.requests.single.account, isA<NoAccount>());
      expect(await _cookies(owner), old);
    },
  );

  test('validated and persisted Cookie map preserves equals and rejects conflicting values', () {
    final parsed = LoginPageController.parseLoginCookie(
      ' DedeUserID=222; SESSDATA=fixture==; bili_jct=csrf; ; ',
    );
    expect(parsed, {
      'DedeUserID': '222',
      'SESSDATA': 'fixture==',
      'bili_jct': 'csrf',
    });
    expect(BiliCookieJar.fromJson(parsed).toJson()['SESSDATA'], 'fixture==');
    expect(
      () => LoginPageController.parseLoginCookie(
        'DedeUserID=222; DedeUserID=333',
      ),
      throwsFormatException,
    );
  });
}
