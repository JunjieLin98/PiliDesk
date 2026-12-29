import 'package:PiliPlus/models/common/home_tab_type.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:hive_ce/hive.dart';
import 'package:PiliPlus/models/common/theme/theme_color_type.dart';
import 'package:PiliPlus/pages/home/controller.dart';
import 'package:PiliPlus/pages/setting/pages/bar_set.dart';
import 'package:PiliPlus/pages/setting/pages/color_select.dart';
import 'package:PiliPlus/pages/setting/pages/play_speed_set.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import 'offline_http.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  OfflineHttp(anonymous: true);
  setUpAll(() async {
    // The real account service is fed an empty, isolated, temporary Hive box.
    GStorage.userInfo = await Hive.openBox<UserInfoData>('fixture-user-info');
  });
  setUp(() async {
    await GStorage.setting.deleteAll([
      SettingBoxKey.tabBarSort,
      SettingBoxKey.springDescription,
      SettingBoxKey.banWordForReply,
      SettingBoxKey.blockSettings,
      SettingBoxKey.blockColor,
      SettingBoxKey.customColor,
    ]);
    await GStorage.video.deleteAll([
      VideoBoxKey.speedsList,
      VideoBoxKey.playSpeedDefault,
      VideoBoxKey.longPressSpeedDefault,
    ]);
  });
  tearDown(Get.reset);

  testWidgets(
    'empty persisted home tabs still allow a real TabController with tabs',
    (tester) async {
      await tester.runAsync(
        () => GStorage.setting.put(SettingBoxKey.tabBarSort, []),
      );
      Get.put<AccountService>(AccountService());
      final c = HomeController()..setTabConfig();
      final tabs = c.tabs;
      c.dispose();
      expect(tabs, isNotEmpty);
    },
  );

  testWidgets(
    'out of range, wrong type and duplicates cannot crash or duplicate home tabs',
    (tester) async {
      await tester.runAsync(
        () => GStorage.setting.put(SettingBoxKey.tabBarSort, [
          999,
          'bad',
          HomeTabType.rcmd.index,
          HomeTabType.rcmd.index,
        ]),
      );
      Get.put<AccountService>(AccountService());
      final c = HomeController()..setTabConfig();
      final tabs = c.tabs;
      c.dispose();
      expect(tabs, [HomeTabType.rcmd]);
    },
  );

  testWidgets('home tab editor cannot save an empty selection', (tester) async {
    await tester.runAsync(
      () => GStorage.setting.put(SettingBoxKey.tabBarSort, [
        HomeTabType.rcmd.index,
      ]),
    );
    await tester.pumpWidget(
      GetMaterialApp(
        builder: FlutterSmartDialog.init(),
        home: const Scaffold(body: Text('home')),
        getPages: [GetPage(name: '/fixture', page: () => const BarSetPage())],
      ),
    );
    Get.toNamed(
      '/fixture',
      arguments: {
        'key': SettingBoxKey.tabBarSort,
        'defaultBars': HomeTabType.values,
        'title': 'fixture',
      },
    );
    await tester.pumpAndSettle();
    // Toggle any other selected row; use actual checkbox state after first tap.
    for (final tile in find.byType(CheckboxListTile).evaluate().toList()) {
      if ((tile.widget as CheckboxListTile).value == true) {
        await tester.tap(find.byWidget(tile.widget));
        await tester.pump();
      }
    }
    await tester.tap(find.text('保存'));
    await tester.pump(const Duration(milliseconds: 100));
    final saved = GStorage.setting.get(SettingBoxKey.tabBarSort);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(saved, isNotEmpty);
  });

  testWidgets('custom speed editor rejects zero before persistence', (
    tester,
  ) async {
    await tester.pumpWidget(
      GetMaterialApp(
        builder: FlutterSmartDialog.init(),
        home: const PlaySpeedPage(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '0');
    await tester.tap(find.text('确认'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(
      (GStorage.video.get(VideoBoxKey.speedsList) as List?)?.contains(0.0) ??
          false,
      isFalse,
    );
  });

  testWidgets('theme color at preset count cannot index outside list', (
    tester,
  ) async {
    await tester.runAsync(
      () => GStorage.setting.put(
        SettingBoxKey.customColor,
        colorThemeTypes.length,
      ),
    );
    await tester.pumpWidget(
      GetMaterialApp(
        builder: FlutterSmartDialog.init(),
        home: const ColorSelectPage(),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('invalid regex editor does not close or apply rule', (
    tester,
  ) async {
    var changed = 0;
    final model = getBanWordModel(
      title: 'fixture regex',
      key: SettingBoxKey.banWordForReply,
      onChanged: (_) => changed++,
    );
    await tester.pumpWidget(
      GetMaterialApp(
        builder: FlutterSmartDialog.init(),
        home: Scaffold(body: model.widget),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('fixture regex'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '[');
    await tester.tap(find.text('保存'));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(changed, 0);
    expect(find.byType(TextFormField), findsOneWidget);
  });
}
