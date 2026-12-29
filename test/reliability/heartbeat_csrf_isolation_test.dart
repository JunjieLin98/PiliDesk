import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/dynamics.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/reply.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/accounts/account_manager/account_mgr.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'offline_http.dart';

LoginAccount fixture(String uid, String label) => LoginAccount(
  cookieJar: BiliCookieJar.fromJson({
    'DedeUserID': uid,
    'SESSDATA': '$label-session',
    'bili_jct': '$label-csrf',
  }),
  buvid: 'synthetic-device-$label',
);

void main() {
  final offline = OfflineHttp(anonymous: true);
  late Account originalMain;
  late Account originalHeartbeat;
  late LoginAccount mainOwner;
  late LoginAccount heartbeatOwner;
  late RequestOptions seen;
  setUpAll(() async {
    GStorage.regAdapter();
    Accounts.account = await Hive.openBox<LoginAccount>('account');
    originalMain = Accounts.main;
    originalHeartbeat = Accounts.heartbeat;
  });
  setUp(() {
    mainOwner = fixture('111', 'fixture-main');
    heartbeatOwner = fixture('222', 'fixture-heartbeat');
    Accounts.accountMode[AccountType.main.index] = mainOwner;
    Accounts.accountMode[AccountType.heartbeat.index] = heartbeatOwner;
    Request.dio.interceptors
      ..clear()
      ..add(AccountManager());
    offline.respond = (request) {
      seen = request;
      return Response(
        requestOptions: request,
        data: {'code': -1, 'message': 'synthetic'},
      );
    };
  });
  tearDown(() {
    Accounts.accountMode[AccountType.main.index] = originalMain;
    Accounts.accountMode[AccountType.heartbeat.index] = originalHeartbeat;
  });

  for (final endpoint in [Api.dynamicDetail, Api.replyReplyList]) {
    Future<void> fetch({bool clear = false}) async {
      if (endpoint == Api.dynamicDetail) {
        await DynamicsHttp.dynamicDetail(id: '1', clearCookie: clear);
      } else {
        await ReplyHttp.replyReplyList(
          isLogin: !clear,
          oid: 1,
          root: 2,
          pageNum: 1,
          type: 1,
        );
      }
      expect(seen.path, endpoint);
    }

    test('$endpoint csrf matches heartbeat account, not main', () async {
      await fetch();
      expect(seen.extra['account'], same(heartbeatOwner));
      expect(seen.uri.queryParameters['csrf'], 'fixture-heartbeat-csrf');
      expect(seen.headers['cookie'], contains('fixture-heartbeat-session'));
      expect(seen.headers['cookie'], isNot(contains('fixture-main')));
    });

    test('$endpoint guest heartbeat does not expose main csrf', () async {
      Accounts.accountMode[AccountType.heartbeat.index] = AnonymousAccount();
      await fetch();
      expect(seen.extra['account'], same(AnonymousAccount()));
      expect(seen.uri.queryParameters.containsKey('csrf'), isFalse);
      expect(seen.headers['cookie'], isNot(contains('fixture-main')));
    });

    test('$endpoint explicit guest mode has no csrf or credential', () async {
      await fetch(clear: true);
      expect(seen.extra['account'], isA<NoAccount>());
      expect(seen.uri.queryParameters.containsKey('csrf'), isFalse);
      expect(seen.headers['cookie'], isEmpty);
    });

    test(
      '$endpoint account and csrf stay aligned during role switch',
      () async {
        Request.dio.interceptors.insert(
          0,
          InterceptorsWrapper(
            onRequest: (request, handler) {
              Accounts.accountMode[AccountType.heartbeat.index] = mainOwner;
              handler.next(request);
            },
          ),
        );
        await fetch();
        expect(seen.extra['account'], same(heartbeatOwner));
        expect(seen.uri.queryParameters['csrf'], 'fixture-heartbeat-csrf');
        expect(seen.headers['cookie'], contains('fixture-heartbeat-session'));
      },
    );
  }
}
