import 'dart:async' show Timer, unawaited;
import 'dart:io' show Platform;

import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/services/shutdown_timer_service.dart';
import 'package:PiliPlus/utils/desktop/tray_controller.dart';
import 'package:PiliPlus/utils/desktop/windows_shutdown.dart';
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:nativeapi/nativeapi.dart';

// A native minimize can report a sentinel position before its event arrives.
// Ordinary negative monitor coordinates must remain restorable.
bool canPersistWindowBounds(
  Rectangle bounds, {
  required bool isMinimized,
  required bool isMaximized,
  required bool isFullScreen,
}) =>
    !isMinimized &&
    !isMaximized &&
    !isFullScreen &&
    bounds.x.isFinite &&
    bounds.y.isFinite &&
    bounds.width.isFinite &&
    bounds.height.isFinite &&
    bounds.width > 0 &&
    bounds.height > 0 &&
    bounds.x > -32000 &&
    bounds.y > -32000;

class _WindowPauseSnapshot {
  const _WindowPauseSnapshot(this.player, this.source, this.paused);
  final PlPlayerController player;
  final Object source;
  final Future<void> paused;
  bool get current =>
      identical(PlPlayerController.instance, player) &&
      identical(player.keyboardSourceOwner, source) &&
      player.sourceReady;
}

class WindowController {
  WindowController._();
  @visibleForTesting
  WindowController.forTesting(Window window) {
    _attachWindow(window);
  }
  static WindowController get instance => _instance;
  static final WindowController _instance = WindowController._();

  int? _windowId;
  Window? _window;
  Window? get window => _window;

  double? _opacity;

  final _setting = GStorage.setting;
  bool _isMaximized = false;
  set windowMaximizedPref(bool value) {
    _setting.put(SettingBoxKey.isWindowMaximized, value);
  }

  Timer? _moveTimer;
  Timer? _resizeTimer;
  static const _kDuration = Duration(milliseconds: 200);

  late bool minimizeOnExit = Pref.minimizeOnExit;
  late bool pauseOnMinimize = Pref.pauseOnMinimize;
  late bool isPlaying = false;
  bool _isHidden = false;
  bool _isMinimized = false;
  _WindowPauseSnapshot? _autoPaused;

  void init() {
    assert(_window == null);

    final window = WindowManager.instance.getCurrent();
    if (window == null) return;
    _attachWindow(window);
  }

  void _attachWindow(Window window) {
    _window = window;
    _windowId = window.addListener(_windowListener);
    _isMaximized = window.isMaximized;
    _isMinimized = window.isMinimized;
  }

  void _windowListener(WindowEvent event) {
    if (isClosing) {
      if (event is WindowCloseRequestedEvent && !_exiting) {
        event.request.cancel();
        unawaited(onClose());
      }
      return;
    }
    switch (event) {
      case WindowFocusedEvent():
        // https://github.com/leanflutter/window_manager/issues/571
        _setOpacityOnWindows(1.0);
        break;
      case WindowBlurredEvent():
        break;
      case WindowMinimizedEvent():
        _isMinimized = true;
        _pauseIfNeeded();
        break;
      case WindowMaximizedEvent():
        windowMaximizedPref = _isMaximized = true;
        break;
      case WindowRestoredEvent():
        if (_isMaximized && !(_window?.isMaximized ?? false)) {
          windowMaximizedPref = _isMaximized = false;
        }
        _isMinimized = false;
        _playIfNeeded();
        break;
      case WindowMovedEvent():
        _moveTimer?.cancel();
        _moveTimer = Timer(_kDuration, onWindowMoved);
        break;
      case WindowResizedEvent():
        _resizeTimer?.cancel();
        _resizeTimer = Timer(_kDuration, onWindowResized);
        break;
      case WindowCreatedEvent():
        break;
      case WindowClosedEvent():
        break;
      case WindowEnteredFullScreenEvent():
        break;
      case WindowExitedFullScreenEvent():
        break;
      case WindowCloseRequestedEvent():
        event.request.cancel();
        if (TrayController.instance.showTrayIcon && minimizeOnExit) {
          _hide();
        } else {
          onClose();
        }
        break;
      case WindowPropertyChangedEvent():
        break;
      case WindowOcclusionChangedEvent():
        break;
      case WindowDockedEvent():
        break;
      case WindowUndockedEvent():
        break;
      case WindowScaleFactorChangedEvent():
    }
  }

  Rectangle? _persistableBounds(Window window) {
    final bounds = window.bounds;
    if (!canPersistWindowBounds(
      bounds,
      isMinimized: _isMinimized || window.isMinimized,
      isMaximized: _isMaximized || window.isMaximized,
      isFullScreen: window.isFullScreen,
    )) {
      return null;
    }
    return bounds;
  }

