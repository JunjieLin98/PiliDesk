import 'package:PiliPlus/common/widgets/appbar/appbar.dart';
import 'package:PiliPlus/desktop/windows/refresh.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/models_new/download/download_info.dart';
import 'package:PiliPlus/pages/common/desktop_refresh.dart';
import 'package:PiliPlus/pages/common/multi_select/base.dart';
import 'package:PiliPlus/pages/common/multi_select/multi_select_controller.dart';
import 'package:PiliPlus/pages/download/download/controller.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class _Item with MultiSelectData {}

class _Rows extends MultiSelectController<List<_Item>, _Item> {
  int requests = 0;

  @override
  Future<LoadingState<List<_Item>>> customGetData() async {
    requests++;
    return Success([_Item()]);
  }

  @override
  void onRemove() => fail('refresh should never remove an item');
}

// Use only the in-memory snapshot. Any queue, file or network call fails.
class _LocalDownloads extends GetxService implements DownloadService {
  @override
  final flagNotifier = SetNotifier();
  @override
  final downloadList = <BiliDownloadEntryInfo>[];
  @override
  Future<void> waitForInitialization = Future<void>.value();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      fail('Unexpected service call: $invocation');
}

void main() {
  testWidgets(
    'offline refresh reads the initialized local snapshot and preserves selection',
    (tester) async {
      final local = _LocalDownloads();
      Get.put<DownloadService>(local);
      addTearDown(Get.reset);
      final page = DownloadController()..onInit();
      await tester.pump();
      expect(page.flag.value, 1);
      final stale = DownloadSeasonInfo(
        seasonInfo: null,
        pageId: 'local',
        pages: [],
      );
      page.seasons.add(stale);
      page.enableMultiSelect.value = true;
      await page.refreshLocalList();
      expect(page.seasons.single, same(stale));
      page.enableMultiSelect.value = false;
      await page.refreshLocalList();
      expect(page.seasons, isEmpty);
      expect(page.flag.value, 2);
      page.onDelete();
      expect(local.flagNotifier, isEmpty);
      await page.refreshLocalList();
      expect(page.flag.value, 2);
    },
  );

  testWidgets(
    'busy, selecting or closed lists keep their cursors and do not fetch',
    (tester) async {
      final rows = _Rows()
        ..page = 6
        ..isLoading = true;
      await refreshDesktopController(rows);
      expect(rows.page, 6);
      rows.isLoading = false;
      rows.enableMultiSelect.value = true;
      await refreshDesktopController(rows);
      expect(rows.page, 6);
      expect(rows.requests, 0);
      rows.handleSelect();
      await refreshDesktopController(rows);
      expect(rows.requests, 1);
      expect(rows.page, 2);
      rows.onDelete();
      await refreshDesktopController(rows);
      expect(rows.requests, 1);
    },
  );

  testWidgets(
    'multi-select swaps the sole back action for cancel, then restores it',
    (tester) async {
      final rows = _Rows();
      addTearDown(rows.onDelete.call);
      final command = WindowsRefreshCommand();
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: nav, home: const SizedBox()),
      );
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => WindowsRefreshScope(
            command: command,
            child: Obx(
              () => PopScope(
                canPop: !rows.enableMultiSelect.value,
                onPopInvokedWithResult: (didPop, _) {
                  if (!didPop) rows.handleSelect();
                },
                child: Scaffold(
                  appBar: MultiSelectAppBarWidget(
                    ctr: rows,
                    visible: rows.enableMultiSelect.value,
                    child: AppBar(title: const Text('观看记录')),
                  ),
                  body: WindowsRefreshTarget(
                    onRefresh: () => refreshDesktopController(rows),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final width in [640.0, 1280.0]) {
        await tester.binding.setSurfaceSize(Size(width, 540));
        await tester.pumpAndSettle();
        expect(find.byType(BackButton), findsOneWidget);
        expect(find.byTooltip('取消'), findsNothing);
        rows.enableMultiSelect.value = true;
        await tester.pumpAndSettle();
        expect(find.byType(BackButton), findsNothing);
        expect(find.byTooltip('取消'), findsOneWidget);
        await command.run();
        expect(rows.requests, 0);
        if (width == 640) {
          await tester.tap(find.byTooltip('取消'));
        } else {
          await nav.currentState!.maybePop();
        }
        await tester.pumpAndSettle();
        expect(nav.currentState!.canPop(), isTrue);
        expect(find.byType(BackButton), findsOneWidget);
      }
      await tester.binding.setSurfaceSize(null);
      await command.run();
      expect(rows.requests, 1);
    },
  );
}
