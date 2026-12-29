import 'dart:async';

import 'package:PiliPlus/desktop/windows/playback.dart';
import 'package:PiliPlus/desktop/windows/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
}

void main() {
  testWidgets('modal overlay blocks underlying shell F5 and Ctrl+K', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final search = TextEditingController(text: 'fixture');
    final focus = FocusNode();
    addTearDown(search.dispose);
    addTearDown(focus.dispose);
    var refreshes = 0;
    await tester.pumpWidget(
      MaterialApp(
        builder: FlutterSmartDialog.init(),
        home: WindowsShell(
          selected: 0,
          startCompact: false,
          pages: [(label: '首页', icon: const Icon(Icons.home), onTap: () {})],
          library: const [],
          openSettings: () {},
          search: search,
          searchFocus: focus,
          refresh: () => refreshes++,
          submit: () {},
          account: const SizedBox(width: 84),
          child: const SizedBox.expand(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    focus.requestFocus();
    await tester.pump();
    unawaited(
      SmartDialog.show(
        builder: (_) =>
            const Material(child: SizedBox(width: 100, height: 100)),
      ),
    );
    await tester.pumpAndSettle();
    // Simulate a non-focus-taking overlay while the shell editor is still focused.
    focus.requestFocus();
    await tester.pump();
    search.selection = const TextSelection.collapsed(offset: 3);
    expect(SmartDialog.checkExist(), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    await ctrl(tester, LogicalKeyboardKey.keyK);
    final beforeDismiss = refreshes;
    final selection = search.selection;
    SmartDialog.dismiss();
    await tester.pumpAndSettle();
    expect(beforeDismiss, 0);
    expect(selection, const TextSelection.collapsed(offset: 3));
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    expect(refreshes, 1);
  });

  testWidgets('modal overlay prevents early Ctrl+B toggling playback panel', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: FlutterSmartDialog.init(),
        home: const WindowsPlayback(
          fullScreen: false,
          player: SizedBox.expand(),
          intro: Text('fixture-intro'),
          panel: Text('fixture-panel'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('fixture-panel'), findsOneWidget);
    unawaited(
      SmartDialog.show(
        builder: (_) =>
            const Material(child: SizedBox(width: 100, height: 100)),
      ),
    );
    await tester.pumpAndSettle();
    await ctrl(tester, LogicalKeyboardKey.keyB);
    final beforeDismiss = find.text('fixture-panel').evaluate().length;
    SmartDialog.dismiss();
    await tester.pumpAndSettle();
    expect(beforeDismiss, 1);
    await ctrl(tester, LogicalKeyboardKey.keyB);
    expect(find.text('fixture-panel'), findsNothing);
  });
}
