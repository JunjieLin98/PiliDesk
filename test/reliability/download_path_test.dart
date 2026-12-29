import 'dart:io';

import 'package:PiliPlus/common/widgets/dialog/simple_dialog_option.dart';
import 'package:PiliPlus/pages/setting/models/extra_settings.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import 'offline_http.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  OfflineHttp(anonymous: true);
  late Directory workspace;
  late Directory current;
  late DownloadService service;
  setUpAll(() async {
    workspace = await Directory.systemTemp.createTemp('pilidesk-path-');
    appSupportDirPath = workspace.path;
  });
  tearDownAll(() async {
    await workspace.delete(recursive: true);
  });
  setUp(() async {
    current = await workspace.createTemp('current-');
    downloadPath = current.path;
    await GStorage.setting.put(SettingBoxKey.downloadPath, current.path);
    service = Get.put(DownloadService());
    await service.waitForInitialization;
  });
  tearDown(Get.reset);

  testWidgets('reset keeps the previous path when the destination is a file', (
    tester,
  ) async {
    final target = File(defDownloadPath);
    await tester.runAsync(() => target.writeAsString('unrelated'));
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: extraSettings.firstWhere((m) => m.title == '缓存路径').widget,
        ),
      ),
    );
    await tester.tap(find.text('缓存路径'));
    await tester.pumpAndSettle();
    Future<void> reset() async {
      final action = tester.widget<DialogOption>(
        find.widgetWithText(DialogOption, '重置'),
      );
      await tester.runAsync(() async {
        // Run actual Windows file and Hive operations outside fake time.
        action.onPressed!();
        await service.waitForInitialization.timeout(const Duration(seconds: 4));
        await GStorage.setting.flush();
      });
      await tester.pumpAndSettle();
    }

    await reset();
    expect(downloadPath, current.path);
    expect(GStorage.setting.get(SettingBoxKey.downloadPath), current.path);
    expect(find.text(current.path), findsOneWidget);
    expect(find.textContaining('原路径已保留'), findsOneWidget);
    expect(await tester.runAsync(target.readAsString), 'unrelated');
    await tester.runAsync(target.delete);
    await reset();
    expect(downloadPath, defDownloadPath);
    expect(GStorage.setting.containsKey(SettingBoxKey.downloadPath), isFalse);
    expect(find.text(defDownloadPath), findsOneWidget);
    expect(find.text('重置'), findsNothing);
  }, skip: !Platform.isWindows);
}
