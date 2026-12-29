import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/playback_session.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter_test/flutter_test.dart';

import 'controlled_player.dart';
import 'offline_http.dart';
import 'power_isolation.dart';

class RatePlayer extends ControlledPlayer {
  @override
  Future<void> setRate(double rate, {bool synchronized = true}) async {
    state.rate = rate;
  }
}

void main() {
  OfflineHttp(anonymous: true);
  late ControlledPlayer native;
  late PlPlayerController controller;
  late List<String> published;
  Future<void> open(
    PlaybackSession session,
    String id, {
    int millis = 0,
    int cid = 42,
    int duration = 120,
  }) => controller.setDataSource(
    NetworkSource(
      videoSource: 'https://fixture.invalid/$id',
      audioSource: null,
    ),
    session: session,
    cid: cid,
    autoplay: false,
    seekTo: Duration(milliseconds: millis),
    duration: Duration(seconds: duration),
    onInit: () => published.add(id),
  );
  setUp(() {
    isolatePowerControls();
    published = [];
    native = RatePlayer();
    controller = PlPlayerController.getInstance()..attachHeadlessPlayer(native);
  });
  tearDown(() async {
    if (PlPlayerController.instanceExists()) controller.dispose();
    await Future<void>.delayed(Duration.zero);
  });
  test(
    'actual source: stale same-CID open and clicks during processing',
    () async {
      final gate = native.waitOpen = Completer<void>();
      final a = controller.claimPlayback();
      final old = open(a, 'A');
      await Future<void>.delayed(Duration.zero);
      expect(native.calls, ['open:A']);
      final b = controller.claimPlayback();
      final latest = open(b, 'B', millis: 4300);
      await controller.onDoubleTapCenter();
      await controller.onDoubleTapCenter();
      expect(native.calls, ['open:A']);
      expect(controller.processing, isTrue);
      gate.complete();
      await Future<void>.delayed(Duration.zero);
      await Future.wait([old, latest]);
      expect(published, ['B']);
      expect(controller.processing, isFalse);
      expect(controller.sourceReady, isTrue);
      expect(native.active, endsWith('/B'));
      expect(controller.dataSource.videoSource, endsWith('/B'));
      expect(controller.positionInMilliseconds, 4300);
    },
  );
  test('double click replay, owner switches before seek finishes', () async {
    final a = controller.claimPlayback();
    await open(a, 'A');
    native.state.completed = true;
    final gate = native.waitSeek = Completer<void>();
    final seek = controller.onDoubleTapCenter();
    await Future<void>.delayed(Duration.zero);
    expect(native.calls, ['open:A', 'seek:0']);
    final b = controller.claimPlayback();
    final next = open(b, 'B', cid: 87, millis: 5700);
    gate.complete();
    await Future<void>.delayed(Duration.zero);
    await Future.wait([seek, next]);
    expect(native.calls, ['open:A', 'seek:0', 'open:B']);
    expect(controller.cid, 87);
    expect(controller.positionInMilliseconds, 5700);
    expect(native.state.playing, isFalse);
  });
  test('seek, close and multiple taps never reuse a released handle', () async {
    final a = controller.claimPlayback();
    await open(a, 'A');
    final gate = native.waitSeek = Completer<void>();
    final pending = controller.seekTo(const Duration(seconds: 15));
    await Future<void>.delayed(Duration.zero);
    controller.dispose();
    expect(native.disposed, isFalse);
    await controller.onDoubleTapCenter();
    controller.onForward(const Duration(seconds: 5));
    gate.complete();
    await Future<void>.delayed(Duration.zero);
    await pending;
    expect(native.calls, ['open:A', 'seek:15000', 'dispose']);
    expect(native.disposed, isTrue);
    expect(controller.videoPlayerController, isNull);
  });
  test('zero duration before metadata is not end of playback', () async {
    await open(controller.claimPlayback(), 'A', duration: 0);
    expect(controller.isCompleted, isFalse);
    await controller.onDoubleTapCenter();
    expect(native.calls, ['open:A', 'play']);
    await controller.onDoubleTapCenter();
    expect(native.calls.last, 'pause');
  });
  test(
    'explicit backward seek wins over the last pre-seek stream sample',
    () async {
      await open(controller.claimPlayback(), 'A', millis: 90000);
      final positions = <Duration>[];
      controller.addPositionListener(positions.add);
      native.ticks.add(const Duration(seconds: 90));
      final gate = native.waitSeek = Completer<void>();
      final seek = controller.seekTo(const Duration(milliseconds: 15350));
      await Future<void>.delayed(Duration.zero);
      native.ticks.add(const Duration(seconds: 91));
      expect(positions.last, const Duration(milliseconds: 15350));
      gate.complete();
      await seek;
      native.ticks.add(const Duration(milliseconds: 15460));
      expect(positions.last, const Duration(milliseconds: 15460));
    },
  );
  test('short backward seek is not overwritten by a near old sample', () async {
    await open(controller.claimPlayback(), 'A', millis: 90000);
    final positions = <Duration>[];
    controller.addPositionListener(positions.add);
    native.ticks.add(const Duration(seconds: 90));
    final gate = native.waitSeek = Completer<void>();
    final seek = controller.seekTo(const Duration(milliseconds: 89500));
    await Future<void>.delayed(Duration.zero);
    // This is a final pre-seek sample only 0.5s from the new target.
    native.ticks.add(const Duration(seconds: 90));
    final duringSeek = positions.last;
    gate.complete();
    await seek;
    // A just-late old sample can still be emitted around the acknowledgement.
    native.ticks.add(const Duration(seconds: 90));
    final afterAck = positions.last;
    native.ticks.add(const Duration(milliseconds: 89600));
    final actual = positions.last;
    expect(duringSeek, const Duration(milliseconds: 89500));
    expect(afterAck, const Duration(milliseconds: 89500));
    expect(actual, const Duration(milliseconds: 89600));
  });

  test('near queued seek feedback cannot overwrite the newer intent', () async {
    await open(controller.claimPlayback(), 'A', millis: 90000);
    final positions = <Duration>[];
    controller.addPositionListener(positions.add);
    final gate = native.waitSeek = Completer<void>();
    final first = controller.seekTo(const Duration(milliseconds: 15000));
    await Future<void>.delayed(Duration.zero);
    final second = controller.seekTo(const Duration(milliseconds: 15500));
    native.ticks.add(const Duration(milliseconds: 15000));
    final pending = positions.last;
    gate.complete();
    await Future.wait([first, second]);
    native.ticks.add(const Duration(milliseconds: 15000));
    final afterAck = positions.last;
    native.ticks.add(const Duration(milliseconds: 15600));
    expect(pending, const Duration(milliseconds: 15500));
    expect(afterAck, const Duration(milliseconds: 15500));
    expect(positions.last, const Duration(milliseconds: 15600));
  });

  for (final enabled in [false, true]) {
    test(
      'preInitPlayer=$enabled A/B/A uses only the latest handle and position',
      () async {
        await GStorage.setting.put(SettingBoxKey.preInitPlayer, enabled);
        expect(controller.preInitPlayer, enabled);
        final a = controller.claimPlayback();
        if (controller.preInitPlayer) await open(a, 'A', millis: 90000);
        final b = controller.claimPlayback();
        await open(b, 'B', cid: 45, millis: 2300);
        await open(a, 'stale-A');
        expect(native.active, endsWith('/B'));
        await open(controller.claimPlayback(), 'A', millis: 15350);
        expect(controller.positionInMilliseconds, 15350);
        expect(published, [if (enabled) 'A', 'B', 'A']);
        expect(controller.videoPlayerController, same(native));
      },
    );
  }

  test(
    'releasing held speed while locked restores the actual native rate',
    () async {
      await open(controller.claimPlayback(), 'A');
      await controller.play(hideControls: false);
      final normal = controller.playbackSpeed;
      await controller.setLongPressStatus(true);
      expect(controller.longPressStatus.value, isTrue);
      controller.controlsLock.value = true;
      await controller.setLongPressStatus(false);
      expect(controller.longPressStatus.value, isFalse);
      expect(native.state.rate, normal);
    },
  );
  test('new source does not inherit old held speed or seek state', () async {
    await open(controller.claimPlayback(), 'A');
    await controller.play(hideControls: false);
    final normal = controller.playbackSpeed;
    await controller.setLongPressStatus(true);
    expect(controller.longPressStatus.value, isTrue);
    controller.isSeeking.value = true;
    await open(controller.claimPlayback(), 'B');
    expect(controller.longPressStatus.value, isFalse);
    expect(controller.isSeeking.value, isFalse);
    expect(native.state.rate, normal);
  });
  test('live playback cannot enter seeking state', () {
    controller.isLive = true;
    controller.seekPosition.value = 7;
    controller.onSeekStart(11);
    expect(controller.isSeeking.value, isFalse);
    expect(controller.seekPosition.value, 7);
  });
}
