import 'dart:async';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/models/common/video/source_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/pages/video/medialist/view.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:dio/dio.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import 'offline_http.dart';

Response<dynamic> page(RequestOptions request, List<int> ids) => Response(
  requestOptions: request,
  data: {
    'code': 0,
    'data': {
      'media_list': [
        for (final id in ids)
          {
            'id': id,
            'type': 2,
            'bv_id': 'fixture-$id',
            'title': 'video-$id',
            'duration': 60,
            'upper': {'mid': 1, 'name': 'fixture uploader'},
            'cnt_info': {'play': 1, 'danmaku': 2},
            'pages': [
              {'id': 1000 + id},
            ],
          },
      ],
    },
  },
);

List<int?> ids(VideoDetailController c) =>
    c.mediaList.map((item) => item.aid).toList();

Future<VideoDetailController> mount(
  WidgetTester t, {
  int selected = 3,
  int count = 5,
  bool anchored = true,
  SourceType source = SourceType.watchLater,
}) async {
  late VideoDetailController detail;
  await t.pumpWidget(
    GetMaterialApp(
      builder: FlutterSmartDialog.init(),
      home: const Scaffold(body: Text('root')),
      getPages: [
        GetPage(
          name: '/videoV',
          page: () {
            detail = Get.put(VideoDetailController(), tag: 'fixture');
            return const Scaffold(body: Text('player'));
          },
        ),
      ],
    ),
  );
  Get.toNamed(
    '/videoV',
    arguments: {
      'aid': selected,
      'cid': 1000 + selected,
      'bvid': 'fixture-$selected',
      'heroTag': 'fixture',
      'videoType': VideoType.ugc,
      'sourceType': source,
      'mediaId': 123,
      'favTitle': 'fixture watch later',
      'count': count,
      'oid': selected,
      'desc': false,
      'isContinuePlaying': anchored,
    },
  );
  await t.pumpAndSettle();
  return detail;
}

