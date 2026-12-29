import 'dart:io' show Platform;

import 'package:PiliPlus/desktop/windows/home.dart';
import 'package:PiliPlus/desktop/windows/keys.dart';
import 'package:PiliPlus/desktop/windows/playback.dart';
import 'package:PiliPlus/desktop/windows/shell.dart';
import 'package:PiliPlus/pages/video/widgets/video_layout_builder.dart';
import 'package:PiliPlus/pages/video/widgets/video_layout_constraints.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

void viewport(WidgetTester tester, Size size, [double scale = 1]) {
  tester.view
    ..devicePixelRatio = scale
    ..physicalSize = size * scale;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

Future<FocusNode> pumpShell(WidgetTester tester, VoidCallback refresh) async {
  final input = TextEditingController();
  final focus = FocusNode();
  addTearDown(input.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: WindowsShell(
        pages: [(label: '首页', icon: const Icon(Icons.home), onTap: () {})],
        selected: 0,
        library: const [],
        openSettings: () {},
        search: input,
        searchFocus: focus,
        submit: () {},
        refresh: refresh,
        account: const SizedBox(width: 88),
        startCompact: false,
        child: const SizedBox.expand(key: ValueKey('blank')),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return focus;
}

void main() {
  setUp(() {
    FocusManager.instance.addEarlyKeyEventHandler(WindowsKeys.beforeFocus);
    addTearDown(
      () => FocusManager.instance.removeEarlyKeyEventHandler(
        WindowsKeys.beforeFocus,
      ),
    );
  });
  testWidgets(
    'guest sections explain access without mounting account content',
    (tester) async {
      viewport(tester, const Size(400, 440), 2);
      var login = 0;
      var mounts = 0;
      Widget view(String section, bool signedIn) => MaterialApp(
        home: Material(
          child: WindowsAccountGate(
            section: section,
            signedIn: signedIn,
            onLogin: () => login++,
            child: Builder(
              builder: (_) {
                mounts++;
                return const Text('账户内容');
              },
            ),
          ),
        ),
      );
      for (final section in ['动态', '观看记录', '收藏夹', '稍后再看']) {
        await tester.pumpWidget(view(section, false));
        expect(find.text('登录后查看$section'), findsOneWidget);
        expect(find.text('点击重试'), findsNothing);
        expect(mounts, 0);
        expect(login, 0);
      }
      await tester.tap(find.text('去登录'));
      expect(login, 1);
      await tester.pumpWidget(view('动态', true));
      expect(find.text('账户内容'), findsOneWidget);
      expect(mounts, 1);
    },
  );

  testWidgets('composition keeps toolbar keys from selecting or refreshing', (
    tester,
  ) async {
    var count = 0;
    final focus = await pumpShell(tester, () => count++);
    await tester.showKeyboard(find.byType(TextField));
    const value = TextEditingValue(
      text: 'pin',
      selection: TextSelection.collapsed(offset: 3),
      composing: TextRange(start: 0, end: 3),
    );
    tester.testTextInput.updateEditingValue(value);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    await ctrl(tester, LogicalKeyboardKey.keyK);
    expect(count, 0);
    expect(focus.hasFocus, isTrue);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.value,
      value,
    );
  });
  testWidgets(
    'video builder forwards Snap bounds without replacing the canvas',
    (tester) async {
      viewport(tester, const Size(1280, 720));
      final canvas = GlobalKey();
      Size? last;
      await tester.pumpWidget(
        MaterialApp(
          home: VideoLayoutBuilder(
            theme: 1,
            isVertical: false,
            horizontalScreen: true,
            padding: EdgeInsets.zero,
            builder: (_, info) {
              last = info.biggest;
              return WindowsPlayback(
                fullScreen: false,
                player: SizedBox.expand(key: canvas),
                intro: const Text('简介'),
                panel: const Text('评论'),
              );
            },
          ),
        ),
      );
      final original = canvas.currentContext;
      expect(original, isNotNull);
      for (final size in const [
        Size(640, 720),
        Size(800, 900),
        Size(1280, 720),
        Size(1920, 1080),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(last, size);
        expect(
          tester.getSize(find.byKey(canvas)).width,
          greaterThanOrEqualTo(size.width * .65),
        );
        expect(canvas.currentContext, same(original));
      }
    },
    skip: !Platform.isWindows,
  );

  testWidgets('Alt+Left respects editing before returning one route', (
    tester,
  ) async {
    final input = TextEditingController();
    final focus = FocusNode();
    addTearDown(input.dispose);
    addTearDown(focus.dispose);
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: key, home: const Text('主页面')),
    );
    key.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => WindowsShell(
          pages: const [],
          selected: -1,
          library: const [],
          openSettings: () {},
          search: input,
          searchFocus: focus,
          submit: () {},
          refresh: null,
          account: const SizedBox.shrink(),
          startCompact: true,
          child: const Text('次页面'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> back() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
    }

    await tester.enterText(find.byType(TextField), '测试');
    await back();
    expect(find.text('次页面'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await back();
    expect(find.text('主页面'), findsOneWidget);
  });

  test('desktop video route stays in the same layout across Snap sizes', () {
    for (final width in [400.0, 640.0, 800.0, 899.0, 900.0, 1280.0, 1920.0]) {
      final box = BoxConstraints.tight(Size(width, 720));
      expect(
        defineVideoLayoutType(box, horizontalScreen: true, isVertical: false),
        VideoLayoutType.HLH,
      );
      expect(
        defineVideoLayoutType(box, horizontalScreen: false, isVertical: false),
        VideoLayoutType.V,
      );
    }
  }, skip: !Platform.isWindows);
  testWidgets(
    'Snap uses full canvas, overlay and stable wide panel preference',
    (tester) async {
      viewport(tester, const Size(1280, 720), 1.5);
      final player = GlobalKey();
      final panel = GlobalKey();
      Widget view(bool full) => MaterialApp(
        home: Focus(
          autofocus: true,
          child: WindowsPlayback(
            fullScreen: full,
            player: SizedBox.expand(key: player),
            intro: const Text('简介'),
            panel: SizedBox.expand(key: panel),
          ),
        ),
      );
      await tester.pumpWidget(view(false));
      await tester.pumpAndSettle();
      final firstPlayer = player.currentContext;
      final firstPanel = panel.currentContext;
      final divider = find.byType(VerticalDivider);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      final oldColor = tester.widget<VerticalDivider>(divider).color;
      await mouse.moveTo(tester.getCenter(divider));
      await tester.pumpAndSettle();
      expect(tester.widget<VerticalDivider>(divider).color, isNot(oldColor));
      await tester.drag(divider, const Offset(-66, 0));
      await tester.pumpAndSettle();
      final dragged = tester.getSize(find.byKey(panel)).width;
      expect(dragged, greaterThan(400));
      for (final size in const [
        Size(640, 720),
        Size(800, 900),
        Size(400, 440),
        Size(1440, 810),
        Size(1920, 1080),
      ]) {
        tester.view.physicalSize = size * 1.5;
        await tester.pumpAndSettle();
        final narrow = size.width < 900;
        expect(
          tester.getSize(find.byKey(player)).width,
          greaterThanOrEqualTo(size.width * .65),
        );
        if (narrow) {
          expect(find.byKey(panel), findsNothing);
          await ctrl(tester, LogicalKeyboardKey.keyB);
          expect(find.byKey(panel), findsOneWidget);
          expect(tester.getSize(find.byKey(player)).width, size.width);
          await tester.pumpWidget(view(true));
          expect(find.byKey(panel), findsNothing);
          await tester.pumpWidget(view(false));
          expect(find.byKey(panel), findsOneWidget);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(find.byKey(panel), findsNothing);
        } else {
          expect(tester.getSize(find.byKey(panel)).width, dragged);
        }
        expect(panel.currentContext, same(firstPanel));
        expect(player.currentContext, same(firstPlayer));
        expect(tester.takeException(), isNull);
      }
    },
  );
  testWidgets('narrow panel is folded by default and opens over the canvas', (
    tester,
  ) async {
    viewport(tester, const Size(640, 720));
    await tester.pumpWidget(
      const MaterialApp(
        home: WindowsPlayback(
          fullScreen: false,
          player: ColoredBox(color: Colors.black, key: ValueKey('video')),
          intro: Text('简介'),
          panel: Text('列表'),
        ),
      ),
    );
    expect(tester.getSize(find.byKey(const ValueKey('video'))).width, 640);
    expect(find.text('列表'), findsNothing);
    await tester.tap(find.byTooltip('展开侧栏 (Ctrl+B)'));
    await tester.pumpAndSettle();
    expect(find.text('列表'), findsOneWidget);
    expect(tester.getSize(find.byKey(const ValueKey('video'))).width, 640);
  });
  testWidgets('Ctrl+K and F5 recover after clicking away and Escape', (
    tester,
  ) async {
    var refreshes = 0;
    final focus = await pumpShell(tester, () => refreshes++);
    for (final escape in [false, true]) {
      await ctrl(tester, LogicalKeyboardKey.keyK);
      expect(focus.hasFocus, isTrue);
      if (escape) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      } else {
        await tester.tapAt(
          tester.getCenter(find.byKey(const ValueKey('blank'))),
          kind: PointerDeviceKind.mouse,
        );
      }
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      expect(refreshes, escape ? 2 : 1);
      await ctrl(tester, LogicalKeyboardKey.keyK);
      expect(focus.hasFocus, isTrue);
    }
  });
  testWidgets('Ctrl+B leaves a composing editor alone and returns after blur', (
    tester,
  ) async {
    viewport(tester, const Size(1280, 720));
    await tester.pumpWidget(
      const MaterialApp(
        home: WindowsPlayback(
          fullScreen: false,
          player: SizedBox.expand(key: ValueKey('video')),
          intro: Text('简介'),
          panel: TextField(),
        ),
      ),
    );
    await tester.showKeyboard(find.byType(TextField));
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'pin',
        composing: TextRange(start: 0, end: 3),
      ),
    );
    await tester.pump();
    await ctrl(tester, LogicalKeyboardKey.keyB);
    expect(find.byType(TextField), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(WindowsKeys.editing, isTrue);
    tester.testTextInput.enterText('评论');
    await tester.tapAt(
      tester.getCenter(find.byKey(const ValueKey('video'))),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(WindowsKeys.editing, isFalse);
    await ctrl(tester, LogicalKeyboardKey.keyB);
    expect(find.byType(TextField), findsNothing);
  });
  testWidgets(
    'toolbar separates the shortcut, clear action and refresh at 200%',
    (tester) async {
      viewport(tester, const Size(1180, 720), 2);
      var refreshes = 0;
      final focus = await pumpShell(tester, () => refreshes++);
      expect(find.text('Ctrl+K'), findsOneWidget);
      await tester.tap(find.byTooltip('刷新 (F5)'));
      expect(refreshes, 1);
      await tester.enterText(find.byType(TextField), '有内容');
      await tester.pumpAndSettle();
      expect(find.text('Ctrl+K'), findsNothing);
      await tester.tap(find.byTooltip('清空搜索'));
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isTrue);
      expect(find.text('有内容'), findsNothing);
      tester.view.physicalSize = const Size(800, 880);
      await tester.pumpAndSettle();
      expect(find.text('Ctrl+K'), findsNothing);
      expect(find.byTooltip('首页'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('ultrawide grid caps columns while small windows stay readable', (
    tester,
  ) async {
    viewport(tester, const Size(3440, 800));
    await tester.pumpWidget(
      MaterialApp(
        home: GridView.builder(
          gridDelegate: const WindowsVideoGrid(
            maxWidth: 270,
            detailsHeight: 90,
          ),
          itemCount: 30,
          itemBuilder: (_, i) => SizedBox.expand(key: ValueKey(i)),
        ),
      ),
    );
    double top(int i) => tester.getTopLeft(find.byKey(ValueKey(i))).dy;
    expect(top(7), top(0));
    expect(top(8), greaterThan(top(0)));
    tester.view.physicalSize = const Size(942, 640);
    await tester.pumpAndSettle();
    expect(top(3), top(0));
    expect(top(4), greaterThan(top(0)));
    tester.view.physicalSize = const Size(333, 600);
    await tester.pumpAndSettle();
    expect(top(1), greaterThan(top(0)));
  });
  testWidgets('scaled minimum window keeps overlay and mouse close reachable', (
    tester,
  ) async {
    viewport(tester, const Size(320, 440), 2);
    await tester.pumpWidget(
      const MaterialApp(
        home: WindowsPlayback(
          fullScreen: false,
          player: SizedBox.expand(key: ValueKey('scaled-player')),
          intro: Text('Intro'),
          panel: SizedBox.expand(key: ValueKey('scaled-panel')),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();
    final panel = find.byKey(const ValueKey('scaled-panel'));
    final close = find.widgetWithIcon(IconButton, Icons.close);
    expect(panel, findsOneWidget);
    expect(tester.getRect(panel).left, greaterThanOrEqualTo(0));
    expect(tester.getRect(close).left, greaterThanOrEqualTo(0));
    expect(tester.getRect(close).right, lessThanOrEqualTo(320));
    expect(
      tester.getSize(find.byKey(const ValueKey('scaled-player'))).width,
      320,
    );
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Ctrl+B stays on active video route despite sibling focus', (
    tester,
  ) async {
    viewport(tester, const Size(1280, 720));
    final nav = GlobalKey<NavigatorState>();
    final sibling = FocusNode();
    addTearDown(sibling.dispose);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        home: Material(
          child: Column(
            children: [
              TextButton(
                focusNode: sibling,
                onPressed: () {},
                child: const Text('Other route control'),
              ),
              const Expanded(
                child: WindowsPlayback(
                  fullScreen: false,
                  player: SizedBox.expand(),
                  intro: Text('Intro'),
                  panel: Text('Route panel'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    sibling.requestFocus();
    await tester.pump();
    expect(sibling.hasFocus, isTrue);
    expect(find.text('Route panel'), findsOneWidget);
    await ctrl(tester, LogicalKeyboardKey.keyB);
    expect(find.text('Route panel'), findsNothing);
    nav.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Material(child: Text('Covering route')),
      ),
    );
    await tester.pumpAndSettle();
    await ctrl(tester, LogicalKeyboardKey.keyB);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('Route panel'), findsNothing);
    sibling.requestFocus();
    await tester.pump();
    await ctrl(tester, LogicalKeyboardKey.keyB);
    expect(find.text('Route panel'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
