import 'dart:async';
import 'dart:io' show exit, Platform;
import 'dart:math' as math;

import 'package:PiliPlus/desktop/windows/keys.dart';
import 'package:PiliPlus/pages/common/common_intro_controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:collection/collection.dart';
import 'package:flutter/services.dart'
    show KeyDownEvent, KeyUpEvent, LogicalKeyboardKey, HardwareKeyboard;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

class PlayerFocus extends StatefulWidget {
  const PlayerFocus({
    super.key,
    required this.child,
    required this.plPlayerController,
    this.introController,
    required this.onSendDanmaku,
    this.canPlay,
    this.onSkipSegment,
    this.onRefresh,
  });

  final Widget child;
  final PlPlayerController plPlayerController;
  final CommonIntroController? introController;
  final VoidCallback onSendDanmaku;
  final ValueGetter<bool>? canPlay;
  final ValueGetter<bool>? onSkipSegment;
  final VoidCallback? onRefresh;

  @override
  State<PlayerFocus> createState() => _PlayerFocusState();
}

class _PlayerFocusState extends State<PlayerFocus> with WidgetsBindingObserver {
  PlPlayerController get plPlayerController => widget.plPlayerController;
  CommonIntroController? get introController => widget.introController;
  VoidCallback get onSendDanmaku => widget.onSendDanmaku;
  ValueGetter<bool>? get canPlay => widget.canPlay;
  ValueGetter<bool>? get onSkipSegment => widget.onSkipSegment;
  VoidCallback? get onRefresh => widget.onRefresh;

  // Only the keyboard key that initiated an operation may release it.
  // Use the controller's timer slot so source changes can cancel it too.
  LogicalKeyboardKey? _arrowKey;
  Timer? _arrowTimer;
  Object? _arrowSource;
  bool _keyboardSeeking = false;
  bool _keyboardFastForward = false;
  LogicalKeyboardKey? _tripleKey;