Future<void> unmount(WidgetTester t, VideoDetailController detail) async {
  await t.pump(const Duration(seconds: 3));
  await t.pumpAndSettle();
  Get.back();
  await t.pumpAndSettle();
  detail.plPlayerController.dispose();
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
  });

  testWidgets(
    'watch later initial middle video includes preceding items once',
    (t) async {
      final requests = <RequestOptions>[];
      http.respond = (request) {
        requests.add(request);
        expect(request.path, Api.mediaList);
        final q = request.queryParameters;
        return page(request, q['direction'] == true ? [1, 2, 3] : [3, 4, 5]);
      };
      final c = await mount(t);
      expect(ids(c), [1, 2, 3, 4, 5]);
      expect(requests, hasLength(2));
      expect(requests.first.queryParameters['oid'], 3);
      expect(requests.first.queryParameters['with_current'], isTrue);
      expect(requests.last.queryParameters['direction'], isTrue);
      expect(requests.last.queryParameters['oid'], 3);
      expect((c.aid, c.cid.value, c.bvid), (3, 1003, 'fixture-3'));
      await unmount(t, c);
    },
  );

  testWidgets(
    'watch later can page earlier repeatedly without overlap or reordering',
    (t) async {
      final requests = <RequestOptions>[];
      http.respond = (request) {
        requests.add(request);
        final q = request.queryParameters;
        if (q['direction'] != true) {
          return page(request, List.generate(18, (i) => 43 + i));
        }
        return page(request, switch (q['oid']) {
          43 => List.generate(21, (i) => 23 + i),
          23 => List.generate(21, (i) => 3 + i),
          3 => [1, 2, 3],
          _ => [],
        });
      };
      final c = await mount(t, selected: 43, count: 60);
      expect(ids(c).first, 23);
      expect(ids(c).last, 60);
      await t.runAsync(
        () => c
            .getMediaList(isLoadPrevious: true)
            .timeout(const Duration(seconds: 5)),
      );
      await t.runAsync(
        () => c
            .getMediaList(isLoadPrevious: true)
            .timeout(const Duration(seconds: 5)),
      );
      expect(ids(c), List.generate(60, (i) => i + 1));
      final priorRequests = requests.length;
      await t.runAsync(
        () => c
            .getMediaList(isLoadPrevious: true)
            .timeout(const Duration(seconds: 5)),
      );
      expect(
        requests.length,
        priorRequests,
        reason: 'known total already loaded',
      );
      expect(c.aid, 43);
      await unmount(t, c);
    },
  );

  testWidgets(
    'unknown watch later count does not prevent playlist initialization',
    (t) async {
      final requests = <RequestOptions>[];
      http.respond = (request) {
        requests.add(request);
        return page(
          request,
          request.queryParameters['direction'] == true ? [1, 2] : [3, 4, 5],
        );
      };
      final c = await mount(t, count: -1);
      expect(ids(c), [1, 2, 3, 4, 5]);
      expect(requests.length, 2);
      await unmount(t, c);
    },
  );

  testWidgets(
    'favorite source retains its original forward-only first request',
    (t) async {
      final requests = <RequestOptions>[];
      http.respond = (request) {
        requests.add(request);
        return page(request, [3, 4, 5]);
      };
      final c = await mount(t, source: SourceType.fav);
      expect(ids(c), [3, 4, 5]);
      expect(requests, hasLength(1));
      expect(requests.single.queryParameters['direction'], isFalse);
      await unmount(t, c);
    },
  );

  testWidgets(
    'watch later initial duplicate calls do not duplicate page or race',
    (t) async {
      final requests = <RequestOptions>[];
      final gate = Completer<Response<dynamic>>();
      http.respond = (request) {
        requests.add(request);
        if (requests.length == 1) return gate.future;
        return page(
          request,
          request.queryParameters['direction'] == true ? [1, 2] : [3, 4, 5],
        );
      };
      final c = await mount(t);
      expect(requests, hasLength(1));
      final overlapping = c.getMediaList();
      await t.pump();
      expect(requests, hasLength(1));
      gate.complete(page(requests.first, [3, 4, 5]));
      await t.pumpAndSettle();
      await overlapping;
      expect(ids(c), [1, 2, 3, 4, 5]);
      expect(requests, hasLength(2));
      await unmount(t, c);
    },
  );

  testWidgets(
    'watch later old pending page cannot overwrite a reverse replacement',
    (t) async {
      final requests = <RequestOptions>[];
      final gate = Completer<Response<dynamic>>();
      http.respond = (request) {
        requests.add(request);
        if (requests.length == 1) return gate.future;
        return page(request, [5, 4, 3, 2, 1]);
      };
      final c = await mount(t);
      expect(requests, hasLength(1));
      final reversed = c.getMediaList(isReverse: true);
      await t.pumpAndSettle();
      await reversed;
      expect(ids(c), [5, 4, 3, 2, 1]);
      gate.complete(page(requests.first, [3, 4, 5]));
      await t.pumpAndSettle();
      expect(ids(c), [5, 4, 3, 2, 1]);
      await unmount(t, c);
    },
  );

  testWidgets('head playback does not request an unnecessary previous page', (
    t,
  ) async {
    final requests = <RequestOptions>[];
    http.respond = (request) {
      requests.add(request);
      return page(request, [1, 2, 3, 4, 5]);
    };
    final c = await mount(t, selected: 1, anchored: false);
    expect(ids(c), [1, 2, 3, 4, 5]);
    expect(requests, hasLength(1));
    expect(c.watchLaterHasPrevious.value, isFalse);
    expect(requests.single.queryParameters['oid'], isNull);
    await unmount(t, c);
  });

  testWidgets(
    'failed earlier lookup retains suffix and explicit retry can recover',
    (t) async {
      var previousRequests = 0;
      http.respond = (request) {
        if (request.queryParameters['direction'] != true) {
          return page(request, [3, 4, 5]);
        }
        previousRequests++;
        if (previousRequests == 1) {
          return Response(
            requestOptions: request,
            data: {
              'code': -1,
              'message': 'fixture temporary failure',
            },
          );
        }
        return page(request, [1, 2, 3]);
      };
      final c = await mount(t);
      expect(ids(c), [3, 4, 5]);
      expect(c.watchLaterHasPrevious.value, isTrue);
      await t.runAsync(
        () => c
            .getMediaList(isLoadPrevious: true)
            .timeout(const Duration(seconds: 5)),
      );
      await t.pumpAndSettle();
      expect(ids(c), [1, 2, 3, 4, 5]);
      expect(c.watchLaterHasPrevious.value, isFalse);
      expect(c.aid, 3);
      await unmount(t, c);
    },
  );

  testWidgets(
    'desktop playlist earlier button loads preceding rows and they remain playable',
    (t) async {
      http.respond = (request) {
        final q = request.queryParameters;
        if (q['direction'] != true) {
          return page(request, q['oid'] == 3 ? [3, 4, 5, 6] : []);
        }
        return page(request, q['oid'] == 3 ? [2, 3] : [1, 2]);
      };
      final c = await mount(t, count: 6);
      expect(ids(c), [2, 3, 4, 5, 6]);
      final picked = <int?>[];
      Get.to(
        () => Scaffold(
          body: MediaListPanel(
            mediaList: c.mediaList,
            onChangeEpisode: (episode) => picked.add(episode.aid),
            bvid: c.bvid,
            loadMoreMedia: c.getMediaList,
            count: 6,
            desc: false,
            onReverse: () {},
            loadPrevious: () => c.getMediaList(isLoadPrevious: true),
            hasPrevious: c.watchLaterHasPrevious,
            loadingPrevious: c.watchLaterLoading,
          ),
        ),
      );
      await t.pumpAndSettle();
      final earlier = find.byKey(const ValueKey('playlist-load-earlier'));
      expect(earlier, findsOneWidget);
      expect(
        t.widget<Text>(find.text('video-3')).style?.fontWeight,
        FontWeight.bold,
      );
      await t.tap(earlier);
      await t.pumpAndSettle();
      expect(ids(c), [1, 2, 3, 4, 5, 6]);
      expect(earlier, findsNothing);
      expect(c.aid, 3);
      await t.drag(find.byType(CustomScrollView), const Offset(0, 500));
      await t.pumpAndSettle();
      expect(find.text('video-1'), findsOneWidget);
      await t.tap(find.text('video-1'));
      await t.pumpAndSettle();
      expect(picked, [1]);
      await unmount(t, c);
    },
  );
}
