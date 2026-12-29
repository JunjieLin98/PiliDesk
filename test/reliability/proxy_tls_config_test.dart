import 'dart:io';

import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/network_security.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:dio/io.dart';
import 'package:dio_http2_adapter/dio_http2_adapter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class ProbeHttpClient implements HttpClient {
  bool Function(X509Certificate, String, int)? certificateHandler;
  String Function(Uri)? proxyHandler;

  @override
  set badCertificateCallback(
    bool Function(X509Certificate, String, int)? value,
  ) {
    certificateHandler = value;
  }

  @override
  set findProxy(String Function(Uri)? value) {
    proxyHandler = value;
  }

  @override
  set idleTimeout(Duration value) {}

  @override
  set autoUncompress(bool value) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ProbeHttpClient probeRequestClient() {
  final probe = ProbeHttpClient();
  final adapter = Request.http11Dio.httpClientAdapter as IOHttpClientAdapter;
  HttpOverrides.runZoned(() {
    adapter.createHttpClient!();
  }, createHttpClient: (_) => probe);
  return probe;
}

void main() {
  late Directory dir;
  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('pili-proxy-');
    Hive.init(dir.path);
    GStorage.setting = await Hive.openBox('settings');
    await GStorage.setting.putAll({
      SettingBoxKey.enableSystemProxy: true,
      SettingBoxKey.systemProxyHost: '127.0.0.1',
      SettingBoxKey.systemProxyPort: '8888',
      SettingBoxKey.badCertificateCallback: true,
    });
    Request();
  });
  tearDownAll(() async {
    Request.dio.close(force: true);
    await Hive.close();
    await dir.delete(recursive: true);
  });
  test(
    'Windows uses the configured proxy without accepting invalid certificates',
    () {
      final probe = probeRequestClient();
      expect(
        probe.proxyHandler!(Uri.parse('https://example.invalid/')),
        'PROXY 127.0.0.1:8888',
      );
      expect(probe.certificateHandler, isNull);
    },
    skip: !Platform.isWindows,
  );

  test(
    'proxy endpoint accepts DNS, IPv4 and IPv6 without accepting a PAC program',
    () {
      expect(
        ProxyEndpoint.tryParse('proxy.example', '80')?.directive,
        'PROXY proxy.example:80',
      );
      expect(
        ProxyEndpoint.tryParse('proxy.example', '8080')?.directive,
        'PROXY proxy.example:8080',
      );
      expect(
        ProxyEndpoint.tryParse('127.0.0.1', '65535')?.directive,
        'PROXY 127.0.0.1:65535',
      );
      final ipv6 = ProxyEndpoint.tryParse('[::1]', '8888');
      expect(ipv6, isNotNull);
      expect(ipv6!.uri.port, 8888);
      expect(ipv6.directive, 'PROXY [::1]:8888');
      for (final host in [
        '',
        'http://proxy.example',
        'proxy;DIRECT',
        'proxy bad',
        '999.1.1.1',
        '-bad.example',
        'a..b',
        '[bad]',
        '::1%eth0',
      ]) {
        expect(ProxyEndpoint.tryParse(host, '8080'), isNull, reason: host);
      }
      for (final port in ['', '0', '-1', '65536', '70000', '80;DIRECT', '8x']) {
        expect(
          ProxyEndpoint.tryParse('proxy.example', port),
          isNull,
          reason: port,
        );
      }
    },
  );

  test(
    'HTTP2 uses exact validated proxy and never accepts untrusted Windows TLS',
    () {
      final policy = ClientNetworkPolicy(
        proxyEnabled: true,
        host: '127.0.0.1',
        port: '8888',
        windows: true,
        debugMode: true,
        userOptOut: true,
      );
      final settings = ClientSetting()..onBadCertificate = (_) => true;
      policy.configureHttp2(settings);
      expect(settings.proxy, Uri.parse('http://127.0.0.1:8888'));
      expect(settings.onBadCertificate, isNull);
      final invalid = ClientNetworkPolicy(
        proxyEnabled: true,
        host: 'http://invalid',
        port: '70000',
        windows: true,
        debugMode: true,
        userOptOut: true,
      );
      expect(
        () => invalid.configureHttp2(ClientSetting()),
        throwsFormatException,
      );
    },
  );

  test('global and per-client TLS policy fails closed on Windows', () {
    for (final debug in [false, true]) {
      for (final preference in [false, true]) {
        expect(
          ClientNetworkPolicy.permitsUntrustedCertificates(
            windows: true,
            debugMode: debug,
            userOptOut: preference,
          ),
          isFalse,
        );
      }
    }
    expect(
      ClientNetworkPolicy.permitsUntrustedCertificates(
        windows: false,
        debugMode: false,
        userOptOut: false,
      ),
      isFalse,
    );
    expect(
      ClientNetworkPolicy.permitsUntrustedCertificates(
        windows: false,
        debugMode: false,
        userOptOut: true,
      ),
      isTrue,
    );
  });
}
