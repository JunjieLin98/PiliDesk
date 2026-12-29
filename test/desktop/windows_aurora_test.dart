import 'package:PiliPlus/desktop/windows/discovery.dart';
import 'package:PiliPlus/desktop/windows/playback.dart';
import 'package:PiliPlus/desktop/windows/shell.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('narrow hidden queue cannot retain focus or handle Space', (
    tester,
  ) async {
    final panel = FocusNode();
    addTearDown(panel.dispose);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var activations = 0;
    await tester.binding.setSurfaceSize(const Size(1280, 720));
    await tester.pumpWidget(
      MaterialApp(
        home: WindowsPlayback(
          fullScreen: false,
          player: TextButton(onPressed: () {}, child: const Text('Video')),
          panel: TextButton(
            focusNode: panel,
            onPressed: () => activations++,
            child: const Text('Queue'),
          ),
          intro: const Text('Details'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    panel.requestFocus();
    await tester.pump();
    expect(panel.hasFocus, isTrue);
    await tester.binding.setSurfaceSize(const Size(640, 520));
    await tester.pumpAndSettle();
    expect(panel.hasFocus, isFalse);
    for (var i = 0; i < 6; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(panel.hasFocus, isFalse);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(activations, 0);
  });

  testWidgets('no popup on load or when a complete title fits', (tester) async {
    const full = '短标题';
    const clipped = '一段故意在两行以内无法显示完整的长标题，以验证加载时静止的鼠标不会自动弹出多余提示。';
    Future<void> display(String label) => tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 200,
            height: 220,
            child: DiscoveryCard(
              layout: DiscoveryLayout.grid,
              title: label,
              author: '作者',
              cover: const ColoredBox(color: Colors.black),
              onOpen: () {},
            ),
          ),
        ),
      ),
    );
    final ptr = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(ptr.removePointer);
    await ptr.addPointer(location: const Offset(400, 300));
    await display(clipped);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text(clipped, findRichText: true), findsOneWidget);
    await display(full);
    await ptr.moveTo(const Offset(412, 305));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text(full, findRichText: true), findsOneWidget);
  });

  testWidgets(
    'title hover and keyboard context menu preserve the open action',
    (tester) async {
      const label = '跟着摄影师穿过白雪覆盖的山谷，从第一缕阳光到最后一班列车，记录冬日小镇里那些安静又温暖的瞬间。';
      var opened = 0;
      final menus = <Offset>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 240,
                height: 245,
                child: DiscoveryCard(
                  title: label,
                  author: '作者',
                  layout: DiscoveryLayout.grid,
                  cover: const ColoredBox(color: Colors.black),
                  onOpen: () => opened++,
                  onContext: (details) => menus.add(details.globalPosition),
                ),
              ),
            ),
          ),
        ),
      );
      final card = find.byType(DiscoveryCard);
      expect(
        tester
            .renderObject<RenderParagraph>(find.text(label))
            .didExceedMaxLines,
        isTrue,
      );
      final ptr = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(ptr.removePointer);
      await ptr.addPointer(location: Offset.zero);
      await ptr.moveTo(tester.getCenter(card));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pumpAndSettle();
      expect(find.text(label, findRichText: true), findsNWidgets(2));
      await ptr.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f10);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(menus, hasLength(2));
      expect(menus.every(tester.getRect(card).contains), isTrue);
      expect(opened, 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(opened, 1);
    },
  );

  testWidgets(
    'desktop local details follow the selected episode without a second playlist',
    (tester) async {
      var builds = 0;
      final current = ValueNotifier<int>(0);
      addTearDown(current.dispose);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final page = MaterialApp(
        home: WindowsPlayback(
          player: Builder(
            builder: (_) {
              builds++;
              return const Text('player');
            },
          ),
          panel: const Text('playlist'),
          intro: ValueListenableBuilder(
            valueListenable: current,
            builder: (_, i, _) => WindowsLocalIntro(
              title: 'Part $i',
              details: const ['Film', 'Author', '03:00', '1080P'],
              menu: const Icon(Icons.more_horiz),
            ),
          ),
          fullScreen: false,
        ),
      );
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      await tester.pumpWidget(page);
      await tester.pump();
      expect(find.text('playlist', skipOffstage: false), findsOneWidget);
      expect(find.text('Part 0'), findsOneWidget);
      expect(find.textContaining('1080P'), findsOneWidget);
      final before = builds;
      current.value = 1;
      await tester.pump();
      expect(find.text('Part 1'), findsOneWidget);
      expect(find.text('Part 0'), findsNothing);
      expect(builds, before);
      await tester.binding.setSurfaceSize(const Size(320, 480));
      await tester.pump();
      expect(find.text('playlist'), findsNothing);
      expect(find.text('Part 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'projection never crosses the refresh marker or duplicates a source index',
    () {
      for (var length = 0; length < 20; length++) {
        for (var mark = -1; mark <= length; mark++) {
          final plan = DiscoveryPlan(
            length,
            marker: mark < 0 ? null : mark,
            featured: true,
            eligible: (i) => i != 1,
          );
          final grid = List.generate(plan.count, plan.source);
          final all = [...plan.picks, ...grid.whereType<int>()]..sort();
          expect(all, List.generate(length, (i) => i));
          expect(grid.where((x) => x == null), hasLength(mark < 0 ? 0 : 1));
          if (mark >= 0) {
            expect(plan.picks.every((i) => i < mark), isTrue);
            expect(grid.indexOf(null) + plan.picks.length, mark);
          }
          if (length < 4) expect(plan.picks, isEmpty);
          if (length > 0) expect(plan.source(plan.loadAt), length - 1);
        }
      }
      final mixed = DiscoveryPlan(
        10,
        marker: 5,
        featured: true,
        eligible: (i) => i != 1,
      );
      expect(mixed.picks, [0, 2, 3]);
      expect(List.generate(mixed.count, mixed.source), [
        1,
        4,
        null,
        5,
        6,
        7,
        8,
        9,
      ]);
      expect(
        DiscoveryPlan(
          10,
          marker: 2,
          featured: true,
          eligible: (_) => true,
        ).picks,
        isEmpty,
      );
      expect(
        DiscoveryPlan(
          10,
          marker: null,
          featured: false,
          eligible: (_) => true,
        ).picks,
        isEmpty,
      );
      expect(
        DiscoveryPlan(
          10,
          marker: null,
          featured: true,
          eligible: (_) => false,
        ).picks,
        isEmpty,
      );
    },
  );

  test('removals follow the item and protect a newer response', () {
    final items = [Object(), Object(), Object(), Object()];
    final target = items[2];
    items.removeAt(0);
    expect(DiscoveryPlan.remove(items, target, 2), 1);
    expect(items, hasLength(2));
    expect(DiscoveryPlan.remove(items, target, 1), 1);
    expect(items, hasLength(2));
    expect(DiscoveryPlan.remove(items, items.last, 1), 1);
  });

  testWidgets(
    'library menu, centered search and large text preserve the page',
    (tester) async {
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(1440, 900);
      final text = TextEditingController();
      final focus = FocusNode();
      addTearDown(text.dispose);
      addTearDown(focus.dispose);
      final content = GlobalKey();
      var calls = 0;
      Widget app(bool dark, double scale) => MaterialApp(
        theme: dark ? ThemeData.dark() : ThemeData.light(),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              highContrast: scale > 1.5,
            ),
            child: WindowsShell(
              pages: [
                (label: '首页', icon: const Icon(Icons.home), onTap: () {}),
              ],
              selected: 0,
              library: [
                (
                  label: '稍后再看',
                  icon: const Icon(Icons.watch_later),
                  onTap: () => calls++,
                ),
              ],
              openSettings: () {},
              search: text,
              searchFocus: focus,
              submit: () {},
              refresh: () {},
              account: const SizedBox(width: 88),
              startCompact: false,
              initialExpanded: false,
              labelCompact: true,
              child: SizedBox.expand(key: content),
            ),
          ),
        ),
      );
      await tester.pumpWidget(app(false, 1));
      final original = content.currentContext;
      expect(tester.getTopLeft(find.byKey(content)).dx, 0);
      expect(tester.getCenter(find.byType(TextField)).dx, closeTo(720, 55));
      await tester.tap(find.byTooltip('资料库与设置'));
      await tester.pumpAndSettle();
      expect(find.text('稍后再看'), findsOneWidget);
      await tester.tap(find.text('稍后再看'));
      await tester.pumpAndSettle();
      expect(calls, 1);
      await tester.enterText(find.byType(TextField), '夜航');
      for (final w in [320.0, 400.0, 900.0, 1280.0, 1920.0]) {
        tester.view.physicalSize = Size(w, 680);
        await tester.pumpWidget(app(true, w <= 400 ? 2 : 1.25));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(text.text, '夜航');
        expect(content.currentContext, same(original));
      }
    },
  );

  testWidgets(
    'feature actions stay separate and narrow windows can return to the grid',
    (tester) async {
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(1280, 720);
      var opened = -1;
      var saved = 0;
      var menus = 0;
      var loaded = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: CustomScrollView(
              slivers: [
                DiscoveryFeed(
                  length: 11,
                  marker: 5,
                  featured: true,
                  eligible: (i) => i != 1,
                  maxWidth: 300,
                  loadMore: () => loaded++,
                  markerTile: const Text('刷新分界'),
                  itemBuilder: (context, i, layout) => DiscoveryCard(
                    key: ValueKey(i),
                    layout: layout,
                    title: '摄影入门 $i',
                    author: '测试作者',
                    duration: '03:20',
                    views: '123',
                    comments: '20',
                    cover: const ColoredBox(color: Colors.white),
                    onOpen: () => opened = i,
                    onLater: () => saved++,
                    menu: IconButton(
                      icon: const Icon(Icons.more_vert),
                      onPressed: () => menus++,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('摄影入门 0'), findsOneWidget);
      await tester.tap(find.text('稍后再看'));
      expect(saved, 1);
      expect(opened, -1);
      await tester.tap(find.text('立即观看'));
      expect(opened, 0);
      await tester.tap(find.byKey(const ValueKey(2)));
      expect(opened, 2);
      await tester.tap(find.byIcon(Icons.more_vert).first);
      expect(menus, 1);
      expect(opened, 2);
      expect(find.text('刷新分界'), findsOneWidget);
      expect(loaded, greaterThan(0));
      for (final size in [
        const Size(850, 720),
        const Size(320, 520),
        const Size(1300, 400),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(find.text('立即观看'), findsNothing);
        expect(find.text('摄影入门 0'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );
}
