import 'package:PiliPlus/plugin/pl_player/widgets/desktop_header.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Widget buildHeader(VoidCallback? onPanStart) => Directionality(
  textDirection: TextDirection.ltr,
  child: Center(
    child: DesktopHeader(
      onPanStart: onPanStart,
      child: const SizedBox(width: 200, height: 60),
    ),
  ),
);

void main() {
  testWidgets('DesktopHeader starts dragging immediately on first render', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(buildHeader(() => calls++));
    await tester.drag(find.byType(DesktopHeader), const Offset(40, 0));
    await tester.pump();
    expect(calls, 1);
  });
  testWidgets('DesktopHeader disables and replaces callback after render', (
    tester,
  ) async {
    var first = 0, second = 0, third = 0;
    await tester.pumpWidget(buildHeader(() => first++));
    await tester.pumpWidget(buildHeader(null));
    await tester.drag(
      find.byType(DesktopHeader),
      const Offset(40, 0),
      warnIfMissed: false,
    );
    await tester.pump();
    expect(first, 0);
    await tester.pumpWidget(buildHeader(() => second++));
    await tester.drag(find.byType(DesktopHeader), const Offset(40, 0));
    await tester.pump();
    expect(second, 1);
    await tester.pumpWidget(buildHeader(() => third++));
    await tester.drag(find.byType(DesktopHeader), const Offset(40, 0));
    await tester.pump();
    expect(first, 0);
    expect(second, 1);
    expect(third, 1);
  });
}
