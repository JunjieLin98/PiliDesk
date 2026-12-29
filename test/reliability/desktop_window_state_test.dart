import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/utils/desktop/window_controller.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nativeapi/nativeapi.dart';

import 'offline_http.dart';
import 'controlled_player.dart';
import 'power_isolation.dart';

class TestWindow extends Fake implements Window {
  Rectangle rectangle = const Rectangle(x: 10, y: 20, width: 800, height: 600);
  bool minimized = false, maximized = false, fullscreen = false, visible = true;
  @override
  Rectangle get bounds => rectangle;
  @override
  Point get position => Point(x: rectangle.x, y: rectangle.y);
  @override
  bool get isMinimized => minimized;
  @override
  bool get isMaximized => maximized;
  @override
  bool get isFullScreen => fullscreen;
  @override
  bool get isVisible => visible;
  @override
  void show() => visible = true;
  @override
  void hide() => visible = false;
  @override
  void focus() {}
  @override
  set opacity(double value) {}
  late FutureOr<void> Function(WindowEvent) listener;
  @override
  int addListener(FutureOr<void> Function(WindowEvent) callback) {
    listener = callback;
    return 1;
  }

  @override
  bool removeListener(int listenerId) => true;
  void emit(WindowEvent event) {
    listener(event);
  }
}

