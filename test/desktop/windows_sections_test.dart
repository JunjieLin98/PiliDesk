import 'package:PiliPlus/desktop/windows/categories.dart';
import 'package:PiliPlus/desktop/windows/navigation.dart';
import 'package:PiliPlus/desktop/windows/danmaku_panel.dart';
import 'package:PiliPlus/desktop/windows/panes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('rail reuses mounted pages and respects multiselect', (
    tester,
  ) async {
    final history = WindowsNavigation();
    final key = GlobalKey<NavigatorState>();
    final selection = ValueNotifier(true);
    addTearDown(selection.dispose);
    var opens = 0;
    var cancelled = 0;
    final library = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        navigatorObservers: [history],
        home: const Text('首页'),
        routes: {
          '/fav': (_) => SizedBox(key: library),
          '/later': (_) => ValueListenableBuilder(
            valueListenable: selection,
            builder: (_, enabled, _) => PopScope<void>(
              canPop: !enabled,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop) {
                  cancelled++;
                  selection.value = false;
                }
              },
              child: const Text('多选'),
            ),
          ),
        },
      ),
    );
    void select(String path) {
      history.select(
        destination: path,
        open: () {
          opens++;
          key.currentState!.pushNamed(path);
        },
      );
    }

    select('/fav');
    await tester.pumpAndSettle();
    final original = library.currentContext;
    expect(original, isNotNull);
    select('/later');
    await tester.pumpAndSettle();
    select('/fav');
    await tester.pumpAndSettle();
    expect(cancelled, 1);
    expect(find.text('多选'), findsOneWidget);
    select('/fav');
    await tester.pumpAndSettle();
    expect(opens, 2);
    expect(library.currentContext, same(original));
    expect(history.select(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('首页'), findsOneWidget);
  });

  testWidgets('category navigation keeps selection and scroll across widths', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1280, 720);
    final tabs = TabController(length: 2, vsync: tester);
    final scroll = ScrollController();
    final log = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: DesktopCategories(
            desktop: true,
            tabs: TabBar(
              controller: tabs,
              tabs: const [
                Tab(text: '收藏'),
                Tab(text: '历史'),
              ],
              onTap: log.add,
            ),
            content: TabBarView(
              controller: tabs,
              children: [
                const Center(child: Text('收藏列表')),
                ListView.builder(
                  controller: scroll,
                  itemCount: 70,
                  itemBuilder: (_, i) =>
                      SizedBox(height: 64, child: Text('条目 $i')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.byType(TabBar), findsNothing);
    expect(find.byType(Tab), findsNothing);
    expect(
      tester.getSize(find.widgetWithText(TextButton, '收藏')).height,
      lessThanOrEqualTo(40),
    );
    await tester.tap(find.text('历史'));
    await tester.pumpAndSettle();
    expect(log, [1]);
    expect(tabs.index, 1);
    scroll.jumpTo(640);
    await tester.pumpAndSettle();
    final position = scroll.position;
    tester.view.physicalSize = const Size(680, 640);
    await tester.pumpAndSettle();
    expect(find.byType(TabBar), findsOneWidget);
    expect(scroll.position, same(position));
    expect(scroll.offset, 640);
    expect(tabs.index, 1);
    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    expect(log, [1, 0]);
    expect(find.text('收藏列表'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    tabs.dispose();
    scroll.dispose();
  });

  testWidgets('wide panes adapt to allocated width inside a larger window', (
    tester,
  ) async {
    Widget view(double width) => MaterialApp(
      home: Align(
        child: SizedBox(
          width: width,
          child: WindowsPanes(
            sidebar: const Text('分类'),
            content: (split) => Text(split ? '会话' : '消息与会话'),
          ),
        ),
      ),
    );
    await tester.pumpWidget(view(760));
    expect(find.text('分类'), findsOneWidget);
    expect(find.text('会话'), findsOneWidget);
    await tester.pumpWidget(view(600));
    expect(find.text('分类'), findsNothing);
    expect(find.text('消息与会话'), findsOneWidget);
  });

  testWidgets('danmaku snapshot changes only on request', (tester) async {
    var visible = <String>[];
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: WindowsDanmakuPanel(
            readVisible: () => visible,
            send: () => opened = true,
          ),
        ),
      ),
    );
    expect(find.text('当前没有弹幕，播放后可刷新'), findsOneWidget);
    visible = ['测试弹幕'];
    await tester.tap(find.byTooltip('刷新弹幕列表'));
    await tester.pumpAndSettle();
    expect(find.text('测试弹幕'), findsOneWidget);
    expect(opened, isFalse);
    await tester.tap(find.text('发弹幕'));
    expect(opened, isTrue);
  });
}
