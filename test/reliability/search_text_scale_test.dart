import 'package:PiliPlus/common/widgets/sliver_wrap.dart';
import 'package:PiliPlus/pages/search/view.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

import 'offline_http.dart';

void main() {
  OfflineHttp();
  setUpAll(() async {
    GStorage.historyWord = await Hive.openBox('historyWord');
    await GStorage.historyWord.put('cacheList', ['fixture history']);
    await GStorage.setting.putAll({
      SettingBoxKey.enableHotKey: false,
      SettingBoxKey.enableSearchRcmd: false,
      SettingBoxKey.searchSuggestion: false,
    });
  });
  tearDown(Get.reset);

  testWidgets(
    'search history chip height follows changed accessibility text size',
    (tester) async {
      final scale = ValueNotifier<double>(1);
      addTearDown(scale.dispose);
      await tester.pumpWidget(
        GetMaterialApp(
          home: ValueListenableBuilder<double>(
            valueListenable: scale,
            builder: (context, value, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(value)),
              child: child!,
            ),
            child: const SearchPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final state = tester.state(find.byType(SearchPage));
      final sliver = find.byType(SliverFixedWrap);
      expect(sliver, findsOneWidget);
      expect(tester.widget<SliverFixedWrap>(sliver).mainAxisExtent, 30);
      scale.value = 2;
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(SearchPage)), same(state));
      expect(tester.widget<SliverFixedWrap>(sliver).mainAxisExtent, 44);
      scale.value = 1;
      await tester.pumpAndSettle();
      expect(tester.widget<SliverFixedWrap>(sliver).mainAxisExtent, 30);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
