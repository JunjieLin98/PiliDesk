import 'package:PiliPlus/desktop/windows/continuation.dart';
import 'package:PiliPlus/desktop/windows/discovery.dart';
import 'package:PiliPlus/desktop/windows/playback.dart';
import 'package:PiliPlus/desktop/windows/shell.dart';
import 'package:PiliPlus/desktop/windows/surface.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'keyboard reveals clipped titles and routes menu without opening the video',
    (t) async {
      const title = '遇见杭州的第一场冬雪和湖滨的烟火气息，在雪中走完一条无人知晓的山路，直到夕阳落下';
      var opened = 0, menus = 0;
      final next = FocusNode();
      addTearDown(next.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: Material(
            child: Column(
              children: [
                SizedBox(
                  width: 180,
                  height: 220,
                  child: DiscoveryCard(
                    layout: DiscoveryLayout.grid,
                    title: title,
                    author: '示例作者',
                    cover: const ColoredBox(color: Colors.grey),
                    onOpen: () {
                      opened++;
                    },
                    onContext: (_) {
                      menus++;
                    },
                  ),
                ),
                TextButton(
                  focusNode: next,
                  onPressed: () {},
                  child: const Text('其他'),
                ),
              ],
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text(title, findRichText: true), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      expect(find.text(title, findRichText: true), findsNWidgets(2));
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.f10);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.pumpAndSettle();
      expect(menus, 1);
      expect(opened, 0);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(opened, 1);
      next.requestFocus();
      await t.pumpAndSettle();
      expect(find.text(title, findRichText: true), findsOneWidget);
      await t.tap(find.byType(DiscoveryCard), buttons: kSecondaryButton);
      expect(menus, 2);
      expect(opened, 1);
    },
  );

  testWidgets('cinema controls use compact volume and a rose selection', (
    t,
  ) async {
    const controls = Key('volume');
    final key = GlobalKey<WindowsPlaybackState>();
    await t.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorSchemeSeed: Colors.teal),
        home: WindowsPlayback(
          key: key,
          fullScreen: false,
          player: const SizedBox.expand(),
          intro: const SizedBox.shrink(),
          panel: const Text('互动'),
          controls: Center(
            child: Slider(key: controls, value: .5, onChanged: (_) {}),
          ),
        ),
      ),
    );
    key.currentState!.revealPanel();
    await t.pumpAndSettle();
    final colors = ColorScheme.of(t.element(find.text('互动')));
    expect(colors.secondaryContainer, const Color(0xff442b38));
    expect(colors.onSecondaryContainer, const Color(0xfff0b5cd));
    final style = SliderTheme.of(t.element(find.byKey(controls)));
    expect(style.trackHeight, 3);
    expect(
      style.thumbShape!.getPreferredSize(true, false),
      const Size.square(10),
    );
  });

  testWidgets(
    'cinema keeps one canvas and draft through split, snap and full screen',
    (t) async {
      addTearDown(() => t.binding.setSurfaceSize(null));
      final player = GlobalKey(), panel = GlobalKey(), intro = GlobalKey();
      final state = GlobalKey<WindowsPlaybackState>();
      const controls = Key('transport');
      Future<void> resize(double width, {bool full = false}) async {
        await t.binding.setSurfaceSize(Size(width, 900));
        await t.pumpWidget(
          MaterialApp(
            home: WindowsPlayback(
              key: state,
              fullScreen: full,
              title: const Text('雪地温泉与城堡'),
              player: SizedBox.expand(key: player),
              controls: const SizedBox.expand(key: controls),
              panel: Column(
                key: panel,
                children: const [Text('评论'), TextField()],
              ),
              intro: SizedBox.expand(key: intro),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      }

      await resize(1440);
      final original = player.currentContext;
      final originalPanel = panel.currentContext;
      Rect canvas() => t.getRect(find.byKey(player));
      expect(canvas(), const Rect.fromLTWH(16, 48, 1408, 792));
      expect(find.text('评论'), findsNothing);
      state.currentState!.revealPanel();
      await t.pumpAndSettle();
      expect(canvas(), const Rect.fromLTWH(0, 48, 1056, 594));
      await t.enterText(find.byType(TextField), '尚未发送的评论');
      for (final width in [1280.0, 800.0, 640.0, 1440.0]) {
        await resize(width);
        final interaction = t.getRect(find.byKey(panel));
        final bar = t.getRect(find.byKey(controls));
        expect(canvas().overlaps(bar), isFalse);
        expect(canvas().overlaps(interaction), isFalse);
        if (width <= 800) {
          expect(canvas().size, Size(width, width * 9 / 16));
          expect(interaction.top, greaterThanOrEqualTo(bar.bottom));
        }
        expect(player.currentContext, same(original));
        expect(panel.currentContext, same(originalPanel));
        expect(find.text('尚未发送的评论'), findsOneWidget);
      }
      final editor = t
          .widget<EditableText>(find.byType(EditableText))
          .focusNode;
      expect(editor.hasFocus, isTrue);
      await resize(1440, full: true);
      expect(editor.hasFocus, isFalse);
      expect(canvas().size, const Size(1440, 900));
      expect(find.byKey(controls), findsNothing);
      await resize(1440);
      expect(find.text('尚未发送的评论'), findsOneWidget);
      expect(player.currentContext, same(original));
      expect(editor.hasFocus, isTrue);
      await t.tap(find.byTooltip('收起侧栏 (Ctrl+B)'));
      await t.pumpAndSettle();
      expect(canvas(), const Rect.fromLTWH(16, 48, 1408, 792));
      expect(panel.currentContext, same(originalPanel));
    },
  );
  testWidgets(
    'continuation and original feed share a responsive, ordered grid',
    (t) async {
      addTearDown(() => t.binding.setSurfaceSize(null));
      const cases = {1440: 4, 1280: 3, 1100: 4, 960: 3, 800: 3, 640: 2};
      for (final entry in cases.entries) {
        for (final state in ['visible', 'guest', 'enlarged']) {
          final width = entry.key.toDouble();
          await t.binding.setSurfaceSize(Size(width, 900));
          final visible = state != 'guest';
          final enlarged = state == 'enlarged';
          final geometry = DiscoveryGeometry(
            width,
            visible,
            enlarged ? 1.65 : 1,
          );
          final expected = visible
              ? entry.value
              : width >= 1280
              ? 5
              : entry.value;
          expect(
            geometry.columns,
            enlarged ? lessThan(expected) : equals(expected),
          );
          if (width == 1440 && !enlarged && visible) {
            expect(geometry.rail, 384);
            expect(geometry.cardWidth, 233);
          }
          final shelf = ContinuationPane(
            title: '雪地温泉与城堡的建造过程' * 5,
            author: '建筑与自然',
            seconds: 432,
            duration: 1127,
            cover: const ColoredBox(color: Colors.orange),
            onResume: () {},
            onClose: () {},
            onAll: () {},
            queue: const [],
            inline: geometry.rail == 0,
          );
          await t.pumpWidget(
            MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(
                  size: Size(width, 900),
                  textScaler: TextScaler.linear(enlarged ? 1.65 : 1),
                ),
                child: Material(
                  child: Row(
                    children: [
                      Expanded(
                        child: CustomScrollView(
                          slivers: [
                            RoseFeed(
                              geometry: geometry,
                              length: 20,
                              marker: 4,
                              loadMore: () {},
                              markerTile: const Text('分界'),
                              inline: visible && geometry.rail == 0
                                  ? shelf
                                  : null,
                              itemBuilder: (context, index) => DiscoveryCard(
                                layout: DiscoveryLayout.grid,
                                title: '第$index部 窗边的一首冬日钢琴曲与新年音乐会直播回放',
                                author: '音乐家',
                                views: '12.3万',
                                duration: '02:56',
                                cover: ColoredBox(
                                  key: ValueKey(index),
                                  color: Colors.blue,
                                ),
                                onOpen: () {},
                                menu: Icon(
                                  Icons.more_horiz,
                                  key: ValueKey('menu$index'),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (geometry.rail > 0)
                        SizedBox(width: geometry.rail, child: shelf),
                    ],
                  ),
                ),
              ),
            ),
          );
          await t.pumpAndSettle();
          expect(find.text('继续播放'), visible ? findsOneWidget : findsNothing);
          expect(find.text('稍后再看'), findsNothing);
          expect(find.text('07:12'), visible ? findsOneWidget : findsNothing);
          expect(
            t
                .getRect(find.byKey(const ValueKey('menu0')))
                .overlaps(t.getRect(find.text('第0部 窗边的一首冬日钢琴曲与新年音乐会直播回放'))),
            isFalse,
          );
          if (!enlarged) {
            final a = t.getTopLeft(find.byKey(const ValueKey(0)));
            final b = t.getTopLeft(find.byKey(const ValueKey(1)));
            expect(a.dy < b.dy || a.dx < b.dx, isTrue);
            if (width == 1440 && visible) expect(a.dx, 32);
          }
          expect(t.takeException(), isNull, reason: '$width $state');
        }
      }
    },
  );

  for (final dark in [false, true]) {
    testWidgets('Rose surface, text and brand contrast dark=$dark', (t) async {
      late ThemeData result;
      await t.pumpWidget(
        MaterialApp(
          theme: dark ? ThemeData.dark() : ThemeData.light(),
          home: Builder(
            builder: (context) {
              result = DeskSurface.theme(context);
              return const Center(child: DeskMark());
            },
          ),
        ),
      );
      final c = result.colorScheme;
      expect(c.surface, Color(dark ? 0xff111416 : 0xfffdfdfd));
      expect(c.primary, Color(dark ? 0xfff0b5cd : 0xff902d54));
      expect(c.onSurfaceVariant, Color(dark ? 0xffadb7be : 0xff58636d));
      expect(t.getSize(find.byType(DeskMark)).width, 27);
    });
  }

  testWidgets('top destinations leave all the client width to content', (
    t,
  ) async {
    final text = TextEditingController();
    final focus = FocusNode();
    addTearDown(text.dispose);
    addTearDown(focus.dispose);
    addTearDown(() => t.binding.setSurfaceSize(null));
    var opened = false;
    for (final w in [1440, 1280, 1100, 960, 800, 640]) {
      await t.binding.setSurfaceSize(Size(w.toDouble(), 900));
      await t.pumpWidget(
        MaterialApp(
          home: WindowsShell(
            pages: [
              (label: '发现', icon: const Icon(Icons.home), onTap: () {}),
              (label: '动态', icon: const Icon(Icons.feed), onTap: () {}),
            ],
            selected: 0,
            library: [
              (
                label: '观看记录',
                icon: const Icon(Icons.history),
                onTap: () {
                  opened = true;
                },
              ),
            ],
            refresh: null,
            startCompact: false,
            openSettings: () {},
            search: text,
            searchFocus: focus,
            submit: () {},
            account: const SizedBox(width: 78),
            child: const SizedBox.expand(key: Key('body')),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.getTopLeft(find.byKey(const Key('body'))), const Offset(0, 56));
      final field = find.byType(TextField);
      expect(t.getSize(field).height, 34);
      await t.enterText(field, '北方的三月，雪还在下');
      await t.pumpAndSettle();
      expect(t.getSize(field).height, 34);
      expect(t.getRect(field).center.dy, closeTo(28, 1));
      await t.tap(find.byTooltip('清空搜索'));
      await t.pumpAndSettle();
      expect(focus.hasFocus, isTrue);
      expect(text.text, isEmpty);
      expect(find.text('发现'), findsOneWidget);
      expect(t.takeException(), isNull);
    }
    await t.tap(find.text('资料库'));
    await t.pumpAndSettle();
    await t.tap(find.text('观看记录'));
    await t.pumpAndSettle();
    expect(opened, isTrue);
  });
}
