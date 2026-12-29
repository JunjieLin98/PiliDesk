import 'dart:async';

import 'package:PiliPlus/models/common/super_resolution_type.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/playback_session.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter_test/flutter_test.dart';

import 'controlled_player.dart';
import 'offline_http.dart';
import 'power_isolation.dart';

class GatedRatePlayer extends ControlledPlayer {
  final rates = <double>[];
  Completer<void>? waitRate;
  Completer<void>? enteredRate;

  @override
  Future<void> setRate(double rate, {bool synchronized = true}) async {
    rates.add(rate);
    final gate = waitRate;
    if (gate != null) {
      waitRate = null;
      enteredRate!.complete();
      await gate.future;
    }
    state.rate = rate;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  OfflineHttp(anonymous: true);
  late PlPlayerController controller;

  setUp(() async {
    isolatePowerControls();
    await GStorage.video.put(VideoBoxKey.playSpeedDefault, 1.0);
    controller = PlPlayerController.getInstance()
      ..enableAutoLongPressSpeed = true;
  });

  tearDown(() async {
    if (PlPlayerController.instanceExists()) controller.dispose();
    await Future<void>.delayed(Duration.zero);
  });

  Future<void> open(PlaybackSession session, String id) =>
      controller.setDataSource(
        NetworkSource(
          videoSource: 'https://fixture.invalid/$id',
          audioSource: null,
        ),
        session: session,
        cid: id == 'A' ? 42 : 43,
        autoplay: false,
        duration: const Duration(seconds: 120),
      );

  Future<GatedRatePlayer> setupPlayer() async {
    final native = GatedRatePlayer();
    controller.attachHeadlessPlayer(native);
    await open(controller.claimPlayback(), 'A');
    expect(controller.sourceReady, isTrue);
    controller.playerStatus = PlayerStatus.playing;
    native.rates.clear();
    return native;
  }

  test('quick long press release restores native baseline even before first command completes', () async {
    final native = await setupPlayer();
    final gate = native.waitRate = Completer<void>();
    native.enteredRate = Completer<void>();
    final hold = controller.setLongPressStatus(true);
    await native.enteredRate!.future.timeout(const Duration(seconds: 5));
    controller.controlsLock.value = true;
    final release = controller.setLongPressStatus(false);
    gate.complete();
    await Future.wait([hold, release]).timeout(const Duration(seconds: 5));
    expect(controller.longPressStatus.value, isFalse);
    expect(native.rates, [2.0, 1.0]);
    expect(native.state.rate, 1.0);
    expect(controller.playbackSpeed, 1.0);
  });

  test('rapid ordinary rate changes use the final requested rate', () async {
    final native = await setupPlayer();
    final gate = native.waitRate = Completer<void>();
    native.enteredRate = Completer<void>();
    final first = controller.setPlaybackSpeed(1.5);
    await native.enteredRate!.future.timeout(const Duration(seconds: 5));
    final finalSpeed = controller.setPlaybackSpeed(1.0);
    gate.complete();
    await Future.wait([first, finalSpeed]).timeout(const Duration(seconds: 5));
    expect(native.rates, [1.5, 1.0]);
    expect(native.state.rate, 1.0);
    expect(controller.playbackSpeed, 1.0);
  });

  test('a source replacement waits for the old rate command and restores normal speed', () async {
    final native = await setupPlayer();
    final gate = native.waitRate = Completer<void>();
    native.enteredRate = Completer<void>();
    final press = controller.setLongPressStatus(true);
    await native.enteredRate!.future.timeout(const Duration(seconds: 5));
    final b = controller.claimPlayback();
    final next = open(b, 'B');
    final release = controller.setLongPressStatus(false);
    await Future<void>.delayed(Duration.zero);
    final openedBeforeOldRateSettled = native.calls.contains('open:B');
    gate.complete();
    await Future.wait([press, release, next])
        .timeout(const Duration(seconds: 5));
    expect(openedBeforeOldRateSettled, isFalse);
    expect(native.active, endsWith('/B'));
    expect(native.state.rate, 1.0);
    expect(controller.playbackSpeed, 1.0);
    expect(controller.longPressStatus.value, isFalse);
  });

  test('long press restores a non-default manual playback rate', () async {
    final native = await setupPlayer();
    await controller.setPlaybackSpeed(1.5);
    await controller.setLongPressStatus(true);
    expect(native.state.rate, 3.0);
    controller.controlsLock.value = true;
    await controller.setLongPressStatus(false);
    expect(native.state.rate, 1.5);
    expect(controller.playbackSpeed, 1.5);
  });

  test('invalid rates do not reach native playback', () async {
    final native = await setupPlayer();
    await controller.setPlaybackSpeed(double.nan);
    await controller.setPlaybackSpeed(0);
    expect(native.rates, isEmpty);
    expect(native.state.rate, 1.0);
    expect(controller.playbackSpeed, 1.0);
  });

  test('shader selection before native initialization cannot crash', () async {
    await controller.setShader(SuperResolutionType.disable);
    expect(controller.superResolutionType.value, SuperResolutionType.disable);
    expect(controller.videoPlayerController, isNull);
  });

  test('long press captures latest requested manual speed even while native is behind', () async {
    final native = await setupPlayer();
    final gate = native.waitRate = Completer<void>();
    native.enteredRate = Completer<void>();
    final manual = controller.setPlaybackSpeed(1.5);
    await native.enteredRate!.future.timeout(const Duration(seconds: 5));
    final hold = controller.setLongPressStatus(true);
    final release = controller.setLongPressStatus(false);
    gate.complete();
    await Future.wait([manual, hold, release])
        .timeout(const Duration(seconds: 5));
    expect(native.rates, [1.5, 3.0, 1.5]);
    expect(native.state.rate, 1.5);
    expect(controller.playbackSpeed, 1.5);
  });

  test(
    'PiP and shader preference are safe before any native source exists',
    () async {
      controller.enterDesktopPip();
      expect(controller.isDesktopPip, isFalse);
      expect(controller.isFullScreen.value, isFalse);
      await controller.setShader(SuperResolutionType.efficiency);
      expect(
        controller.superResolutionType.value,
        SuperResolutionType.efficiency,
      );
      expect(controller.videoPlayerController, isNull);
    },
  );
}
