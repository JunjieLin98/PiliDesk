import 'dart:convert';

import 'package:PiliPlus/grpc/bilibili/metadata.pb.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/accounts/account_manager/account_mgr.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class CapturingHandler extends RequestInterceptorHandler {
  @override
  void next(RequestOptions options) {}
}

void main() {
  final manager = AccountManager();
  final login = LoginAccount(
    cookieJar: BiliCookieJar.fromJson({
      'DedeUserID': '123',
      'SESSDATA': 'fixture-session',
      'bili_jct': 'fixture-csrf',
    }),
    accessKey: 'fixture-key',
    buvid: 'fixture-login',
  );
  final guest = LoginAccount(
    cookieJar: BiliCookieJar.fromJson({
      'DedeUserID': '124',
      'SESSDATA': 'fixture-session',
      'bili_jct': 'fixture-csrf',
    }),
    buvid: 'fixture-guest',
  );
  RequestOptions make() => RequestOptions(
    path: 'https://app.bilibili.com/bilibili.app.view.v1.View/View',
    responseType: ResponseType.bytes,
    extra: {'account': login},
  );
  void run(RequestOptions options) =>
      manager.onRequest(options, CapturingHandler());
  test('reused gRPC request does not retain prior authorization', () {
    final options = make();
    run(options);
    expect(options.headers['authorization'], 'identify_v1 fixture-key');
    options.extra['account'] = guest;
    run(options);
    expect(options.headers['authorization'], isNull);
    final meta = Metadata.fromBuffer(
      base64Decode(options.headers['x-bili-metadata-bin'] as String),
    );
    expect(meta.accessKey, isEmpty);
    expect(meta.buvid, 'fixture-guest');
  });
  test('reused gRPC request loses applied identity on explicit NoAccount/external host', () {
    final options = make();
    run(options);
    options.extra['account'] = const NoAccount();
    run(options);
    expect(options.headers['authorization'], isNull);
    expect(options.headers['x-bili-metadata-bin'], isNull);
    options.extra['account'] = login;
    run(options);
    options.path = 'https://example.com/fixture';
    run(options);
    expect(options.headers['authorization'], isNull);
    expect(options.headers['x-bili-device-bin'], isNull);
  });
  test('caller-owned authorization on external request remains intact', () {
    final options = RequestOptions(
      path: 'https://example.com/fixture',
      headers: {'authorization': 'fixture-caller'},
    );
    run(options);
    expect(options.headers['authorization'], 'fixture-caller');
  });
}
