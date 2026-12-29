import 'dart:async';

import 'package:PiliPlus/common/widgets/keep_alive_wrapper.dart';
import 'package:PiliPlus/desktop/windows/refresh.dart';
import 'package:PiliPlus/desktop/windows/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const f5 = LogicalKeyboardKey.f5;
const refreshTip = '刷新 (F5)';

WindowsShell secondary(VoidCallback? refresh, Widget child) {
  final search = TextEditingController();
  final focus = FocusNode();
  addTearDown(search.dispose);
  addTearDown(focus.dispose);
  return WindowsShell(
    pages: [(label: '首页', icon: const Icon(Icons.home), onTap: () {})],
    selected: -1,
    library: const [],
    openSettings: () {},
    search: search,
    searchFocus: focus,
    submit: () {},
    refresh: refresh,
    account: const SizedBox(width: 86),
    startCompact: false,
    child: child,
  );
}

void main() {
  testWidgets('secondary F5 does not hijack either editor or composition', (
    tester,
  ) async {
    var count = 0;
    await tester.pumpWidget(
      MaterialApp(home: secondary(() => count++, const TextField())),
    );
    await tester.pumpAndSettle();
    for (final field in [
      find.byType(TextField).last,
      find.byType(TextField).first,
    ]) {
      await tester.enterText(field, 'draft');
      expect(await tester.sendKeyEvent(f5), isFalse);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'wo',
          composing: TextRange(start: 0, end: 2),
        ),
      );
      await tester.pump();
      expect(await tester.sendKeyEvent(f5), isFalse);
      expect(count, 0);
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pumpAndSettle();
    }
    await tester.sendKeyEvent(f5);
    expect(count, 1);
  });

  testWidgets('holding F5 refreshes once per press', (tester) async {
    var count = 0;
    await tester.pumpWidget(
      MaterialApp(home: secondary(() => count++, const SizedBox())),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(f5);
    await tester.sendKeyRepeatEvent(f5);
    await tester.sendKeyUpEvent(f5);
    expect(count, 1);
  });

  testWidgets(
    'F5 and toolbar target only the settled nested category, even with keep-alives',
    (tester) async {
      final outer = TabController(length: 2, vsync: tester);
      final inner = TabController(length: 2, vsync: tester, initialIndex: 1);
      addTearDown(outer.dispose);
      addTearDown(inner.dispose);
      final calls = <String>[];
      final command = WindowsRefreshCommand();
      Widget leaf(String name) => KeepAliveWrapper(
        child: WindowsRefreshTarget(
          onRefresh: () async {
            calls.add(name);
          },
          child: Text(name),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: secondary(
            command.run,
            WindowsRefreshScope(
              command: command,
              child: Builder(
                builder: (context) => TabBarView(
                  controller: outer,
                  children: WindowsRefreshScope.tabs(context, outer, [
                    leaf('video'),
                    Builder(
                      builder: (context) => TabBarView(
                        controller: inner,
                        children: WindowsRefreshScope.tabs(context, inner, [
                          leaf('private'),
                          leaf('public'),
                        ]),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(f5);
      outer.animateTo(1);
      await tester.pump();
      await tester.sendKeyEvent(f5);
      await tester.pumpAndSettle();
      expect(find.text('video', skipOffstage: false), findsOneWidget);
      await tester.tap(find.byTooltip(refreshTip));
      await tester.pumpAndSettle();
      inner.animateTo(0);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(f5);
      inner.offset = 0.3;
      await tester.sendKeyEvent(f5);
      inner.offset = 0;
      outer.animateTo(0);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(f5);
      expect(calls, ['video', 'public', 'private', 'video']);
    },
  );

  testWidgets(
    'a covered or detached route cannot refresh and pending requests coalesce',
    (tester) async {
      final nav = GlobalKey<NavigatorState>();
      final command = WindowsRefreshCommand();
      final pending = Completer<void>();
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(navigatorKey: nav, home: const SizedBox()),
      );
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => secondary(
            command.run,
            WindowsRefreshScope(
              command: command,
              child: WindowsRefreshTarget(
                onRefresh: () {
                  calls++;
                  return pending.future;
                },
                child: const Text('page'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      showDialog<void>(
        context: tester.element(find.text('page')),
        builder: (_) => const Dialog(child: Text('cover')),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(f5);
      await command.run();
      expect(calls, 0);
      nav.currentState!.pop();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(f5);
      await tester.tap(find.byTooltip(refreshTip));
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(calls, 1);
      nav.currentState!.pop();
      await tester.pumpAndSettle();
      pending.complete();
      await tester.pumpAndSettle();
      await command.run();
      expect(calls, 1);
    },
  );

  testWidgets(
    'guest and signed-in routes have one back action across Snap widths',
    (tester) async {
      final nav = GlobalKey<NavigatorState>();
      final signedIn = ValueNotifier<bool>(false);
      addTearDown(signedIn.dispose);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        MaterialApp(navigatorKey: nav, home: const SizedBox()),
      );
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => secondary(
            null,
            ValueListenableBuilder(
              valueListenable: signedIn,
              builder: (context, value, _) => WindowsAccountGate(
                signedIn: value,
                section: '观看记录',
                showBack: true,
                onLogin: () {},
                child: Scaffold(appBar: AppBar(title: const Text('观看记录'))),
              ),
            ),
          ),
        ),
      );
      for (final width in [640.0, 1280.0]) {
        tester.view.physicalSize = Size(width * 2, 1080);
        for (final user in [false, true]) {
          signedIn.value = user;
          await tester.pumpAndSettle();
          expect(find.byType(BackButton), findsOneWidget);
          expect(find.byTooltip(refreshTip), findsNothing);
          expect(tester.takeException(), isNull);
        }
      }
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(nav.currentState!.canPop(), isFalse);
    },
  );
}
