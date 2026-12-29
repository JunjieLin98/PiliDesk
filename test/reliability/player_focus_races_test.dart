import 'dart:async';

import 'package:PiliPlus/pages/common/common_intro_controller.dart';
import 'package:PiliPlus/pages/video/widgets/player_focus.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:media_kit/media_kit.dart';

import 'controlled_player.dart';

class KeyPlayer extends Fake implements PlPlayerController {
  int forwards = 0;
  @override
  Object? keyboardSourceOwner = Object();
  @override
  final Duration fastForBackwardDuration = const Duration(seconds: 5);
  @override
  void onForward(Duration duration) {
    forwards++;
  }

  @override
  final bool isLive = false;
  @override
  final RxBool longPressStatus = false.obs;
  @override
  Timer? longPressTimer;
  @override
  final Player? videoPlayerController = ControlledPlayer();
  @override
  void cancelLongPressTimer() {
    longPressTimer?.cancel();
    longPressTimer = null;
  }

  @override
  Future<void> setLongPressStatus(bool val) async {
    longPressStatus.value = val;
  }
}

class PipKeyPlayer extends KeyPlayer {
  PipKeyPlayer({
    required this.hasNative,
    required bool fullscreen,
    required bool isDesktopPip,
  }) : _fullscreen = fullscreen.obs,
       _pip = isDesktopPip;
  final bool hasNative;
  final RxBool _fullscreen;
  bool _pip;
  final _lock = true.obs;
  final _controls = true.obs;
  @override
  Player? get videoPlayerController =>
      hasNative ? super.videoPlayerController : null;
  @override
  RxBool get isFullScreen => _fullscreen;
  @override
  bool get isDesktopPip => _pip;
  @override
  set isDesktopPip(bool value) => _pip = value;
  @override
  RxBool get controlsLock => _lock;
  @override
  RxBool get showControls => _controls;
  int pipToggles = 0;
  @override
  void toggleDesktopPip() {
    pipToggles++;
    isDesktopPip = !isDesktopPip;
    isFullScreen.value = isDesktopPip;
  }
}

class KeyIntro extends Fake implements CommonIntroController {
  var coins = 0;
  var tripleStarts = 0, tripleLikes = 0, tripleCancels = 0;
  @override
  void onStartTriple() {
    tripleStarts++;
  }

  @override
  void onCancelTriple([bool isTapUp = false]) {
    tripleCancels++;
    if (isTapUp) tripleLikes++;
  }

  @override
  bool get isTripling => false;
  @override
  void actionCoinVideo() {
    coins++;
  }
}

Widget app(KeyPlayer player, KeyIntro intro, {FocusNode? outside}) =>
    MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            PlayerFocus(
              plPlayerController: player,
              introController: intro,
              onSendDanmaku: () {},
              child: const Text('player'),
            ),
            if (outside != null) TextField(focusNode: outside),
          ],
        ),
      ),
    );
void main() {
  testWidgets(
    'Ctrl and Alt modified coin shortcut never invokes a transaction',
    (tester) async {
      final player = KeyPlayer(), intro = KeyIntro();
      await tester.pumpWidget(app(player, intro));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyW);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyW);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      expect(intro.coins, 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyW);
      expect(intro.coins, 1);
    },
  );
  testWidgets('keyboard fast forward releases when player loses focus', (
    tester,
  ) async {
    final player = KeyPlayer(), intro = KeyIntro(), outside = FocusNode();
    await tester.pumpWidget(app(player, intro, outside: outside));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 250));
    expect(player.longPressStatus.value, isTrue);
    outside.requestFocus();
    await tester.pump();
    final released = !player.longPressStatus.value;
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpWidget(const SizedBox());
    outside.dispose();
    expect(released, isTrue);
  });

  testWidgets(
    'short right arrow seeks once; modifier interrupted key never seeks',
    (tester) async {
      final player = KeyPlayer(), intro = KeyIntro();
      await tester.pumpWidget(app(player, intro));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      expect(player.forwards, 1);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump(const Duration(milliseconds: 250));
      expect(player.longPressStatus.value, isFalse);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(player.forwards, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'held fast-forward releases on app inactive and stale keyup does not seek',
    (tester) async {
      final player = KeyPlayer(), intro = KeyIntro();
      await tester.pumpWidget(app(player, intro));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 250));
      expect(player.longPressStatus.value, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(player.longPressStatus.value, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      expect(player.forwards, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('changing player releases only old keyboard-owned state', (
    tester,
  ) async {
    final a = KeyPlayer(), b = KeyPlayer(), intro = KeyIntro();
    await tester.pumpWidget(app(a, intro));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 250));
    expect(a.longPressStatus.value, isTrue);
    b.longPressStatus.value = true; // Other gesture on different controller.
    await tester.pumpWidget(app(b, intro));
    await tester.pump();
    expect(a.longPressStatus.value, isFalse);
    expect(b.longPressStatus.value, isTrue);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    expect(b.longPressStatus.value, isTrue);
    expect(b.forwards, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('plain Q likes once; blocked Q release cancels without liking', (
    tester,
  ) async {
    final player = KeyPlayer(), intro = KeyIntro();
    await tester.pumpWidget(app(player, intro));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
    expect(intro.tripleStarts, 1);
    expect(intro.tripleLikes, 1);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyQ);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyQ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(intro.tripleStarts, 2);
    expect(intro.tripleCancels, 2);
    expect(intro.tripleLikes, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'source replacement cancels pending key work and old release never seeks new source',
    (tester) async {
      final player = KeyPlayer(), intro = KeyIntro();
      await tester.pumpWidget(app(player, intro));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      player.keyboardSourceOwner = Object();
      await tester.pump(const Duration(milliseconds: 250));
      expect(player.longPressStatus.value, isFalse);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      expect(player.forwards, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );
  for (final (label, hasNative, fullscreen, pip, expected) in [
    ('normal window enters PiP', true, false, false, 1),
    ('active PiP exits even though fullscreen', true, true, true, 1),
    ('active PiP exits even without a player', false, true, true, 1),
    ('ordinary fullscreen cannot enter PiP', true, true, false, 0),
    ('no player cannot enter PiP', false, false, false, 0),
  ]) {
    testWidgets('P key $label', (tester) async {
      final player = PipKeyPlayer(
        hasNative: hasNative,
        fullscreen: fullscreen,
        isDesktopPip: pip,
      );
      await tester.pumpWidget(app(player, KeyIntro()));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
      await tester.pump();
      expect(player.pipToggles, expected);
      expect(player.isDesktopPip, expected == 1 ? !pip : pip);
      expect(player.controlsLock.value, expected == 0);
      expect(player.showControls.value, expected == 0);
      await tester.pumpWidget(const SizedBox());
    }, skip: !PlatformUtils.isDesktop);
  }
}
