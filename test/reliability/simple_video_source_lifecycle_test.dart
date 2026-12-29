import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/widgets/simple_video_texture.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart' show VideoController;

class SizeStream extends Fake implements PlayerStream {
  final events = StreamController<(int, int)>.broadcast(sync: true);
  @override
  Stream<(int, int)> get size => events.stream;
}

class SizePlayer extends Fake implements Player {
  SizePlayer(int width, int height) {
    state.width = width;
    state.height = height;
  }
  @override
  final state = PlayerState();
  @override
  final SizeStream stream = SizeStream();
}

class FixtureVideoController extends Fake implements VideoController {
  FixtureVideoController(int texture, int width, int height, {Rect? bounds})
    : player = SizePlayer(width, height),
      id = ValueNotifier<int?>(texture),
      rect = ValueNotifier<Rect?>(
        bounds ?? const Rect.fromLTWH(0, 0, 320, 180),
      );
  @override
  final SizePlayer player;
  @override
  final ValueNotifier<int?> id;
  @override
  final ValueNotifier<Rect?> rect;
  Future<void> close() async {
    await player.stream.events.close();
    id.dispose();
    rect.dispose();
  }
}

Widget view(FixtureVideoController controller) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(devicePixelRatio: 1),
    child: Center(child: SimpleVideo(controller: controller)),
  ),
);

void main() {
  testWidgets(
    'switching to a new texture rebinds stream and hides unavailable frame',
    (tester) async {
      final a = FixtureVideoController(111, 320, 180);
      final b = FixtureVideoController(222, 0, 0);
      addTearDown(a.close);
      addTearDown(b.close);
      await tester.pumpWidget(view(a));
      expect(tester.widget<Texture>(find.byType(Texture)).textureId, 111);
      await tester.pumpWidget(view(b));
      expect(a.player.stream.events.hasListener, isFalse);
      expect(b.player.stream.events.hasListener, isTrue);
      expect(find.byType(Texture), findsNothing);
      b.player.stream.events.add((320, 180));
      await tester.pump();
      expect(tester.widget<Texture>(find.byType(Texture)).textureId, 222);
      a.player.stream.events.add((0, 0));
      await tester.pump();
      expect(tester.widget<Texture>(find.byType(Texture)).textureId, 222);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'zero rectangle cannot publish a texture even with positive video dimensions',
    (tester) async {
      final a = FixtureVideoController(111, 320, 180, bounds: Rect.zero);
      addTearDown(a.close);
      await tester.pumpWidget(view(a));
      expect(find.byType(Texture), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('disposing the widget cancels its current size listener', (
    tester,
  ) async {
    final a = FixtureVideoController(111, 320, 180);
    final b = FixtureVideoController(222, 320, 180);
    addTearDown(a.close);
    addTearDown(b.close);
    await tester.pumpWidget(view(a));
    await tester.pumpWidget(view(b));
    expect(b.player.stream.events.hasListener, isTrue);
    await tester.pumpWidget(const SizedBox());
    expect(a.player.stream.events.hasListener, isFalse);
    expect(b.player.stream.events.hasListener, isFalse);
  });
}