  Future<void> onWindowMoved() async {
    final window = _window;
    if (window == null) return;
    final bounds = _persistableBounds(window);
    if (bounds == null) return;
    if (PlPlayerController.instance?.updatePipBounds(bounds) ?? false) return;
    await _setting.put(SettingBoxKey.windowPosition, [bounds.x, bounds.y]);
  }

  Future<void> onWindowResized() async {
    final window = _window;
    if (window == null) return;
    final bounds = _persistableBounds(window);
    if (bounds == null) return;
    if (PlPlayerController.instance?.updatePipBounds(bounds) ?? false) return;
    await _setting.putAll({
      SettingBoxKey.windowSize: [bounds.width, bounds.height],
      SettingBoxKey.windowPosition: [bounds.x, bounds.y],
    });
  }

  void _playIfNeeded() {
    if (_isHidden || _isMinimized) return;
    final snapshot = _autoPaused;
    if (snapshot != null) unawaited(_resumeAfterPause(snapshot));
  }

  Future<void> _resumeAfterPause(_WindowPauseSnapshot snapshot) async {
    try {
      // The player's own playback queue serializes pause/play; wait for the
      // exact pause to settle even if the window is restored immediately.
      await snapshot.paused;
      if (!identical(_autoPaused, snapshot) || _isHidden || _isMinimized) {
        return;
      }
      _autoPaused = null;
      isPlaying = false;
      if (pauseOnMinimize &&
          snapshot.current &&
          !snapshot.player.playerStatus.isPlaying) {
        await snapshot.player.play();
      }
    } catch (_) {
      if (identical(_autoPaused, snapshot)) {
        _autoPaused = null;
        isPlaying = false;
      }
    }
  }

  void _pauseIfNeeded() {
    if (!pauseOnMinimize || _autoPaused != null) return;
    final player = PlPlayerController.instance;
    final source = player?.keyboardSourceOwner;
    if (player == null ||
        source == null ||
        !player.sourceReady ||
        !player.playerStatus.isPlaying) {
      return;
    }
    final snapshot = _WindowPauseSnapshot(player, source, player.pause());
    _autoPaused = snapshot;
    isPlaying = true;
    // Handle pause failure even if the window remains hidden indefinitely.
    unawaited(
      snapshot.paused.then<void>(
        (_) {},
        onError: (Object _, StackTrace _) {
          if (identical(_autoPaused, snapshot)) {
            _autoPaused = null;
            isPlaying = false;
          }
        },
      ),
    );
  }

  bool _exiting = false;
  bool get isClosing => Platform.isWindows && _shutdown.started;

  Future<void> _flushPendingBounds() async {
    final moved = _moveTimer?.isActive ?? false;
    final resized = _resizeTimer?.isActive ?? false;
    _moveTimer?.cancel();
    _resizeTimer?.cancel();
    if (!_setting.isOpen) return;
    if (resized) {
      await onWindowResized();
    } else if (moved) {
      await onWindowMoved();
    }
  }

  late final _shutdown = WindowsShutdown(
    stopDownloads: DownloadService.shutdownIfStarted,
    stopPlayer: () async {
      shutdownTimerService.reset();
      // Capture normal vs PiP bounds before releasing the player.
      final bounds = _flushPendingBounds();
      await Future.wait([bounds, PlPlayerController.shutdown()]);
    },
    flush: () async {
      await GStorage.flush();
    },
    close: () async {
      await GStorage.close();
    },
    exit: () async {
      _exiting = true;
      try {
        TrayController.instance.dispose();
        await DeviceUtils.exitApp();
      } finally {
        _exiting = false;
      }
    },
  );

  Future<void> onClose() async {
    if (Platform.isWindows) {
      if (!await _shutdown.request()) {
        SmartDialog.showToast('关闭未完成，请稍后重试退出');
      }
      return;
    }
    await GStorage.compact();
    await GStorage.close();
    TrayController.instance.dispose();
    await DeviceUtils.exitApp();
  }

  void _setOpacityOnWindows(double opacity) {
    if (Platform.isWindows && _opacity != opacity) {
      _opacity = opacity;
      _window?.opacity = opacity;
    }
  }

  void _hide() {
    _isHidden = true;
    _pauseIfNeeded();
    // https://github.com/leanflutter/window_manager/issues/571
    _setOpacityOnWindows(0.0);
    _window?.hide();
  }

  void show() {
    _window
      ?..show()
      ..focus();
    _isHidden = false;
    _isMinimized = _window?.isMinimized ?? _isMinimized;
    _playIfNeeded();
  }

  void toggleVisibility() {
    final window = _window;
    if (window == null) return;
    window.isVisible ? _hide() : show();
  }

  void dispose() {
    _autoPaused = null;
    isPlaying = false;
    if (Platform.isWindows) {
      unawaited(_flushPendingBounds());
    } else {
      _moveTimer?.cancel();
      _resizeTimer?.cancel();
    }
    _window?.removeListener(_windowId!);
    _window = null;
  }
}
