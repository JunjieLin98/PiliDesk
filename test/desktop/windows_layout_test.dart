import 'package:PiliPlus/desktop/windows/home.dart';
import 'package:PiliPlus/desktop/windows/playback.dart';
import 'package:PiliPlus/desktop/windows/shell.dart';
import 'package:PiliPlus/desktop/windows/window_bounds.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('home follows tab selection and the actual grid viewport', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    final tabs = TabController(length: 4, vsync: tester);
    addTearDown(tabs.dispose);
    var reselected = 0;
    Widget home() => MaterialApp(
      home: Material(
        child: Column(
          children: [
            WindowsHomeTabs(
              labels: const ['推荐', '热门', '直播', '追番'],
              controller: tabs,
              reselect: () => reselected++,
            ),
            Expanded(
              child: GridView.builder(
                gridDelegate: const WindowsVideoGrid(
                  maxWidth: 310,
                  detailsHeight: 90,
                ),
                itemCount: 40,
                itemBuilder: (_, index) =>
                    SizedBox.expand(key: ValueKey(index)),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(home());
    await tester.tap(find.text('热门'));
    await tester.pumpAndSettle();
    expect(tabs.index, 1);
    expect(reselected, 0);
    await tester.tap(find.text('热门'));
    expect(reselected, 1);
    for (final (width, columns) in [
      (300, 1),
      (560, 2),
      (880, 3),
      (1056, 4),
      (1630, 6),
    ]) {
      tester.view.physicalSize = Size(width.toDouble(), 720);
      await tester.pumpAndSettle();
      Finder cell(int i) => find.byKey(ValueKey(i));
      final size = tester.getSize(cell(0));
      expect(size.width, lessThanOrEqualTo(310));
      expect(size.height, closeTo(size.width * .625 + 90, .01));
      final top = tester.getTopLeft(cell(0)).dy;
      expect(tester.getTopLeft(cell(columns - 1)).dy, top);
      expect(tester.getTopLeft(cell(columns)).dy, greaterThan(top));
      expect(tabs.index, 1);
    }
    expect(tester.takeException(), isNull);
  });

  test('window fits scaled and offset monitor work areas', () {
    const laptop = Rect.fromLTWH(0, 0, 960, 500);
    const desired = Size(1180, 720);
    expect(fitWindowsBounds(laptop, desired, null), laptop);
    const left = Rect.fromLTWH(-1920, -180, 1920, 1040);
    expect(
      fitWindowsBounds(left, desired, [-1840, -120]).topLeft,
      const Offset(-1840, -120),
    );
    expect(
      fitWindowsBounds(left, desired, [-20, 830]).bottomRight,
      left.bottomRight,
    );
    expect(fitWindowsBounds(left, desired, [50, 50]).center, left.center);
    const right = Rect.fromLTWH(1920, 0, 1600, 860);
    expect(
      fitWindowsBounds(right, desired, [2010, 20]).topLeft,
      const Offset(2010, 20),
    );
  });

  testWidgets('an existing page follows rail changes from another route', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1280, 720);
    final text = TextEditingController();
    final focus = FocusNode();
    addTearDown(text.dispose);
    addTearDown(focus.dispose);
    final body = GlobalKey();
    Widget build(bool expanded) => MaterialApp(
      home: WindowsShell(
        selected: 0,
        startCompact: false,
        initialExpanded: expanded,
        pages: [(label: '首页', icon: const Icon(Icons.home), onTap: () {})],
        library: const [],
        openSettings: () {},
        search: text,
        searchFocus: focus,
        refresh: null,
        submit: () {},
        account: const SizedBox.shrink(),
        child: SizedBox.expand(key: body),
      ),
    );
    await tester.pumpWidget(build(true));
    final original = body.currentContext;
    expect(find.text('首页'), findsOneWidget);
    await tester.pumpWidget(build(false));
    expect(find.text('首页'), findsNothing);
    await tester.pumpWidget(build(true));
    expect(find.text('首页'), findsOneWidget);
    expect(body.currentContext, same(original));
  });

  for (final scale in [1.0, 1.25, 1.5, 2.0]) {
    testWidgets('Windows navigation and search at scale $scale', (
      tester,
    ) async {
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      tester.view
        ..devicePixelRatio = scale
        ..physicalSize = Size(1280 * scale, 720 * scale);
      final text = TextEditingController();
      final focus = FocusNode();
      addTearDown(text.dispose);
      addTearDown(focus.dispose);
      var selected = -1;
      var submitted = '';
      var refreshed = false;
      final bodyKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: scale > 1.25 ? ThemeData.dark() : ThemeData.light(),
          home: WindowsShell(
            selected: 0,
            startCompact: false,
            pages: [
              (label: '首页', icon: const Icon(Icons.home), onTap: () {}),
              (
                label: '动态',
                icon: const Icon(Icons.favorite),
                onTap: () => selected = 1,
              ),
            ],
            library: const [],
            openSettings: () {},
            search: text,
            searchFocus: focus,
            refresh: () => refreshed = true,
            submit: () => submitted = text.text,
            account: const SizedBox(width: 84),
            child: SizedBox.expand(key: bodyKey),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final original = bodyKey.currentContext;
      expect(find.text('首页'), findsOneWidget);
      await tester.tap(find.text('动态'));
      expect(selected, 1);
      await tester.tap(find.byTooltip('收起导航'));
      await tester.pumpAndSettle();
      expect(find.text('首页'), findsNothing);
      expect(find.byTooltip('首页'), findsOneWidget);
      await tester.tap(find.byTooltip('展开导航'));
      await tester.pumpAndSettle();
      expect(find.text('首页'), findsOneWidget);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(focus.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      expect(refreshed, isTrue);
      await tester.enterText(find.byType(TextField), '示例视频');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      expect(submitted, '示例视频');

      tester.view.physicalSize = Size(400 * scale, 440 * scale);
      await tester.pumpAndSettle();
      expect(find.text('首页'), findsNothing);
      expect(text.text, '示例视频');
      expect(bodyKey.currentContext, same(original));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('player and panel survive resize, collapse and fullscreen', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1280, 720);
    final player = GlobalKey();
    final panel = GlobalKey();
    final layout = GlobalKey<WindowsPlaybackState>();
    Widget build(bool full) => MaterialApp(
      home: WindowsPlayback(
        key: layout,
        fullScreen: full,
        player: SizedBox.expand(key: player),
        intro: const Text('简介'),
        panel: SizedBox.expand(key: panel),
      ),
    );
    await tester.pumpWidget(build(false));
    final firstPlayer = player.currentContext;
    final firstPanel = panel.currentContext;
    final initial = tester.getSize(find.byKey(player));
    final divider = tester.getCenter(find.byType(VerticalDivider));
    await tester.dragFrom(divider, const Offset(-80, 0));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(player)).width, lessThan(initial.width));
    await tester.tap(find.byTooltip('收起侧栏 (Ctrl+B)'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(player)).width, 1280);
    expect(find.byKey(panel), findsNothing);
    expect(panel.currentContext, same(firstPanel));
    layout.currentState!.revealPanel();
    await tester.pump();
    expect(find.byKey(panel), findsOneWidget);
    await tester.pumpWidget(build(true));
    expect(tester.getSize(find.byKey(player)), const Size(1280, 720));
    expect(find.byKey(panel), findsNothing);
    expect(find.text('简介'), findsNothing);
    await tester.pumpWidget(build(false));
    expect(find.byKey(panel), findsOneWidget);
    expect(panel.currentContext, same(firstPanel));
    expect(player.currentContext, same(firstPlayer));
    expect(tester.takeException(), isNull);
  });
}
