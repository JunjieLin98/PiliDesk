import 'dart:async';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/data.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/playurl.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/playurl_info.dart';
import 'package:PiliPlus/pages/live_room/controller.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import 'controlled_player.dart';
import 'offline_http.dart';
import 'power_isolation.dart';

class FixtureLiveController extends LiveRoomController {
  FixtureLiveController() : super('readiness-fixture');
  final native = ControlledPlayer();
  @override
  // This fixture isolates the real query/open path; no startup API calls.
  // ignore: must_call_super
  void onInit() {
    activatePlayback();
    isMainLogin = false;
    currentQn.value = LiveQuality.flunt;
    plPlayerController.attachHeadlessPlayer(native);
  }

  @override
  void onClose() {
    leavePlayback();
    stopService();
  }

  @override
  Future<LoadingState<RoomPlayInfoData>> fetchLiveRoomInfo({
    required int roomId,
    required int qn,
    required bool onlyAudio,
  }) async => Success(
    RoomPlayInfoData(
      roomId: roomId,
      uid: 1,
      liveStatus: 1,
      playurlInfo: PlayurlInfo(playurl: Playurl(stream: [])),
    ),
  );
  @override
  Future<void>? initLiveUrl({
    int streamIndex = 0,
    int formatIndex = 0,
    int codecIndex = 0,
    int liveUrlIndex = 0,
  }) {
    videoUrl = 'https://fixture.invalid/live';
    return playerInit(autoplay: false);
  }
}

void main() {
  OfflineHttp(anonymous: true);
  FixtureLiveController? active;
  setUp(isolatePowerControls);
  tearDown(() async {
    Get.reset();
    if (PlPlayerController.instanceExists()) {
      active?.plPlayerController.dispose();
    }
    active = null;
    await Future<void>.delayed(Duration.zero);
  });
  Future<FixtureLiveController> mount(WidgetTester t) async {
    await t.pumpWidget(
      GetMaterialApp(
        home: const Scaffold(body: Text('root')),
        getPages: [
          GetPage(
            name: '/live-ready',
            page: () {
              active = Get.put(FixtureLiveController());
              return const Scaffold(body: Text('live'));
            },
          ),
        ],
      ),
    );
    Get.toNamed('/live-ready', arguments: 123);
    await t.pumpAndSettle();
    return active!;
  }

  testWidgets(
    'failed actual live source open never publishes loaded; retry can recover',
    (t) async {
      final c = await mount(t);
      final gate = c.native.waitOpen = Completer<void>();
      final first = c.queryLiveUrl();
      await t.pump();
      expect(c.native.calls, contains('open:live'));
      gate.completeError(StateError('fixture open failure'));
      await first;
      await t.pump();
      expect(c.plPlayerController.sourceReady, isFalse);
      final loadedAfterFailure = c.isLoaded.value;
      c.native.waitOpen = null;
      await c.queryLiveUrl();
      await t.pump();
      expect(c.plPlayerController.sourceReady, isTrue);
      expect(c.isLoaded.value, isTrue);
      expect(loadedAfterFailure, isFalse);
    },
  );
  testWidgets('successful headless live open publishes loaded', (t) async {
    final c = await mount(t);
    await c.queryLiveUrl();
    await t.pump();
    expect(c.plPlayerController.sourceReady, isTrue);
    expect(c.isLoaded.value, isTrue);
    expect(c.plPlayerController.videoController, isNull);
    expect(c.canMountLivePlayer, isFalse);
  });
  testWidgets('direct source retry publishes loaded without a new room query', (
    t,
  ) async {
    final c = await mount(t);
    final gate = c.native.waitOpen = Completer<void>();
    final first = c.queryLiveUrl();
    await t.pump();
    gate.completeError(StateError('fixture source failed'));
    await first;
    expect(c.isLoaded.value, isFalse);
    c.native.waitOpen = null;
    await c.playerInit(autoplay: false);
    await t.pump();
    expect(c.plPlayerController.sourceReady, isTrue);
    expect(c.isLoaded.value, isTrue);
    expect(c.canMountLivePlayer, isFalse);
  });
}
