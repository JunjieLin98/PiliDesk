import 'dart:io';

import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'proxy_tls_config_test.dart' show probeRequestClient;

void main() {
  late Directory dir;
  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('pili-invalid-proxy-');
    Hive.init(dir.path);
    GStorage.setting = await Hive.openBox('settings');
    await GStorage.setting.putAll({
      SettingBoxKey.enableSystemProxy: true,
      SettingBoxKey.enableHttp2: true,
      SettingBoxKey.systemProxyHost: 'proxy.invalid; DIRECT',
      SettingBoxKey.systemProxyPort: '70000',
      SettingBoxKey.badCertificateCallback: false,
    });
    Request();
  });
  tearDownAll(() async {
    Request.dio.close(force: true);
    await Hive.close();
    await dir.delete(recursive: true);
  });
  test(
    'invalid persisted proxy does not inject PAC or silently bypass the proxy',
    () {
      final probe = probeRequestClient();
      expect(
        () => probe.proxyHandler!(Uri.parse('https://example.invalid/')),
        throwsFormatException,
      );
      if (Platform.isWindows) expect(probe.certificateHandler, isNull);
    },
  );

  test('invalid imported proxy field types do not throw before network policy can reject them', () async {
    await GStorage.setting.putAll({
      SettingBoxKey.systemProxyHost: 42,
      SettingBoxKey.systemProxyPort: false,
    });
    expect(Pref.systemProxyHost, isEmpty);
    expect(Pref.systemProxyPort, isEmpty);
  });
}
