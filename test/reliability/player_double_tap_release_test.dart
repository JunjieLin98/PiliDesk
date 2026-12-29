import 'package:PiliPlus/common/widgets/gesture/immediate_tap_gesture_recognizer.dart';
import 'package:PiliPlus/common/widgets/gesture/player_double_tap_recognizer.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class Probe extends StatefulWidget {
  const Probe({super.key, required this.log, required this.desktop});
  final List<String> log;
  final bool desktop;
  @override
  State<Probe> createState() => _ProbeState();
}

class _ProbeState extends State<Probe> {
  late final ImmediateTapGestureRecognizer tap = ImmediateTapGestureRecognizer(
    onTapUp: (_) => widget.log.add('single'),
  );
  late final DoubleTapGestureRecognizer doubleTap =
      createPlayerDoubleTapRecognizer(
        isDesktop: widget.desktop,
        onDoubleTapDown: (d) => widget.log.add(
          widget.desktop && d.kind == PointerDeviceKind.mouse
              ? 'fullscreen'
              : 'mobile',
        ),
      );
  late final LongPressGestureRecognizer longPress =
      LongPressGestureRecognizer(duration: const Duration(milliseconds: 300))
        ..onLongPressStart = ((_) => widget.log.add('long-start'))
        ..onLongPressEnd = ((_) => widget.log.add('long-end'));
  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        height: 200,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) {
            tap.addPointer(e);
            doubleTap.addPointer(e);
            longPress.addPointer(e);
          },
          child: const SizedBox.expand(),
        ),
      ),
    ),
  );
  @override
  void dispose() {
    tap.dispose();
    longPress.dispose();
    doubleTap.dispose();
    super.dispose();
  }
}

const pos = Offset(200, 100);
const between = Duration(milliseconds: 60);
const reset = Duration(milliseconds: 400);
Future<TestGesture> second(
  WidgetTester t, {
  PointerDeviceKind kind = PointerDeviceKind.mouse,
}) async {
  final a = await t.startGesture(pos, kind: kind);
  await a.up();
  await t.pump(between);
  return t.startGesture(pos, kind: kind);
}

void main() {
  testWidgets(
    'desktop mouse double fires once on release and not on second down',
    (t) async {
      final log = <String>[];
      await t.pumpWidget(Probe(log: log, desktop: true));
      final b = await second(t);
      await t.pump();
      expect(log.where((x) => x == 'fullscreen'), isEmpty);
      await b.up();
      await t.pump();
      expect(log, ['fullscreen']);
      await t.pump(reset);
    },
  );
  testWidgets(
    'second mouse cancellation never triggers fullscreen, next double works',
    (t) async {
      final log = <String>[];
      await t.pumpWidget(Probe(log: log, desktop: true));
      final b = await second(t);
      await b.cancel();
      await t.pump(reset);
      expect(log.where((x) => x == 'fullscreen'), isEmpty);
      log.clear();
      final c = await second(t);
      await c.up();
      await t.pump(reset);
      expect(log.where((x) => x == 'fullscreen').length, 1);
    },
  );
  testWidgets('desktop mouse second drag cancels fullscreen', (t) async {
    final log = <String>[];
    await t.pumpWidget(Probe(log: log, desktop: true));
    final b = await second(t);
    await b.moveBy(const Offset(0, 70));
    await b.up();
    await t.pump(reset);
    expect(log.where((x) => x == 'fullscreen'), isEmpty);
  });
  testWidgets('ordinary single click stays single', (t) async {
    final log = <String>[];
    await t.pumpWidget(Probe(log: log, desktop: true));
    final a = await t.startGesture(pos, kind: PointerDeviceKind.mouse);
    await a.up();
    await t.pump(reset);
    expect(log, ['single']);
  });
  testWidgets('legitimate long press starts and ends, no fullscreen', (
    t,
  ) async {
    final log = <String>[];
    await t.pumpWidget(Probe(log: log, desktop: true));
    final a = await t.startGesture(pos, kind: PointerDeviceKind.mouse);
    await t.pump(const Duration(milliseconds: 350));
    expect(log, ['long-start']);
    await a.up();
    await t.pump(reset);
    expect(log, ['long-start', 'long-end']);
  });
  for (final desktop in [false, true]) {
    testWidgets('mobile/touch down semantics preserved desktop=$desktop', (
      t,
    ) async {
      final log = <String>[];
      await t.pumpWidget(Probe(log: log, desktop: desktop));
      final b = await second(t, kind: PointerDeviceKind.touch);
      await t.pump();
      expect(log, ['mobile']);
      await b.up();
      await t.pump(reset);
      expect(log, ['mobile']);
    });
  }
}