  static bool _isArrow(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.arrowLeft ||
      key == LogicalKeyboardKey.arrowRight ||
      key == LogicalKeyboardKey.arrowUp ||
      key == LogicalKeyboardKey.arrowDown;

  static bool _isTriple(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.keyQ || key == LogicalKeyboardKey.keyR;

  static bool _windowsBlocked(LogicalKeyboardKey key) {
    if (!Platform.isWindows) return false;
    final keyboard = HardwareKeyboard.instance;
    return WindowsKeys.editing ||
        key == LogicalKeyboardKey.tab ||
        SmartDialog.checkExist() ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(covariant PlayerFocus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.plPlayerController, plPlayerController) ||
        !identical(oldWidget.introController, introController)) {
      _cancelHeld(oldWidget.plPlayerController, oldWidget.introController);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _cancelHeld(plPlayerController, introController);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelHeld(plPlayerController, introController);
    super.dispose();
  }

  void _releaseArrow(PlPlayerController player, {required bool commit}) {
    final key = _arrowKey;
    if (key == null) return;
    final timer = _arrowTimer;
    final ownsTimer = timer != null && identical(player.longPressTimer, timer);
    final sameSource = identical(_arrowSource, player.keyboardSourceOwner);
    final ownsSeek = _keyboardSeeking;
    final ownsFastForward = _keyboardFastForward;
    _arrowKey = null;
    _arrowTimer = null;
    _arrowSource = null;
    _keyboardSeeking = _keyboardFastForward = false;
    timer?.cancel();
    if (ownsTimer) player.cancelLongPressTimer();
    if (!sameSource) return;
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (commit &&
          !player.isLive &&
          player.videoPlayerController != null &&
          ownsTimer) {
        player.multiBackwardEnd();
      } else if (ownsSeek && player.isSeeking.value) {
        player.onSeekEnd();
      }
    } else if (key == LogicalKeyboardKey.arrowRight) {
      if (ownsFastForward && player.longPressStatus.value) {
        unawaited(player.setLongPressStatus(false));
      } else if (commit &&
          (ownsTimer || ownsFastForward) &&
          !player.isLive &&
          player.videoPlayerController != null &&
          !player.longPressStatus.value) {
        player.onForward(player.fastForBackwardDuration);
      }
    }
  }

  void _cancelTriple(CommonIntroController? intro) {
    if (_tripleKey == null) return;
    _tripleKey = null;
    intro?.onCancelTriple();
  }

  void _cancelHeld(PlPlayerController player, CommonIntroController? intro) {
    _releaseArrow(player, commit: false);
    _cancelTriple(intro);
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: true,
      onFocusChange: (focused) {
        if (!focused) _cancelHeld(plPlayerController, introController);
      },
      onKeyEvent: (node, event) {
        final key = event.logicalKey;
        final blocked = _windowsBlocked(key);
        // Key-up must be allowed to release keyboard-owned state even if
        // focus has moved into an editor, a dialog, or a modifier is held.
        if (event is KeyUpEvent && _arrowKey == key) {
          _releaseArrow(plPlayerController, commit: !blocked);
          return blocked ? KeyEventResult.ignored : KeyEventResult.handled;
        }
        if (event is KeyUpEvent && _tripleKey == key) {
          _tripleKey = null;
          introController?.onCancelTriple(
            !blocked && key == LogicalKeyboardKey.keyQ,
          );
          return blocked ? KeyEventResult.ignored : KeyEventResult.handled;
        }
        if (blocked) {
          _cancelHeld(plPlayerController, introController);
          return KeyEventResult.ignored;
        }
        if (_isArrow(key)) {
          if (event is KeyDownEvent) _startArrow(key);
          return KeyEventResult.handled;
        }
        if (_isTriple(key)) {
          if (event is KeyDownEvent) _startTriple(key);
          return KeyEventResult.handled;
        }
        if (event is KeyDownEvent) _cancelTriple(introController);
        final handled = _handleKey(context, event);
        if (handled || key == LogicalKeyboardKey.tab) {
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: widget.child,
    );
  }

  void _startArrow(LogicalKeyboardKey key) {
    _cancelTriple(introController);
    if (_arrowKey == key || !hasPlayer) return;
    final player = plPlayerController;
    final horizontal =
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight;
    if (horizontal && player.isLive) return;
    _releaseArrow(player, commit: false);
    if (key == LogicalKeyboardKey.arrowRight && player.longPressStatus.value) {
      return; // A touch/other gesture owns fast-forward.
    }
    _arrowKey = key;
    _arrowSource = player.keyboardSourceOwner;
    player.cancelLongPressTimer();
    late final Timer timer;
    bool ownsTimer() =>
        _arrowKey == key &&
        identical(player.longPressTimer, timer) &&
        identical(plPlayerController, player) &&
        identical(_arrowSource, player.keyboardSourceOwner);
    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown) {
      final increase = key == LogicalKeyboardKey.arrowUp;
      _setVolume(isIncrease: increase);
      timer = Timer.periodic(const Duration(milliseconds: 150), (_) {
        if (ownsTimer()) {
          _setVolume(isIncrease: increase);
        } else {
          timer.cancel();
        }
      });
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      player
        ..hidePreviewIfNeeded()
        ..seekPosition.value = player.position.value;
      timer = Timer.periodic(const Duration(milliseconds: 200), (_) {
        if (ownsTimer()) {
          _keyboardSeeking = true;
          player.multiBackwardStart();
        } else {
          timer.cancel();
        }
      });
    } else {
      timer = Timer(const Duration(milliseconds: 200), () {
        if (!ownsTimer()) return;
        player.cancelLongPressTimer();
        _keyboardFastForward = true;
        unawaited(player.setLongPressStatus(true));
      });
    }
    _arrowTimer = player.longPressTimer = timer;
  }

  void _startTriple(LogicalKeyboardKey key) {
    if (HardwareKeyboard.instance.isMetaPressed) {
      if (key == LogicalKeyboardKey.keyQ && Platform.isMacOS) exit(0);
      return;
    }
    if (plPlayerController.isLive) {
      onRefresh?.call();
      return;
    }
    final intro = introController;
    if (intro == null || _tripleKey == key) return;
    _cancelTriple(intro);
    _tripleKey = key;
    intro.onStartTriple();
  }

  bool get isFullScreen => plPlayerController.isFullScreen.value;
  bool get hasPlayer => plPlayerController.videoPlayerController != null;

  void _setVolume({required bool isIncrease}) {
    final volume = isIncrease
        ? math.min(
            plPlayerController.maxVolume,
            plPlayerController.volume.value + 0.1,
          )
        : math.max(0.0, plPlayerController.volume.value - 0.1);
    plPlayerController.setVolume(volume);
  }

  void _stepPlaybackSpeed({required bool isIncrease}) {
    final speed = plPlayerController.playbackSpeed;
    final speedList = plPlayerController.speedList;
    final newSpeed = isIncrease
        ? speedList.where((e) => e > speed).minOrNull
        : speedList.where((e) => e < speed).maxOrNull;
    if (newSpeed != null) {
      plPlayerController.setPlaybackSpeed(newSpeed);
    }
    SmartDialog.showToast('${newSpeed ?? speed}x播放');
  }

  bool _handleKey(BuildContext context, KeyEvent event) {
    final key = event.logicalKey;

    if (event is KeyDownEvent) {
      switch (key) {
        case LogicalKeyboardKey.space:
          if (plPlayerController.isLive || (canPlay?.call() ?? false)) {
            if (hasPlayer) {
              plPlayerController.onDoubleTapCenter();
            }
          }
          return true;

        case LogicalKeyboardKey.keyF:
          final isFullScreen = this.isFullScreen;
          if (isFullScreen && plPlayerController.controlsLock.value) {
            plPlayerController
              ..controlsLock.value = false
              ..showControls.value = false;
          }
          plPlayerController.triggerFullScreen(
            status: !isFullScreen,
            inAppFullScreen: HardwareKeyboard.instance.isShiftPressed,
          );
          return true;

        case LogicalKeyboardKey.keyD:
          final newVal = !plPlayerController.enableShowDanmakuAdaptive.value;
          plPlayerController.enableShowDanmakuAdaptive.value = newVal;
          if (!plPlayerController.tempPlayerConf) {
            GStorage.setting.put(
              plPlayerController.isLive
                  ? SettingBoxKey.enableShowLiveDanmaku
                  : SettingBoxKey.enableShowDanmaku,
              newVal,
            );
          }
          return true;

        case LogicalKeyboardKey.keyP:
          if (PlatformUtils.isDesktop &&
              (plPlayerController.isDesktopPip ||
                  (hasPlayer && !isFullScreen))) {
            plPlayerController
              ..toggleDesktopPip()
              ..controlsLock.value = false
              ..showControls.value = false;
          }
          return true;

        case LogicalKeyboardKey.keyM:
          if (hasPlayer) {
            final isMuted = !plPlayerController.isMuted;
            plPlayerController.setVolumeCapped(
              plPlayerController.videoPlayerController,
              isMuted ? 0 : plPlayerController.volume.value,
            );
            plPlayerController.isMuted = isMuted;
            SmartDialog.showToast('${isMuted ? '' : '取消'}静音');
          }
          return true;

        case LogicalKeyboardKey.keyS:
          if (hasPlayer && (isFullScreen || plPlayerController.isDesktopPip)) {
            plPlayerController.takeScreenshot();
          }
          return true;

        case LogicalKeyboardKey.keyL:
          if (isFullScreen || plPlayerController.isDesktopPip) {
            plPlayerController.onLockControl(
              !plPlayerController.controlsLock.value,
            );
          }
          return true;

        case LogicalKeyboardKey.enter:
          if (onSkipSegment?.call() ?? false) {
            return true;
          }
          onSendDanmaku();
          return true;
      }

      if (!plPlayerController.isLive) {
        final isDigit1 = key == LogicalKeyboardKey.digit1;
        if (isDigit1 || key == LogicalKeyboardKey.digit2) {
          if (HardwareKeyboard.instance.isShiftPressed && hasPlayer) {
            final speed = isDigit1 ? 1.0 : 2.0;
            if (speed != plPlayerController.playbackSpeed) {
              plPlayerController.setPlaybackSpeed(speed);
            }
            SmartDialog.showToast('${speed}x播放');
          }
          return true;
        }

        switch (key) {
          case LogicalKeyboardKey.keyW:
            if (HardwareKeyboard.instance.isMetaPressed) {
              return true;
            }
            introController?.actionCoinVideo();
            return true;

          case LogicalKeyboardKey.keyE:
            introController?.actionFavVideo(isQuick: true);
            return true;

          case LogicalKeyboardKey.keyT || LogicalKeyboardKey.keyV:
            introController?.viewLater();
            return true;

          case LogicalKeyboardKey.keyG:
            if (introController case final UgcIntroController ugcCtr) {
              ugcCtr.actionRelationMod(context);
            }
            return true;

          case LogicalKeyboardKey.bracketLeft:
            if (introController case final introController?) {
              if (!introController.prevPlay()) {
                SmartDialog.showToast('已经是第一集了');
              }
            }
            return true;

          case LogicalKeyboardKey.bracketRight:
            if (introController case final introController?) {
              if (!introController.nextPlay()) {
                SmartDialog.showToast('已经是最后一集了');
              }
            }
            return true;

          case LogicalKeyboardKey.comma || LogicalKeyboardKey.period:
            if (hasPlayer && !plPlayerController.longPressStatus.value) {
              _stepPlaybackSpeed(isIncrease: key == LogicalKeyboardKey.period);
            }
            return true;
        }
      }
    }

    return false;
  }
}
