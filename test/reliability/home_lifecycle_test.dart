import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/pages/home/controller.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';

import 'offline_http.dart';

void main() {
  OfflineHttp(anonymous: true);
  setUpAll(() async {
    GStorage.userInfo = await Hive.openBox<UserInfoData>('userInfo');
  });
  setUp(
    () => GStorage.setting.putAll({
      SettingBoxKey.useSideBar: true,
      SettingBoxKey.enableSearchWord: false,
    }),
  );
  tearDown(Get.reset);

  testWidgets('Get.delete retires the home tab animation', (tester) async {
    Get.put(AccountService());
    final home = Get.put(HomeController());
    final tabs = home.tabController;
    expect(tabs.animation, isNotNull);
    expect(Get.delete<HomeController>(), isTrue);
    expect(home.isClosed, isTrue);
    expect(tabs.animation, isNull);
    final next = Get.put(HomeController());
    expect(next.tabController.animation, isNotNull);
    expect(identical(tabs, next.tabController), isFalse);
    final nextTabs = next.tabController;
    nextTabs.animateTo((nextTabs.index + 1) % nextTabs.length);
    await tester.pump(const Duration(milliseconds: 40));
    expect(nextTabs.indexIsChanging, isTrue);
    expect(Get.delete<HomeController>(), isTrue);
    expect(nextTabs.animation, isNull);
    await tester.pump(const Duration(seconds: 1));
  });
}
