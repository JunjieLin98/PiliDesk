import 'package:PiliPlus/desktop/windows/continuation.dart';
import 'package:PiliPlus/desktop/windows/discovery.dart';
import 'package:PiliPlus/desktop/windows/library.dart';
import 'package:PiliPlus/desktop/windows/playback.dart';
import 'package:PiliPlus/desktop/windows/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const cover = Key('cover'), menu = Key('menu');
  const title = '人间烟火里的老城，穿越历史的街巷，与一家开了六十年的照相馆相遇';
  const author = '一位在城市里用镜头记录平凡生活的观察者';
  const clock = '1:02:03';
  testWidgets('cached video duration stays in the details beside the cover', (
    t,
  ) async {
    for (final width in [144.0, 270.0]) {
      for (final position in [null, 500, 3723000]) {
        await t.pumpWidget(
          MaterialApp(
            home: Material(
              child: MediaQuery(
                data: MediaQueryData(
                  textScaler: TextScaler.linear(width < 150 ? 1.6 : 1),
                ),
                child: Center(
                  child: SizedBox(
                    height: 100,
                    width: width + 170,
                    child: Row(
                      spacing: 10,
                      children: [
                        const SizedBox(width: 160, height: 100, key: cover),
                        Expanded(
                          child: WindowsCacheDetails(
                            title: title,
                            subtitle: author,
                            metadata: author,
                            durationMs: position == null ? 0 : 3723000,
                            progressMs: position,
                            menu: const SizedBox(
                              width: 29,
                              height: 29,
                              key: menu,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(t.takeException(), isNull);
        if (position == null) {
          expect(find.text('00:00'), findsNothing);
          expect(find.text('01:02:03'), findsNothing);
        } else {
          final rect = t.getRect(find.text('01:02:03'));
          expect(rect.left, greaterThan(t.getRect(find.byKey(cover)).right));
          expect(
            rect.right,
            lessThanOrEqualTo(t.getRect(find.byKey(menu)).left),
          );
          expect(
            rect.top,
            greaterThanOrEqualTo(t.getRect(find.byType(Text).first).bottom),
          );
          expect(find.byType(LinearProgressIndicator), findsOneWidget);
          expect(
            t
                .widget<LinearProgressIndicator>(
                  find.byType(LinearProgressIndicator),
                )
                .value,
            closeTo(position / 3723000, .001),
          );
        }
      }
    }
  });
  testWidgets(
    'keyboard focus outlines the active card without obscuring the title',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: Material(
            child: SizedBox(
              width: 290,
              height: 274,
              child: DiscoveryCard(
                layout: DiscoveryLayout.grid,
                title: title,
                author: author,
                cover: const SizedBox(),
                onOpen: () {},
              ),
            ),
          ),
        ),
      );
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      final outline =
          t
                  .widget<DecoratedBox>(
                    find.byKey(const Key('discovery-focus')),
                  )
                  .decoration
              as BoxDecoration;
      final border = (outline.border! as Border).top;
      expect(border.width, greaterThanOrEqualTo(2));
      final c = border.color.computeLuminance();
      expect(1.05 / (c + .05), greaterThan(3));
    },
  );
  testWidgets(
    'Ctrl+B transfers keyboard focus and closing returns to the initiating control',
    (t) async {
      addTearDown(() => t.binding.setSurfaceSize(null));
      final source = FocusNode(), tab = FocusNode();
      addTearDown(source.dispose);
      addTearDown(tab.dispose);
      Future<void> toggle() async {
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.keyB);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await t.pumpAndSettle();
      }

      for (final w in [640.0, 1440.0]) {
        await t.binding.setSurfaceSize(Size(w, 800));
        await t.pumpWidget(
          MaterialApp(
            home: WindowsPlayback(
              fullScreen: false,
              player: const SizedBox(),
              intro: const SizedBox(),
              controls: TextButton(
                focusNode: source,
                onPressed: () {},
                child: const Text('播放'),
              ),
              panel: Column(
                children: [
                  TextButton(
                    focusNode: tab,
                    onPressed: () {},
                    child: const Text('选集'),
                  ),
                  const TextField(),
                ],
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        source.requestFocus();
        await t.pumpAndSettle();
        await toggle();
        expect(tab.hasFocus, isTrue);
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pumpAndSettle();
        expect(
          t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
          isTrue,
        );
        await t.enterText(find.byType(TextField), '保留的草稿');
        await toggle();
        expect(find.text('保留的草稿'), findsOneWidget);
        tab.requestFocus();
        await t.pumpAndSettle();
        if (w == 640) {
          await t.sendKeyEvent(LogicalKeyboardKey.escape);
          await t.pumpAndSettle();
        } else {
          await toggle();
        }
        expect(find.text('选集'), findsNothing);
        expect(source.hasFocus, isTrue);
      }
    },
  );

  for (final mode in [Brightness.light, Brightness.dark]) {
    testWidgets(
      'duration sits between metadata and menu outside every cover $mode',
      (t) async {
        addTearDown(() => t.binding.setSurfaceSize(null));
        for (final width in [1440.0, 1280.0, 960.0, 800.0, 640.0, 480.0]) {
          for (final scale in [1.0, 1.65]) {
            for (final resume in [false, true]) {
              final g = DiscoveryGeometry(width, resume, scale);
              await t.binding.setSurfaceSize(Size(width, 900));
              await t.pumpWidget(
                MaterialApp(
                  theme: ThemeData(brightness: mode),
                  home: MediaQuery(
                    data: MediaQueryData(
                      size: Size(width, 900),
                      textScaler: TextScaler.linear(scale),
                    ),
                    child: Material(
                      child: Row(
                        children: [
                          Expanded(
                            child: CustomScrollView(
                              slivers: [
                                RoseFeed(
                                  geometry: g,
                                  length: 2,
                                  marker: null,
                                  loadMore: () {},
                                  markerTile: const SizedBox(),
                                  inline: null,
                                  itemBuilder: (context, i) => DiscoveryCard(
                                    layout: DiscoveryLayout.grid,
                                    title: title,
                                    author: author,
                                    duration: i == 0 ? clock : null,
                                    menu: Icon(
                                      Icons.more_vert,
                                      key: i == 0 ? menu : null,
                                    ),
                                    cover: ColoredBox(
                                      key: i == 0 ? cover : null,
                                      color: Colors.blue,
                                    ),
                                    views: '1289万',
                                    onOpen: () {},
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(width: g.rail),
                        ],
                      ),
                    ),
                  ),
                ),
              );
              await t.pumpAndSettle();
              expect(t.takeException(), isNull);
              final time = t.getRect(find.text(clock));
              final pic = t.getRect(find.byKey(cover));
              expect(time.top, greaterThanOrEqualTo(pic.bottom));
              expect(
                time.right,
                lessThanOrEqualTo(t.getRect(find.byKey(menu)).left),
              );
              expect(
                t.getRect(find.text(author).first).right,
                lessThanOrEqualTo(time.left),
              );
              expect(find.text('00:00'), findsNothing);
              expect(pic.width / pic.height, closeTo(1.5, .01));
              for (final ratio in [4 / 3, 16 / 9]) {
                final fit = applyBoxFit(
                  BoxFit.contain,
                  Size(300 * ratio, 300),
                  pic.size,
                );
                expect(fit.source, Size(300 * ratio, 300));
                expect(
                  fit.destination.width *
                      fit.destination.height /
                      (pic.width * pic.height),
                  greaterThan(.84),
                );
              }
              final style = DefaultTextStyle.of(t.element(find.text(clock)))
                  .style
                  .merge(t.widget<Text>(find.text(clock)).style);
              final measure = TextPainter(
                text: TextSpan(text: clock, style: style),
                textDirection: TextDirection.ltr,
                textScaler: TextScaler.linear(scale),
              )..layout();
              expect(time.width + .1, greaterThanOrEqualTo(measure.width));
              measure.dispose();
            }
          }
        }
      },
    );
  }
  testWidgets(
    'queue links remain reachable inline and queue times stay off thumbnails',
    (t) async {
      int all = 0;
      addTearDown(() => t.binding.setSurfaceSize(null));
      for (final width in [480.0, 640.0, 800.0, 1280.0]) {
        for (final scale in [1.0, 1.6]) {
          final g = DiscoveryGeometry(width, true, scale);
          await t.binding.setSurfaceSize(Size(width, 800));
          await t.pumpWidget(
            MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: Scaffold(
                  body: SizedBox(
                    width: g.rail == 0 ? width - 32 : g.rail,
                    child: ContinuationPane(
                      title: title,
                      author: author,
                      seconds: 7,
                      duration: 7200,
                      cover: const SizedBox.expand(),
                      inline: g.rail == 0,
                      onResume: () {},
                      onClose: () {},
                      onAll: () {
                        all++;
                      },
                      queue: [
                        (
                          title: title,
                          author: author,
                          duration: clock,
                          cover: const ColoredBox(
                            key: cover,
                            color: Colors.black,
                          ),
                          open: () {},
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
          final link = g.rail == 0
              ? find.text('稍后再看')
              : find.textContaining('查看全部');
          expect(link, findsOneWidget);
          if (g.rail > 0) {
            expect(
              t
                  .getRect(find.byKey(cover))
                  .overlaps(t.getRect(find.text(clock))),
              isFalse,
            );
          }
          final prev = all;
          await t.tap(link);
          await t.pumpAndSettle();
          expect(all, prev + 1);
        }
      }
    },
  );
  testWidgets(
    'short cinema bounds keep title, player, controls and inline panel separate',
    (t) async {
      addTearDown(() => t.binding.setSurfaceSize(null));
      final key = GlobalKey<WindowsPlaybackState>();
      const bar = Key('bar'),
          player = Key('player'),
          controls = Key('controls'),
          panel = Key('panel');
      for (final height in [320.0, 260.0, 200.0]) {
        for (final width in [640.0, 1280.0]) {
          await t.binding.setSurfaceSize(Size(width, height));
          await t.pumpWidget(
            MaterialApp(
              home: WindowsPlayback(
                key: key,
                player: const SizedBox.expand(key: player),
                fullScreen: false,
                controls: const SizedBox.expand(key: controls),
                title: const SizedBox.expand(key: bar),
                panel: const SizedBox.expand(key: panel),
                intro: const SizedBox(),
              ),
            ),
          );
          await t.pumpAndSettle();
          for (final expanded in [false, true]) {
            if (expanded) {
              key.currentState!.revealPanel();
              await t.pumpAndSettle();
            }
            Rect rect(Key k) => t.getRect(find.byKey(k));
            expect(rect(bar).bottom, lessThanOrEqualTo(rect(player).top + .01));
            expect(
              rect(player).bottom,
              lessThanOrEqualTo(rect(controls).top + .01),
            );
            expect(rect(controls).bottom, lessThanOrEqualTo(height + .01));
            if (expanded) {
              expect(rect(controls).overlaps(rect(panel)), isFalse);
              await t.tap(find.byTooltip('收起侧栏 (Ctrl+B)'));
              await t.pumpAndSettle();
            }
            expect(t.takeException(), isNull);
          }
        }
      }
    },
  );
  testWidgets('Ctrl+K and Alt+Left fall through to an active IME editor', (
    t,
  ) async {
    final search = TextEditingController(), focus = FocusNode();
    addTearDown(search.dispose);
    addTearDown(focus.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: WindowsShell(
          pages: const [],
          library: const [],
          selected: 0,
          startCompact: false,
          refresh: null,
          openSettings: () {},
          search: search,
          searchFocus: focus,
          submit: () {},
          account: const SizedBox.shrink(),
          child: const TextField(key: Key('editor')),
        ),
      ),
    );
    await t.tap(find.byKey(const Key('editor')));
    await t.pumpAndSettle();
    t.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'han',
        composing: TextRange(start: 0, end: 3),
        selection: TextSelection.collapsed(offset: 3),
      ),
    );
    await t.pump();
    final shell = t
        .widgetList<CallbackShortcuts>(find.byType(CallbackShortcuts))
        .firstWhere(
          (e) => e.bindings.keys.whereType<SingleActivator>().any(
            (k) => k.trigger == LogicalKeyboardKey.keyK,
          ),
        );
    for (final (modifier, key, physical) in [
      (
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyK,
        PhysicalKeyboardKey.keyK,
      ),
      (
        LogicalKeyboardKey.altLeft,
        LogicalKeyboardKey.arrowLeft,
        PhysicalKeyboardKey.arrowLeft,
      ),
    ]) {
      await t.sendKeyDownEvent(modifier);
      final bind = shell.bindings.keys.whereType<SingleActivator>().singleWhere(
        (e) => e.trigger == key,
      );
      final accepted = bind.accepts(
        KeyDownEvent(
          physicalKey: physical,
          logicalKey: key,
          timeStamp: Duration.zero,
        ),
        HardwareKeyboard.instance,
      );
      await t.sendKeyUpEvent(modifier);
      expect(accepted, isFalse);
    }
  });
}