void main() {
  OfflineHttp(anonymous: true);
  late TestWindow window;
  late WindowController controller;
  PlPlayerController? player;
  ControlledPlayer? native;
  setUp(() async {
    isolatePowerControls();
    window = TestWindow();
    controller = WindowController.forTesting(window)..pauseOnMinimize = true;
    await GStorage.setting.putAll({
      SettingBoxKey.windowPosition: [10.0, 20.0],
      SettingBoxKey.windowSize: [800.0, 600.0],
    });
  });
  tearDown(() async {
    controller.dispose();
    player?.dispose();
    player = null;
    native = null;
    await Future<void>.delayed(Duration.zero);
  });
  Future<void> tick() => Future<void>.delayed(Duration.zero);
  void expectOriginal() {
    expect(GStorage.setting.get(SettingBoxKey.windowPosition), [10.0, 20.0]);
    expect(GStorage.setting.get(SettingBoxKey.windowSize), [800.0, 600.0]);
  }

  Future<void> setupPlaying() async {
    native = ControlledPlayer();
    player = PlPlayerController.getInstance()..attachHeadlessPlayer(native!);
    await player!.setDataSource(
      NetworkSource(
        videoSource: 'https://fixture.invalid/A',
        audioSource: null,
      ),
      session: player!.claimPlayback(),
      autoplay: false,
    );
    expect(player!.sourceReady, isTrue);
    await player!.play();
    expect(native!.state.playing, isTrue);
  }

  for (final (label, rect, minimized, maximized, fullscreen) in [
    (
      'minimized state',
      const Rectangle(x: 44, y: 55, width: 600, height: 400),
      true,
      false,
      false,
    ),
    (
      'minimized sentinel',
      const Rectangle(x: -32000, y: -32000, width: 160, height: 28),
      false,
      false,
      false,
    ),
    (
      'maximized',
      const Rectangle(x: 0, y: 0, width: 1920, height: 1040),
      false,
      true,
      false,
    ),
    (
      'fullscreen',
      const Rectangle(x: 0, y: 0, width: 1920, height: 1080),
      false,
      false,
      true,
    ),
    (
      'invalid size',
      const Rectangle(x: 11, y: 21, width: 0, height: 600),
      false,
      false,
      false,
    ),
    (
      'nonfinite origin',
      const Rectangle(x: double.infinity, y: 21, width: 700, height: 600),
      false,
      false,
      false,
    ),
  ]) {
    test('does not persist $label', () async {
      window
        ..rectangle = rect
        ..minimized = minimized
        ..maximized = maximized
        ..fullscreen = fullscreen;
      controller
        ..onWindowMoved()
        ..onWindowResized();
      await tick();
      expectOriginal();
    });
  }
  test('valid negative secondary-monitor origin persists normally', () async {
    window.rectangle = const Rectangle(
      x: -2560,
      y: -1080,
      width: 1100,
      height: 850,
    );
    controller
      ..onWindowMoved()
      ..onWindowResized();
    await tick();
    expect(GStorage.setting.get(SettingBoxKey.windowPosition), [
      -2560.0,
      -1080.0,
    ]);
    expect(GStorage.setting.get(SettingBoxKey.windowSize), [1100.0, 850.0]);
  });
  test('minimize pauses once and restore resumes once', () async {
    await setupPlaying();
    window
      ..minimized = true
      ..emit(const WindowMinimizedEvent(windowId: 1));
    await tick();
    final paused = !native!.state.playing;
    window.emit(const WindowMinimizedEvent(windowId: 1));
    await tick();
    window
      ..minimized = false
      ..emit(const WindowRestoredEvent(windowId: 1));
    await tick();
    window.emit(const WindowRestoredEvent(windowId: 1));
    await tick();
    expect(paused, isTrue);
    expect(native!.state.playing, isTrue);
    expect(native!.calls.where((c) => c == 'pause'), hasLength(1));
    expect(native!.calls.where((c) => c == 'play'), hasLength(2));
  });
  test('ordinary maximize restore does not resume a paused player', () async {
    await setupPlaying();
    await player!.pause();
    window
      ..maximized = true
      ..emit(const WindowMaximizedEvent(windowId: 1));
    await tick();
    window
      ..maximized = false
      ..emit(const WindowRestoredEvent(windowId: 1));
    await tick();
    expect(native!.state.playing, isFalse);
  });
  test(
    'restoring after source ownership changes does not autoplay the new source',
    () async {
      await setupPlaying();
      window
        ..minimized = true
        ..emit(const WindowMinimizedEvent(windowId: 1));
      await tick();
      final paused = !native!.state.playing;
      await player!.setDataSource(
        NetworkSource(
          videoSource: 'https://fixture.invalid/B',
          audioSource: null,
        ),
        session: player!.claimPlayback(),
        autoplay: false,
      );
      window
        ..minimized = false
        ..emit(const WindowRestoredEvent(windowId: 1));
      await tick();
      expect(paused, isTrue);
      expect(native!.state.playing, isFalse);
      expect(native!.active, endsWith('/B'));
    },
  );
  test(
    'hidden and minimized overlap pauses once and restores only when visible',
    () async {
      await setupPlaying();
      window
        ..minimized = true
        ..emit(const WindowMinimizedEvent(windowId: 1));
      await tick();
      controller.toggleVisibility();
      await tick();
      expect(window.isVisible, isFalse);
      window
        ..minimized = false
        ..emit(const WindowRestoredEvent(windowId: 1));
      await tick();
      expect(native!.state.playing, isFalse);
      controller.show();
      await tick();
      expect(native!.state.playing, isTrue);
      expect(native!.calls.where((c) => c == 'pause'), hasLength(1));
      expect(native!.calls.where((c) => c == 'play'), hasLength(2));
    },
  );
  test(
    'disabling pause-on-minimize during hidden interval suppresses autoresume',
    () async {
      await setupPlaying();
      window
        ..minimized = true
        ..emit(const WindowMinimizedEvent(windowId: 1));
      await tick();
      expect(native!.state.playing, isFalse);
      controller.pauseOnMinimize = false;
      window
        ..minimized = false
        ..emit(const WindowRestoredEvent(windowId: 1));
      await tick();
      expect(native!.state.playing, isFalse);
    },
  );
  test('rapid restore queues play after the original pause and clears the snapshot', () async {
    await setupPlaying();
    window
      ..minimized = true
      ..emit(const WindowMinimizedEvent(windowId: 1))
      ..minimized = false
      ..emit(const WindowRestoredEvent(windowId: 1));
    await tick();
    await tick();
    expect(native!.state.playing, isTrue);
    expect(native!.calls.where((c) => c == 'pause'), hasLength(1));
    expect(native!.calls.where((c) => c == 'play'), hasLength(2));
  });
  test('PiP position never overwrites stored normal window bounds', () async {
    player = PlPlayerController.getInstance()..isDesktopPip = true;
    window.rectangle = const Rectangle(
      x: -1920,
      y: 100,
      width: 480,
      height: 270,
    );
    controller
      ..onWindowMoved()
      ..onWindowResized();
    await tick();
    expectOriginal();
  });

  test(
    'immediate desktop shutdown flushes the pending move before disposal',
    () async {
      window.rectangle = const Rectangle(
        x: -1000,
        y: 123,
        width: 800,
        height: 600,
      );
      window.emit(WindowMovedEvent(windowId: 1, newPosition: window.position));
      controller.dispose();
      await GStorage.setting.flush();
      expect(GStorage.setting.get(SettingBoxKey.windowPosition), [
        -1000.0,
        123.0,
      ]);
    },
  );
}
