import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/models_new/video/video_detail/episode.dart' as ugc;
import 'package:PiliPlus/models_new/video/video_detail/page.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/pages/video/download_panel/view.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import 'offline_http.dart';

class _Video extends Fake implements VideoDetailController {}

class _Delayed extends DownloadService {
  final requests = <Completer<bool>>[];
  @override
  Future<bool> downloadVideo({
    required Part page,
    VideoDetailData? videoDetail,
    ugc.EpisodeItem? videoArc,
    required VideoQuality videoQuality,
    required AudioQuality audioQuality,
    SeasonInfo? seasonInfo,
    required bool audioOnly,
  }) {
    final result = Completer<bool>();
    requests.add(result);
    return result.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  OfflineHttp(anonymous: true);
  late Directory folder;
  late _Delayed service;
  setUp(() async {
    folder = await Directory.systemTemp.createTemp('pilidesk-panel-');
    downloadPath = folder.path;
    service = _Delayed();
    Get.put<DownloadService>(service);
    await service.waitForInitialization;
  });
  tearDown(() async {
    await service.shutdown();
    Get.reset();
    await folder.delete(recursive: true);
  });

  Future<Set<int>> showPanel(WidgetTester tester) async {
    final selected = <int>{};
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      GetMaterialApp(
        builder: FlutterSmartDialog.init(),
        home: Scaffold(
          body: DownloadPanel(
            index: -1,
            videoDetail: VideoDetailData(
              aid: 42,
              bvid: 'fixture',
              pic: '',
              title: 'fixture',
            ),
            episodes: [Part(cid: 77, page: 1, part: '离线片段', duration: 12)],
            scrollController: scroll,
            videoDetailController: _Video(),
            heroTag: 'fixture',
            cidSet: selected,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return selected;
  }

  testWidgets(
    'cache badge waits for durable creation, accepts a retry, and coalesces double taps',
    (tester) async {
      final selected = await showPanel(tester);
      final row = find.text('离线片段');
      expect(row, findsOneWidget);
      await tester.tap(row);
      await tester.pump();
      expect(service.requests, hasLength(1));
      expect(selected, isEmpty);
      await tester.tap(row);
      await tester.pump();
      expect(service.requests, hasLength(1));
      service.requests.first.complete(false);
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(selected, isEmpty);
      await tester.tap(row);
      await tester.pump();
      expect(service.requests, hasLength(2));
      service.requests.last.complete(true);
      await tester.pumpAndSettle();
      expect(selected, {77});
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('late panel completion cannot refresh a disposed widget', (
    tester,
  ) async {
    final selected = await showPanel(tester);
    await tester.tap(find.text('离线片段'));
    await tester.pumpWidget(const SizedBox.shrink());
    service.requests.single.complete(true);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(selected, isEmpty);
  });
}
