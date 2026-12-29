import 'package:PiliPlus/models_new/history/history.dart';
import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/pages/mine/widgets/history_item.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/play_pause_btn.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import 'offline_http.dart';

void main() {
  OfflineHttp(anonymous:true);
  testWidgets(
    'before preload and after release, controls never dereference a missing native handle',
    (t) async {
      final player = PlPlayerController.getInstance();
      expect(player.isCompleted, isFalse);
      await player.onDoubleTapCenter();
      player.dispose();
      expect(player.isCompleted, isFalse);
      await player.onDoubleTapCenter();
    },
  );
  testWidgets('play overlay builds while the native handle is unavailable', (
    t,
  ) async {
    final player = PlPlayerController.getInstance();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PlayOrPauseButton(plPlayerController: player)),
      ),
    );
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    player.dispose();
  });
  testWidgets(
    'MineHistory waits for actual return and the displayed progress is stable',
    (t) async {
      final item = HistoryItemModel(
        title: '本地测试',
        history: History(oid: 42, cid: 84, business: 'archive'),
        duration: 300,
        progress: 90,
      );
      var pops = 0;
      final opened = <int?>[];
      await t.pumpWidget(
        GetMaterialApp(
          getPages: [
            GetPage(
              name: '/videoV',
              page: () {
                opened.add(Get.arguments['progress'] as int?);
                return const Scaffold(body: Text('播放器'));
              },
            ),
          ],
          home: Scaffold(
            body: MineHistoryItem(item: item, onPop: () => pops++),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byType(MineHistoryItem));
      await t.pumpAndSettle();
      expect(opened, [90000]);
      expect(item.progress, 90);
      expect(item.playbackProgress, 90000);
      expect(pops, 0, reason: 'onPop must not run at push');
      Get.back();
      await t.pumpAndSettle();
      expect(pops, 1);
    },
  );
}
