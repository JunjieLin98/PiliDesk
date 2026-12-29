import 'dart:async';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/login/controller.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'offline_http.dart';

Response<dynamic> reply(RequestOptions req, Map<String, dynamic> data) =>
    Response(requestOptions: req, data: data);
Map<String, dynamic> qr(String key) => {
  'code': 0,
  'data': {'auth_code': key, 'url': 'https://fixture.invalid/$key'},
};

class SyntheticLoginController extends LoginPageController {
  int installations = 0;
  @override
  Future<void> setAccount(Map tokenInfo, List cookieInfo) async {
    installations++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;
  final offline = OfflineHttp();
  late SyntheticLoginController ctr;
  void init() {
    ctr = Get.put(SyntheticLoginController());
    addTearDown(() => Get.delete<SyntheticLoginController>(force: true));
    ctr.tabController.index = 2;
  }

  test(
    'failed QR fetch is represented as error and not endless loading',
    () async {
      offline.respond = (req) =>
          reply(req, {'code': -1, 'message': 'fixture failure'});
      init();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(ctr.codeInfo.value, isA<Error>());
      expect(ctr.qrCodeTimer?.isActive ?? false, isFalse);
    },
  );

  test('older refresh response cannot replace latest QR', () async {
    final pending = <Completer<Response<dynamic>>>[];
    final requests = <RequestOptions>[];
    offline.respond = (req) {
      requests.add(req);
      final c = Completer<Response<dynamic>>();
      pending.add(c);
      return c.future;
    };
    init();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    final refresh = ctr.refreshQRCode();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    // A repeated TabController notification must not create extra auto-fetch.
    expect(pending.length, 2);
    pending[1].complete(reply(requests[1], qr('new')));
    await refresh;
    pending[0].complete(reply(requests[0], qr('old')));
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(ctr.codeInfo.value.data.authCode, 'new');
  });

  test('leaving QR tab invalidates an outstanding fetch', () async {
    final pending = Completer<Response<dynamic>>();
    late RequestOptions req;
    offline.respond = (r) {
      req = r;
      return pending.future;
    };
    init();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    ctr.tabController.index = 0;
    pending.complete(reply(req, qr('old')));
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(ctr.qrCodeTimer?.isActive ?? false, isFalse);
    expect(ctr.codeInfo.value.isSuccess, isFalse);
  });

  test('poll completed after leaving QR tab cannot install a login', () async {
    final pending = Completer<Response<dynamic>>();
    late RequestOptions pollReq;
    offline.respond = (req) {
      if (req.path == Api.getTVCode) return reply(req, qr('fixture'));
      pollReq = req;
      return pending.future;
    };
    init();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await Future<void>.delayed(const Duration(milliseconds: 1150));
    ctr.tabController.index = 0;
    pending.complete(
      reply(pollReq, {
        'code': 0,
        'data': {
          'cookie_info': {'cookies': []},
        },
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(ctr.installations, 0);
  });

  test(
    'malformed poll response releases the lock and next tick succeeds',
    () async {
      var polls = 0;
      final retried = Completer<void>();
      offline.respond = (req) {
        if (req.path == Api.getTVCode) return reply(req, qr('current'));
        polls++;
        if (polls == 1) return Response(requestOptions: req, data: 'malformed');
        if (!retried.isCompleted) retried.complete();
        return reply(req, {'code': 86039, 'message': 'waiting'});
      };
      init();
      await retried.future.timeout(const Duration(seconds: 5));
      expect(polls, 2);
      expect(ctr.installations, 0);
    },
  );

  test(
    'loading and expired QR data are not available to save or open',
    () async {
      final pending = Completer<Response<dynamic>>();
      final requested = Completer<RequestOptions>();
      offline.respond = (req) {
        requested.complete(req);
        return pending.future;
      };
      init();
      final req = await requested.future.timeout(const Duration(seconds: 3));
      expect(ctr.activeQrData, isNull);
      pending.complete(reply(req, qr('fixture')));
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(ctr.activeQrData?.authCode, 'fixture');
      ctr.qrCodeLeftTime.value = 0;
      expect(ctr.activeQrData, isNull);
    },
  );
}
