import 'package:PiliPlus/desktop/windows/library.dart';
import 'package:PiliPlus/desktop/windows/shell.dart';
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final signedIn in [false, true]) {
    testWidgets(
      'library title links call the existing routes with one back action, signedIn=$signedIn',
      (t) async {
        final input = TextEditingController();
        final focus = FocusNode();
        addTearDown(input.dispose);
        addTearDown(focus.dispose);
        addTearDown(() => t.binding.setSurfaceSize(null));
        await t.binding.setSurfaceSize(const Size(1440, 900));
        var opened = 0;
        await t.pumpWidget(
          MaterialApp(
            home: WindowsShell(
              pages: const [],
              selected: -1,
              startCompact: false,
              openSettings: () {},
              refresh: null,
              search: input,
              searchFocus: focus,
              submit: () {},
              account: const SizedBox.shrink(),
              activeSection: '观看记录',
              library: [
                (label: '观看记录', icon: const Icon(Icons.history), onTap: () {}),
                (
                  label: '稍后再看',
                  icon: const Icon(Icons.watch_later),
                  onTap: () {
                    opened++;
                  },
                ),
              ],
              child: WindowsAccountGate(
                section: '观看记录',
                signedIn: signedIn,
                showBack: true,
                onLogin: () {},
                child: Scaffold(
                  appBar: AppBar(
                    leading: const BackButton(),
                    title: const WindowsLibraryTitle('观看记录'),
                  ),
                  body: const Text('受保护的内容'),
                ),
              ),
            ),
          ),
        );
        expect(find.byType(BackButton), findsOneWidget);
        expect(find.text('受保护的内容'), signedIn ? findsOneWidget : findsNothing);
        expect(
          find.text('登录后查看观看记录'),
          signedIn ? findsNothing : findsOneWidget,
        );
        expect(find.text('稍后再看'), findsOneWidget);
        await t.tap(find.text('稍后再看'));
        await t.pumpAndSettle();
        expect(opened, 1);
        await t.binding.setSurfaceSize(const Size(400, 550));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.byType(BackButton), findsOneWidget);
      },
    );
  }
  testWidgets(
    'history actions, metadata and progress fit a narrow scaled window',
    (t) async {
      addTearDown(() => t.binding.setSurfaceSize(null));
      int selected = 0, opened = 0;
      for (final width in [1440.0, 800.0, 640.0, 400.0]) {
        await t.binding.setSurfaceSize(Size(width, 800));
        await t.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: Size(width, 800),
                textScaler: TextScaler.linear(width < 700 ? 1.75 : 1),
              ),
              child: Material(
                child: ListView(
                  children: [
                    WindowsHistoryRow(
                      heading: '今天',
                      timestamp: 172800,
                      title: '长片名与多个分集的连续观看体验' * 3,
                      subtitle: '作者 · 上集',
                      progress: 13,
                      duration: 73,
                      thumbnail: const ColoredBox(color: Colors.grey),
                      menu: const Icon(Icons.more_horiz),
                      open: () {
                        opened++;
                      },
                      select: () {
                        selected++;
                      },
                      selecting: false,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.text('00:13 / 01:13'), findsOneWidget);
        await t.tap(find.text('作者 · 上集'), buttons: kSecondaryButton);
        await t.tap(find.text('作者 · 上集'));
      }
      expect(opened, 4);
      expect(selected, 4);
    },
  );

  test(
    'library dates cross year and incomplete progress never claims completion',
    () {
      final now = DateTime(2026, 1, 1, 10);
      String? day(DateTime? date) => LibraryDate.heading(
        date == null ? null : date.millisecondsSinceEpoch ~/ 1000,
        now,
      );
      expect(day(now), '今天');
      expect(day(DateTime(2025, 12, 31, 23)), '昨天');
      expect(day(DateTime(2025, 12, 30)), '2025 年 12 月 30 日');
      expect(day(null), isNull);
      expect(LibraryDate.progress(-1, 100), '已看完');
      expect(LibraryDate.progress(100, 100), '已看完');
      expect(LibraryDate.progress(32, 90), '00:32 / 01:30');
      expect(LibraryDate.progress(12, null), isNull);
      expect(LibraryDate.progress(null, 99), isNull);
      expect(LibraryDate.progress(107, 99), isNull);
    },
  );
  testWidgets(
    'search video rows follow client constraints, not monitor width',
    (t) async {
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.binding.setSurfaceSize(const Size(1680, 900));
      for (final width in [1440.0, 1280.0, 800.0, 640.0]) {
        await t.pumpWidget(
          MaterialApp(
            home: Center(
              child: SizedBox(
                width: width,
                child: CustomScrollView(
                  slivers: [
                    WindowsSearchGrid(
                      count: 4,
                      builder: (_, i) => Text('结果 $i'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final a = t.getTopLeft(find.text('结果 0'));
        final b = t.getTopLeft(find.text('结果 1'));
        expect(a.dy == b.dy, width >= 1100);
        expect(t.getTopLeft(find.text('结果 2')).dy, greaterThan(a.dy));
      }
    },
  );
}
