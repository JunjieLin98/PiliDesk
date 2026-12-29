import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models_new/video/video_play_info/subtitle.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' hide Subtitle;

import 'controlled_player.dart';
import 'offline_http.dart';
import 'power_isolation.dart';

class SubtitlePlayer extends ControlledPlayer {
  final tracks = <String>[];

  @override
  Future<void> setSubtitleTrack(
    SubtitleTrack track, {
    bool synchronized = true,
  }) async {
    tracks.add(track.id);
  }

  @override
  Future<void> setRate(double rate, {bool synchronized = true}) async {
    state.rate = rate;
  }
}

Response<dynamic> source(RequestOptions request) => Response(
  requestOptions: request,
  data: {
    'code': 0,
    'data': {
      'quality': 80,
      'timelength': 300000,
      'durl': [
        {'url': 'https://fixture.invalid/media.mp4', 'length': 300000},
      ],
    },
  },
);

Map<String, dynamic> subtitleBody(String text) => {
  'body': [
    {'from': 0, 'to': 1, 'content': text},
  ],
};

Subtitle online(String id) => Subtitle(
  id: id.hashCode,
  lan: 'zh',
  lanDoc: id,
  subtitleUrl: 'https://fixture.invalid/sub-$id.json',
);

void main() {
  final http = OfflineHttp(anonymous: true);
  PlPlayerController? activePlayer;
  tearDown(() async {
    Get.reset();
    if (PlPlayerController.instanceExists()) activePlayer?.dispose();
    activePlayer = null;
    await Future<void>.delayed(Duration.zero);
  });
  setUp(() async {
    isolatePowerControls();
    await GStorage.setting.putAll({
      SettingBoxKey.autoPlayEnable: false,
      SettingBoxKey.preInitPlayer: false,
      SettingBoxKey.showDmChart: false,
    });
    await GStorage.localCache.putAll({
      LocalCacheKey.timeStamp: DateTime.now().millisecondsSinceEpoch,
      LocalCacheKey.mixinKey: 'a' * 32,
    });
  });

  Future<(VideoDetailController, SubtitlePlayer)> mount(
    WidgetTester t, {
    bool metadata = false,
    bool chart = false,
  }) async {
    if (chart) {
      await t.runAsync(
        () => GStorage.setting.put(SettingBoxKey.showDmChart, true),
      );
    }
    late VideoDetailController detail;
    await t.pumpWidget(
      GetMaterialApp(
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
        'aid': 12,
        'cid': 34,
        'bvid': 'fixture',
        'heroTag': 'fixture',
        'videoType': VideoType.ugc,
      },
    );
    await t.pumpAndSettle();
    final player = activePlayer = detail.plPlayerController;
    final native = SubtitlePlayer();
    player
      ..attachHeadlessPlayer(native)
      ..enableHeart = false;
    if (!metadata) detail.vttSubtitlesIndex.value = -2;
    final prepare = detail.queryVideoUrl();
    await t.pump(const Duration(milliseconds: 30));
    await prepare;
    await t.pump();
    if (metadata) {
      final init = detail.playerInit(autoplay: false);
      await t.pump(const Duration(milliseconds: 50));
      await init;
    } else {
      await t.runAsync(
        () => detail
            .playerInit(autoplay: false)
            .timeout(const Duration(seconds: 5)),
      );
    }
    await t.pumpAndSettle();
    expect(detail.sourceReady, isTrue);
    return (detail, native);
  }

  Future<void> unmount(WidgetTester t, VideoDetailController c) async {
    Get.back();
    await t.pumpAndSettle();
    c.plPlayerController.dispose();
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(milliseconds: 30));
  }

  testWidgets('out of range subtitle index is harmless', (t) async {
    http.respond = source;
    final (c, native) = await mount(t);
    await c.setSubtitle(1);
    expect(native.tracks, isEmpty);
    await unmount(t, c);
  });

  testWidgets(
    'late subtitle after episode reset never publishes stale cache or track',
    (t) async {
      http.respond = source;
      final (c, native) = await mount(t);
      c.subtitles.add(online('old'));
      await t.runAsync(() async {
        final gate = Completer<Response<dynamic>>();
        final started = Completer<RequestOptions>();
        http.respond = (request) {
          started.complete(request);
          return gate.future;
        };
        final pending = c.setSubtitle(1);
        final request = await started.future.timeout(
          const Duration(seconds: 5),
        );
        c.onReset();
        c.cid.value = 35;
        gate.complete(
          Response(requestOptions: request, data: subtitleBody('old content')),
        );
        await pending.timeout(const Duration(seconds: 5));
      });
      expect(native.tracks, isEmpty);
      expect(c.vttSubtitles, isEmpty);
      expect(c.vttSubtitlesIndex.value, -1);
      await unmount(t, c);
    },
  );

  testWidgets('late subtitle selection cannot replace a newer subtitle', (
    t,
  ) async {
    http.respond = source;
    final (c, native) = await mount(t);
    c.subtitles.addAll([online('old'), online('new')]);
    await t.runAsync(() async {
      final gate = Completer<Response<dynamic>>();
      final started = Completer<RequestOptions>();
      http.respond = (request) {
        if (request.path.contains('sub-old')) {
          started.complete(request);
          return gate.future;
        }
        return Response(
          requestOptions: request,
          data: subtitleBody('new content'),
        );
      };
      final pending = c.setSubtitle(1);
      final request = await started.future.timeout(const Duration(seconds: 5));
      await c.setSubtitle(2).timeout(const Duration(seconds: 5));
      gate.complete(
        Response(requestOptions: request, data: subtitleBody('old content')),
      );
      await pending.timeout(const Duration(seconds: 5));
    });
    expect(c.vttSubtitlesIndex.value, 2);
    expect(native.tracks.last, contains('new content'));
    expect(
      native.tracks.where((track) => track.contains('old content')),
      isEmpty,
    );
    await unmount(t, c);
  });

  testWidgets('missing local subtitle fails safely and does not modify cache', (
    t,
  ) async {
    http.respond = source;
    final (c, native) = await mount(t);
    final dir = await t.runAsync(
      () => Directory.systemTemp.createTemp('fixture-sub-missing-'),
    );
    addTearDown(() => dir!.delete(recursive: true));
    c.subtitles.add(
      LocalSubtitle(
        id: 11,
        lan: 'zh',
        lanDoc: 'local',
        type: 0,
        isAi: false,
        entryDirPath: dir!.path,
      ),
    );
    await t.runAsync(
      () => c.setSubtitle(1).timeout(const Duration(seconds: 5)),
    );
    expect(c.vttSubtitles, isEmpty);
    expect(native.tracks, isEmpty);
    await unmount(t, c);
  });

  testWidgets('local subtitle cached under its selected index and reused', (
    t,
  ) async {
    http.respond = source;
    final (c, native) = await mount(t);
    final dir = await t.runAsync(
      () => Directory.systemTemp.createTemp('fixture-sub-cache-'),
    );
    addTearDown(() => dir!.delete(recursive: true));
    final local = LocalSubtitle(
      id: 11,
      lan: 'zh',
      lanDoc: 'local',
      type: 0,
      isAi: false,
      entryDirPath: dir!.path,
    );
    c.subtitles.add(local);
    await t.runAsync(() async {
      final file = File(local.path);
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(subtitleBody('local content')));
      await c.setSubtitle(1).timeout(const Duration(seconds: 5));
      await file.delete();
      await c.setSubtitle(1).timeout(const Duration(seconds: 5));
    });
    expect(c.vttSubtitles.keys, [0]);
    expect(native.tracks.last, contains('local content'));
    expect(c.vttSubtitlesIndex.value, 1);
    await unmount(t, c);
  });

  testWidgets(
    'late play metadata and trend from old episode do not mutate new episode',
    (t) async {
      final playGate = Completer<Response<dynamic>>();
      final trendGate = Completer<Response<dynamic>>();
      final playStarted = Completer<RequestOptions>();
      final trendStarted = Completer<RequestOptions>();
      http.respond = (request) {
        if (request.path == Api.playInfo) {
          playStarted.complete(request);
          return playGate.future;
        }
        if (request.path.contains('/pbp/data')) {
          trendStarted.complete(request);
          return trendGate.future;
        }
        return source(request);
      };
      final (c, native) = await mount(t, metadata: true, chart: true);
      await t.pump(const Duration(milliseconds: 50));
      expect(playStarted.isCompleted, isTrue);
      expect(trendStarted.isCompleted, isTrue);
      final playRequest = await playStarted.future;
      final trendRequest = await trendStarted.future;
      c.onReset();
      c.cid.value = 35;
      playGate.complete(
        Response(
          requestOptions: playRequest,
          data: {
            'code': 0,
            'data': {
              'subtitle': {
                'subtitles': [
                  {
                    'id': 1,
                    'lan': 'zh',
                    'lan_doc': 'old',
                    'subtitle_url': 'https://fixture.invalid/old.json',
                  },
                ],
              },
            },
          },
        ),
      );
      trendGate.complete(
        Response(
          requestOptions: trendRequest,
          data: {
            'step_sec': 1,
            'events': {
              'default': [0.5, 1.5],
            },
          },
        ),
      );
      await t.pumpAndSettle();
      expect(c.subtitles, isEmpty);
      expect(c.dmTrend.value, isNull);
      expect(c.vttSubtitlesIndex.value, -1);
      expect(native.tracks, isEmpty);
      await unmount(t, c);
    },
  );

  testWidgets(
    'late interactive edge request cannot publish into the new episode',
    (t) async {
      http.respond = source;
      final (c, _) = await mount(t);
      c.graphVersion = 42;
      await t.runAsync(() async {
        final gate = Completer<Response<dynamic>>();
        final started = Completer<RequestOptions>();
        http.respond = (request) {
          started.complete(request);
          return gate.future;
        };
        final pending = c.getSteinEdgeInfo(7);
        final request = await started.future.timeout(
          const Duration(seconds: 5),
        );
        c.onReset();
        c.cid.value = 35;
        gate.complete(
          Response(requestOptions: request, data: {'code': 0, 'data': {}}),
        );
        await pending.timeout(const Duration(seconds: 5));
      });
      expect(c.steinEdgeInfo, isNull);
      await unmount(t, c);
    },
  );

  testWidgets(
    'turning subtitles off supersedes an earlier pending remote selection',
    (t) async {
      http.respond = source;
      final (c, native) = await mount(t);
      c.subtitles.add(online('old'));
      await t.runAsync(() async {
        final gate = Completer<Response<dynamic>>();
        final started = Completer<RequestOptions>();
        http.respond = (request) {
          started.complete(request);
          return gate.future;
        };
        final pending = c.setSubtitle(1);
        final request = await started.future.timeout(
          const Duration(seconds: 5),
        );
        await c.setSubtitle(0).timeout(const Duration(seconds: 5));
        gate.complete(
          Response(requestOptions: request, data: subtitleBody('old content')),
        );
        await pending.timeout(const Duration(seconds: 5));
      });
      expect(c.vttSubtitlesIndex.value, 0);
      expect(
        native.tracks.where((track) => track.contains('old content')),
        isEmpty,
      );
      expect(c.vttSubtitles, isEmpty);
      await unmount(t, c);
    },
  );

  testWidgets('external subtitle is attached only to the captured episode', (
    t,
  ) async {
    http.respond = source;
    final (c, native) = await mount(t);
    final dir = await t.runAsync(
      () => Directory.systemTemp.createTemp('fixture-sub-external-'),
    );
    addTearDown(() => dir!.delete(recursive: true));
    final owner = c.captureExternalSubtitleOwner();
    expect(owner, isNotNull);
    await t.runAsync(() async {
      final file = File('${dir!.path}/fixture.vtt');
      await file.writeAsString(
        'WEBVTT\n\n00:00:00.000 --> 00:00:01.000\nfixture',
      );
      expect(
        await c.addExternalSubtitle(
          ownerToken: owner,
          path: file.path,
          fileName: 'fixture.vtt',
        ),
        isTrue,
      );
      expect(c.vttSubtitles.keys, [0]);
      expect(c.vttSubtitlesIndex.value, 1);
      expect(native.tracks.last, file.path);
      c.onReset();
      c.cid.value = 34; // Same CID still belongs to a new playback session.
      expect(
        await c.addExternalSubtitle(
          ownerToken: owner,
          path: file.path,
          fileName: 'fixture.vtt',
        ),
        isFalse,
      );
      expect(c.subtitles, isEmpty);
      expect(c.vttSubtitles, isEmpty);
    });
    await unmount(t, c);
  });
}
