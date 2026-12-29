import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

/// One temporary pair of boxes per test isolate, with real application
/// preference lookups and Dio response decoding. No network or account init.
class OfflineHttp implements HttpClientAdapter {
  late final Directory _dir;
  FutureOr<Response<dynamic>> Function(RequestOptions)? respond;

  OfflineHttp({bool anonymous = false}) {
    setUpAll(() async {
      _dir = await Directory.systemTemp.createTemp('pilidesk-http-');
      Hive.init(_dir.path);
      GStorage.setting = await Hive.openBox('settings');
      GStorage.video = await Hive.openBox('video');
      GStorage.watchProgress = await Hive.openBox<int>('watchProgress');
      GStorage.localCache = await Hive.openBox('cache');
      // Initialize lazy defaults outside WidgetTester's fake clock.
      await GStorage.setting.putAll({
        SettingBoxKey.buvid: 'offline-only',
        SettingBoxKey.horizontalScreen: true,
        SettingBoxKey.fullScreenMode: 0,
      });
      Request();
      Request.dio
        ..httpClientAdapter = this
        ..interceptors.clear();
      expect(identical(Request.http11Dio, Request.dio), isTrue);
      if (anonymous) {
        // Let the real guest constructor's asynchronous lookup settle before
        // the widget fake clock starts. It never reaches a socket.
        final attempted = Completer<void>();
        respond = (options) {
          expect(options.path, '/x/frontend/finger/spi');
          attempted.complete();
          return Response(requestOptions: options, data: {'code': -1});
        };
        expect(Accounts.main.isLogin, isFalse);
        await attempted.future.timeout(const Duration(seconds: 5));
      }
    });
    setUp(() async {
      await GStorage.localCache.clear();
      Request.dio.httpClientAdapter = this;
      respond = null;
    });
    tearDownAll(() async {
      Request.dio.close(force: true);
      await Hive.close();
      await _dir.delete(recursive: true);
    });
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final handler = respond;
    if (handler == null) throw StateError('Unexpected offline request');
    final res = await handler(options);
    return ResponseBody.fromString(
      jsonEncode(res.data),
      res.statusCode ?? 200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
