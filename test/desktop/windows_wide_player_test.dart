import 'package:PiliPlus/desktop/windows/playback.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'wide and short Windows playback keeps contain frame, controls and detail reachable',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final playerKey = GlobalKey();
      final canvasKey = GlobalKey();
      final detailsKey = GlobalKey();
      final panelKey = GlobalKey();
      int presses = 0;
      Widget page(bool full) => MaterialApp(
        home: WindowsPlayback(
          fullScreen: full,
          player: Stack(
            key: playerKey,
            fit: StackFit.expand,
            children: [
              Center(
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: ColoredBox(key: canvasKey, color: Colors.blue),
                ),
              ),
              Align(
                alignment: Alignment.bottomRight,
                child: TextButton(
                  key: const ValueKey('player-control'),
                  onPressed: () => presses++,
                  child: const Text('control'),
                ),
              ),
            ],
          ),
          intro: ListView(
            key: detailsKey,
            children: const [Text('Details'), SizedBox(height: 500)],
          ),
          panel: SizedBox.expand(key: panelKey),
        ),
      );
      for (final size in [
        const Size(1920, 720),
        const Size(2560, 1080),
        const Size(1400, 500),
        const Size(1280, 800),
      ]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(page(false));
        await tester.pump();
        final player = tester.getRect(find.byKey(playerKey));
        final canvas = tester.getRect(find.byKey(canvasKey));
        final detail = tester.getRect(find.byKey(detailsKey));
        expect(player.top, greaterThanOrEqualTo(0));
        expect(player.bottom, lessThanOrEqualTo(size.height));
        expect(canvas.width / canvas.height, closeTo(16 / 9, .001));
        expect(canvas.top, greaterThanOrEqualTo(player.top - .01));
        expect(canvas.bottom, lessThanOrEqualTo(player.bottom + .01));
        expect(detail.height, greaterThan(50));
        expect(detail.bottom, lessThanOrEqualTo(size.height));
        await tester.tap(find.byKey(const ValueKey('player-control')));
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
      expect(presses, 4);
      final old = playerKey.currentContext;
      await tester.pumpWidget(page(true));
      await tester.pump();
      expect(playerKey.currentContext, same(old));
      expect(find.byKey(detailsKey), findsNothing);
      expect(tester.getSize(find.byKey(playerKey)).height, 800);
      expect(tester.takeException(), isNull);
    },
  );
}
