import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/models_new/download/download_info.dart';
import 'package:PiliPlus/pages/download/download/controller.dart';
import 'package:PiliPlus/pages/download/download/view.dart';
import 'package:PiliPlus/pages/download/download_action_mixin.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import 'offline_http.dart';

BiliDownloadEntryInfo _entry(int id) =>
    BiliDownloadEntryInfo(
        isCompleted: true,
        totalBytes: 4,
        downloadedBytes: 4,
        title: 'fixture',
        cover: '',
        typeTag: '80',
        preferedVideoQuality: 80,
        guessedTotalBytes: 4,
        totalTimeMilli: 60000,
        danmakuCount: 0,
        avid: id,
        bvid: 'fixture',
        pageData: PageInfo(cid: id, page: 1, hasAlias: false, tid: 0),
      )
      ..entryDirPath = 'fixture/$id'
      ..pageDirPath = 'fixture'
      ..status = .completed;

List<DownloadSeasonInfo> _selection(int seasons, int pages, int entries) {
  int id = 1;
  return [
    for (var s = 0; s < seasons; s++)
      DownloadSeasonInfo(
        seasonInfo: null,
        pageId: 's$s',
        pages: [
          for (var p = 0; p < pages; p++)
            DownloadPageInfo(
              pageId: 's$s-p$p',
              dirPath: 'fixture',
              title: 'fixture',
              cover: '',
              sortKey: p,
              entries: [for (var e = 0; e < entries; e++) _entry(id++)],
            ),
        ],
      ),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  OfflineHttp(anonymous: true);
  late Directory folder;
  late DownloadService service;
  setUp(() async {
    folder = await Directory.systemTemp.createTemp('pilidesk-batch-');
    downloadPath = folder.path;
    service = Get.put(DownloadService());
    await service.waitForInitialization;
  });
  tearDown(() async {
    await service.shutdown();
    Get.reset();
    await folder.delete(recursive: true);
  });

  Future<BaseDownloadActionMixin<DownloadPage, DownloadSeasonInfo>> open(
    WidgetTester tester,
    List<DownloadSeasonInfo> selected,
  ) async {
    await tester.pumpWidget(
      GetMaterialApp(
        builder: FlutterSmartDialog.init(),
        home: const DownloadPage(),
      ),
    );
    await tester.pumpAndSettle();
    // The fixture operates on already-selected local records in memory.
    // No video, account or remote request is used.
    final controller = Get.find<DownloadController>();
    controller.seasons.value = selected;
    controller.handleSelect(checked: true, disableSelect: false);
    return tester.state(find.byType(DownloadPage))
        as BaseDownloadActionMixin<DownloadPage, DownloadSeasonInfo>;
  }

  testWidgets(
    'bulk download refresh caps total in-flight entry updates at ten',
    (tester) async {
      final page = await open(tester, _selection(3, 4, 5));
      final gate = Completer<void>();
      var active = 0, peak = 0, calls = 0;
      final run = page.onUpdate((entry) async {
        calls++;
        active++;
        if (active > peak) peak = active;
        await gate.future;
        active--;
        return true;
      });
      final first = calls;
      gate.complete();
      expect(await run, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));
      expect(first, 10);
      expect(peak, lessThanOrEqualTo(10));
      expect(calls, 60);
    },
  );

  testWidgets('bulk limit counts entries rather than selected seasons', (
    tester,
  ) async {
    final page = await open(tester, _selection(2, 10, 51));
    var calls = 0;
    final result = await page.onUpdate((_) async {
      calls++;
      return true;
    });
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
    expect(result, isFalse);
    expect(calls, 0);
  });
  testWidgets(
    'updates snapshot selection and survive independent item errors',
    (tester) async {
      final page = await open(tester, _selection(1, 3, 10));
      final gate = Completer<void>();
      final calls = <int>[];
      final run = page.onUpdate((entry) async {
        calls.add(entry.cid);
        await gate.future;
        if (entry.cid == 7) throw StateError('fixture error');
        return entry.cid != 12;
      });
      Get.find<DownloadController>().seasons.clear();
      gate.complete();
      expect(await run, isFalse);
      expect(calls, List.generate(30, (i) => i + 1));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));
    },
  );

  testWidgets('disposing a page stops unstarted batches', (tester) async {
    final page = await open(tester, _selection(1, 3, 10));
    final gate = Completer<void>();
    var calls = 0;
    final run = page.onUpdate((entry) async {
      calls++;
      await gate.future;
      return true;
    });
    expect(calls, 10);
    Get.find<DownloadController>().seasons.clear();
    await tester.pumpWidget(const SizedBox.shrink());
    gate.complete();
    expect(await run, isFalse);
    await tester.pump(const Duration(seconds: 3));
    expect(calls, 10);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'user cancellation does not dismiss unrelated dialogs or start another batch',
    (tester) async {
      final page = await open(tester, _selection(1, 3, 10));
      final gate = Completer<void>();
      var calls = 0;
      final run = page.onUpdate((entry) async {
        calls++;
        await gate.future;
        return true;
      });
      Get.find<DownloadController>().seasons.clear();
      await tester.pump();
      unawaited(SmartDialog.dismiss());
      await tester.pump(const Duration(milliseconds: 500));
      unawaited(
        SmartDialog.show<void>(
          tag: 'fixture-unrelated',
          builder: (_) => const SizedBox(width: 50, height: 50),
        ),
      );
      await tester.pump();
      gate.complete();
      expect(await run, isFalse);
      expect(calls, 10);
      expect(SmartDialog.checkExist(tag: 'fixture-unrelated'), isTrue);
      unawaited(SmartDialog.dismiss(tag: 'fixture-unrelated'));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));
    },
  );
}
