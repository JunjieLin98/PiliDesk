import 'package:PiliPlus/desktop/windows/keys.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('IME, editor, dialog, fullscreen, then a single route pop', (
    tester,
  ) async {
    final input = TextEditingController();
    final focus = FocusNode();
    final navigator = GlobalKey<NavigatorState>();
    var full = true;
    var playbackKeys = 0;
    var exits = 0;
    var pops = 0;
    final player = GlobalKey();
    KeyEventResult lateKey(KeyEvent event) => WindowsKeys.afterFocus(
      event,
      () => navigator.currentState!.maybePop(),
    );
    FocusManager.instance
      ..addEarlyKeyEventHandler(WindowsKeys.beforeFocus)
      ..addLateKeyEventHandler(lateKey);
    addTearDown(() {
      FocusManager.instance
        ..removeEarlyKeyEventHandler(WindowsKeys.beforeFocus)
        ..removeLateKeyEventHandler(lateKey);
      input.dispose();
      focus.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const Text('主页')),
    );
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (context) => StatefulBuilder(
          builder: (context, update) => PopScope<void>(
            canPop: !full,
            onPopInvokedWithResult: (didPop, result) {
              if (didPop) {
                pops++;
              } else {
                exits++;
                update(() => full = false);
              }
            },
            child: Material(
              child: Focus(
                autofocus: true,
                onKeyEvent: (node, event) {
                  if (!WindowsKeys.editing &&
                      event is KeyDownEvent &&
                      (event.logicalKey == LogicalKeyboardKey.space ||
                          event.logicalKey == LogicalKeyboardKey.arrowLeft)) {
                    playbackKeys++;
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: Column(
                  children: [
                    SizedBox(key: player, height: 80),
                    TextField(controller: input, focusNode: focus),
                    TextButton(
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => const AlertDialog(title: Text('选项')),
                      ),
                      child: const Text('打开弹窗'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final original = player.currentContext;
    await tester.showKeyboard(find.byType(TextField));
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'pin',
        selection: TextSelection.collapsed(offset: 3),
        composing: TextRange(start: 0, end: 3),
      ),
    );
    await tester.pump();
    expect(WindowsKeys.editing, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    expect(exits, 0);
    tester.testTextInput.enterText('评论');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(playbackKeys, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(focus.hasFocus, isFalse);
    expect(exits, 0);
    await tester.tap(find.text('打开弹窗'));
    await tester.pumpAndSettle();
    expect(find.text('选项'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('选项'), findsNothing);
    expect(exits, 0);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(exits, 1);
    expect(pops, 0);
    expect(player.currentContext, same(original));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(pops, 1);
    expect(find.text('主页'), findsOneWidget);
  });
}
