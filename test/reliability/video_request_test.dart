import 'dart:async';

import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import 'offline_http.dart';
import 'controlled_player.dart';
import 'power_isolation.dart';

Response<dynamic> source(RequestOptions request, String id, int start) =>
    Response(
      requestOptions: request,
      data: {
        'code': 0,
        'data': {
          'quality': 80,
          'timelength': 300000,
          'last_play_time': start,
          'durl': [
            {'url': 'https://fixture.invalid/$id.mp4', 'length': 300000},
          ],
        },
      },
    );

Future<VideoDetailController> mount(WidgetTester t) async {
  late VideoDetailController detail;
  await t.pumpWidget(
    GetMaterialApp(
      home: const Scaffold(body: Text('历史')),
      getPages: [
        GetPage(
          name: '/videoV',
          page: () {
            detail = Get.put(VideoDetailController(), tag: 'fixture');
            return const Scaffold(body: Text('播放器'));
          },
        ),
      ],
    ),
  );
  Get.toNamed(
    '/videoV',
    arguments: {
      'aid': 12,
      'cid': 34,
      'bvid': 'fixture',
      'heroTag': 'fixture',
      'progress': 90000,
      'videoType': VideoType.ugc,
    },
  );
  await t.pumpAndSettle();
  return detail;
}

Future<void> unmount(WidgetTester t, VideoDetailController controller) async {
  Get.back();
  await t.pumpAndSettle();
  controller.plPlayerController.dispose();
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(milliseconds: 30));
}

void main() {
  final http = OfflineHttp(anonymous: true);
  tearDown(Get.reset);
  setUp(() async {
    await GStorage.setting.putAll({
      SettingBoxKey.autoPlayEnable: false,
      SettingBoxKey.preInitPlayer: false,
    });
    await GStorage.localCache.putAll({
      LocalCacheKey.timeStamp: DateTime.now().millisecondsSinceEpoch,
      LocalCacheKey.mixinKey: 'a' * 32,
    });
  });
  for (final nextCid in [35, 34]) {
    testWidgets(
      'delayed A cannot block or overwrite selection $nextCid, including same CID',
      (t) async {
        final detail = await mount(t);
        final first = Completer<Response<dynamic>>();
        final requests = <RequestOptions>[];
        http.respond = (options) {
          requests.add(options);
          return requests.length == 1
              ? first.future
              : source(options, 'current', 7000);
        };
        final old = detail.queryVideoUrl();
        await t.pump(const Duration(milliseconds: 30));
        expect(requests, hasLength(1));
        detail
          ..onReset()
          ..cid.value = nextCid;
        final current = detail.queryVideoUrl();
        await t.pump(const Duration(milliseconds: 30));
        first.complete(source(requests.first, 'stale', 40000));
        await t.pump(const Duration(milliseconds: 30));
        await Future.wait([old, current]);
        final url = detail.videoUrl,
            start = detail.defaultST,
            querying = detail.isQuerying;
        await unmount(t, detail);
        expect(requests, hasLength(2));
        expect(url, endsWith('/current.mp4'));
        expect(start, const Duration(seconds: 7));
        expect(querying, isFalse);
      },
    );
  }
  testWidgets(
    'popping a route before the URL returns leaves its source unset',
    (t) async {
      final detail = await mount(t);
      final pending = Completer<Response<dynamic>>();
      late RequestOptions request;
      http.respond = (options) {
        request = options;
        return pending.future;
      };
      final load = detail.queryVideoUrl();
      await t.pump(const Duration(milliseconds: 30));
      await unmount(t, detail);
      pending.complete(source(request, 'closed', 8000));
      await t.pump(const Duration(milliseconds: 30));
      await load;
      expect(detail.videoUrl, isNull);
    },
  );

  testWidgets(
    'obscured manual play pauses the actual source before ownership release',
    (t) async {
      isolatePowerControls();
      final detail = await mount(t);
      final player = detail.plPlayerController;
      final native = ControlledPlayer();
      player
        ..attachHeadlessPlayer(native)
        ..enableHeart = false;
      detail.vttSubtitlesIndex.value = -2;
      http.respond = (options) => source(options, 'manual', 7000);
      final prepare = detail.queryVideoUrl();
      await t.pump(const Duration(milliseconds: 30));
      await prepare;
      await detail.playerInit(autoplay: false);
      expect(detail.ownsPlayback, isTrue);
      await player.play(hideControls: false);
      expect(native.state.playing, isTrue);
      final pause = detail.suspendPlayback();
      expect(detail.ownsPlayback, isFalse);
      await pause;
      expect(native.state.playing, isFalse);
      expect(native.calls.last, 'pause');
      await unmount(t, detail);
    },
  );
}
