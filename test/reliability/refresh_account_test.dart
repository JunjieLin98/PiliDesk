import 'dart:async';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/refresh.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/accounts/account_manager/account_mgr.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:hive_ce/hive.dart';

import 'offline_http.dart';

LoginAccount fixture(int mid) => LoginAccount(
  cookieJar: BiliCookieJar.fromJson({
    'DedeUserID': '$mid',
    'SESSDATA': 'old-session-$mid',
    'bili_jct': 'old-csrf-$mid',
  }),
  accessKey: 'old-access-$mid',
  refresh: 'old-refresh-$mid',
  expiresIn: 1,
  buvid: 'fixture-buvid-$mid',
);

Map<String, dynamic> rotated(int mid) => {
  'code': 0,
  'data': {
    'status': 0,
    'cookie_info': {
      'cookies': [
        {'name': 'SESSDATA', 'value': 'new-session-$mid'},
        {'name': 'bili_jct', 'value': 'new-csrf-$mid'},
        {'name': 'DedeUserID', 'value': '$mid'},
      ],
    },
    'token_info': {
      'access_token': 'new-access-$mid',
      'refresh_token': 'new-refresh-$mid',
      'expires_in': 2592000,
    },
  },
};

class CookieResponseAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async => ResponseBody.fromString(
    '{"code":0}',
    200,
    headers: {
      'content-type': ['application/json'],
      'set-cookie': [
        'SESSDATA=unconfirmed-fixture; Domain=.bilibili.com; Path=/; Secure',
      ],
    },
  );
  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var clipboardWrites = 0;
  // Explicitly intercept clipboard writes in this isolate. Never touch the
  // actual desktop clipboard, even with synthetic credentials.
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') clipboardWrites++;
        return null;
      });
  final http = OfflineHttp(anonymous: true);
  late Account savedMain;
  setUpAll(() async {
    GStorage.regAdapter();
    Accounts.account = await Hive.openBox<LoginAccount>('account');
    savedMain = Accounts.main;
  });
  setUp(() async {
    clipboardWrites = 0;
    await Accounts.account.clear();
    Request.dio
      ..interceptors.clear()
      ..interceptors.add(AccountManager());
  });
  tearDown(() {
    expect(clipboardWrites, 0, reason: 'Refresh must never copy credentials');
    Accounts.accountMode[AccountType.main.index] = savedMain;
  });

  test(
    'confirm refresh binds the refreshing account, not current main',
    () async {
      final a = fixture(111), b = fixture(222);
      Accounts.accountMode[AccountType.main.index] = a;
      RequestOptions? request;
      http.respond = (options) {
        request = options;
        return Response(requestOptions: options, data: {'code': 0});
      };
      expect(
        (await RefreshHttp.confirmRefresh(
          b,
          session: 'new-session-222',
        )).isSuccess,
        isTrue,
      );
      expect(request!.path, Api.confirmRefresh);
      expect(identical(request!.extra['account'], b), isTrue);
      expect(
        request!.headers['cookie'].toString(),
        contains('old-session-222'),
      );
      expect(
        request!.headers['cookie'].toString(),
        isNot(contains('old-session-111')),
      );
    },
  );

  test(
    'concurrent refresh is single-flight and uses rotated csrf/grpc metadata',
    () async {
      final a = fixture(111), b = fixture(222);
      Accounts.accountMode[AccountType.main.index] = a;
      await Accounts.account.put('222', b);
      expect(b.csrf, 'old-csrf-222');
      expect(b.grpcHeaders['authorization'], 'identify_v1 old-access-222');
      final started = Completer<void>(), hold = Completer<void>();
      int requests = 0;
      http.respond = (options) async {
        if (options.path == Api.refreshToken) {
          requests++;
          if (!started.isCompleted) started.complete();
          await hold.future;
          return Response(requestOptions: options, data: rotated(222));
        }
        expect(options.path, Api.confirmRefresh);
        return Response(requestOptions: options, data: {'code': 0});
      };
      final first = b.refreshTokenIfNeeded();
      await started.future.timeout(const Duration(seconds: 5));
      final second = b.refreshTokenIfNeeded();
      hold.complete();
      await Future.wait([first, second]);
      expect(requests, 1);
      expect(b.csrf, 'new-csrf-222');
      expect(b.grpcHeaders['authorization'], 'identify_v1 new-access-222');
    },
  );

  test(
    'delete during refresh cannot confirm or resurrect old account',
    () async {
      final b = fixture(222);
      await Accounts.account.put('222', b);
      final started = Completer<void>(), hold = Completer<void>();
      int confirmations = 0;
      http.respond = (options) async {
        if (options.path == Api.refreshToken) {
          started.complete();
          await hold.future;
          return Response(requestOptions: options, data: rotated(222));
        }
        expect(options.path, Api.confirmRefresh);
        confirmations++;
        return Response(requestOptions: options, data: {'code': 0});
      };
      final pending = b.refreshTokenIfNeeded();
      await started.future.timeout(const Duration(seconds: 5));
      await b.delete();
      hold.complete();
      await pending;
      expect(confirmations, 0);
      expect(Accounts.account.get('222'), isNull);
      expect(b.cookieJar.toList(), isEmpty);
    },
  );
  test(
    'rotating one stored account invalidates cached csrf and grpc auth',
    () async {
      final b = fixture(222);
      await Accounts.account.put('222', b);
      expect(b.csrf, 'old-csrf-222');
      expect(b.grpcHeaders['authorization'], 'identify_v1 old-access-222');
      http.respond = (options) => Response(
        requestOptions: options,
        data: options.path == Api.refreshToken ? rotated(222) : {'code': 0},
      );
      await b.refreshTokenIfNeeded();
      expect(b.csrf, 'new-csrf-222');
      expect(b.grpcHeaders['authorization'], 'identify_v1 new-access-222');
    },
  );

  test('wrong-account refresh payload is not confirmed or applied', () async {
    final b = fixture(222);
    await Accounts.account.put('222', b);
    var confirmations = 0;
    http.respond = (options) {
      if (options.path == Api.refreshToken) {
        return Response(requestOptions: options, data: rotated(333));
      }
      confirmations++;
      return Response(requestOptions: options, data: {'code': 0});
    };
    await b.refreshTokenIfNeeded();
    expect(confirmations, 0);
    expect(b.accessKey, 'old-access-222');
    expect(b.cookieJar.toJson()['DedeUserID'], '222');
  });

  test('refresh response cannot persist unconfirmed Set-Cookie into either account', () async {
    final a = fixture(111), b = fixture(222);
    Accounts.accountMode[AccountType.main.index] = a;
    Request.dio.httpClientAdapter = CookieResponseAdapter();
    await RefreshHttp.confirmRefresh(b, session: 'fixture-new-session');
    expect(a.cookieJar.toJson()['SESSDATA'], 'old-session-111');
    expect(b.cookieJar.toJson()['SESSDATA'], 'old-session-222');
  });

  test('same-UID replacement during refresh cannot be overwritten', () async {
    final b = fixture(222), replacement = fixture(222);
    await Accounts.account.put('222', b);
    final started = Completer<void>(), hold = Completer<void>();
    var confirmations = 0;
    http.respond = (options) async {
      if (options.path == Api.refreshToken) {
        started.complete();
        await hold.future;
        return Response(requestOptions: options, data: rotated(222));
      }
      confirmations++;
      return Response(requestOptions: options, data: {'code': 0});
    };
    final pending = b.refreshTokenIfNeeded();
    await started.future.timeout(const Duration(seconds: 5));
    await Accounts.account.put('222', replacement);
    hold.complete();
    await pending;
    expect(confirmations, 0);
    expect(identical(Accounts.account.get('222'), replacement), isTrue);
  });
}
