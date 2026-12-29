import 'dart:async';
import 'dart:ui' as ui;

import 'package:PiliPlus/common/widgets/cropped_image.dart';
import 'package:PiliPlus/plugin/pl_player/view/view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

ui.Image image(int width, int height) {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(const ui.Color(0xffff0000), ui.BlendMode.src);
  final pic = recorder.endRecording();
  final img = pic.toImageSync(width, height);
  pic.dispose();
  return img;
}

Widget preview(
  Map<String, ui.Image?> cache, {
  int x = 0,
  int y = 0,
  double width = 20,
  double tileHeight = 10,
  double height = 40,
  String url = 'fixture',
  int cols = 10,
  int rows = 10,
  Future<ui.Image?> Function(String url)? loader,
}) => MaterialApp(
  home: Scaffold(
    body: Center(
      child: VideoShotImage(
        imageCache: cache,
        url: url,
        x: x,
        y: y,
        imgXSize: width,
        imgYSize: tileHeight,
        imgXLen: cols,
        imgYLen: rows,
        imageLoader: loader,
        height: height,
        onSetSize: (_, _) {},
        isMounted: () => true,
      ),
    ),
  ),
);

void main() {
  testWidgets('geometry updates for a changed display height', (tester) async {
    final img = image(100, 100);
    final cache = <String, ui.Image?>{'fixture': img};
    addTearDown(img.dispose);
    await tester.pumpWidget(preview(cache));
    expect(
      tester.widget<CroppedImage>(find.byType(CroppedImage)).size.height,
      40,
    );
    await tester.pumpWidget(preview(cache, height: 65));
    expect(
      tester.widget<CroppedImage>(find.byType(CroppedImage)).size.height,
      65,
    );
  });
  testWidgets(
    'malformed zero tile height never builds invalid render geometry',
    (tester) async {
      final img = image(100, 100);
      addTearDown(img.dispose);
      await tester.pumpWidget(preview({'fixture': img}, tileHeight: 0));
      expect(find.byType(CroppedImage), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('out-of-bounds tile must not sample outside the sprite', (
    tester,
  ) async {
    final img = image(100, 100);
    addTearDown(img.dispose);
    await tester.pumpWidget(preview({'fixture': img}, x: 5, y: 0));
    expect(find.byType(CroppedImage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('non-square sprite infers actual column and row dimensions', (
    tester,
  ) async {
    final img = image(100, 100);
    addTearDown(img.dispose);
    await tester.pumpWidget(
      preview(
        {'fixture': img},
        width: 0,
        tileHeight: 0,
        cols: 5,
        rows: 10,
        x: 4,
        y: 9,
      ),
    );
    final cropped = tester.widget<CroppedImage>(find.byType(CroppedImage));
    expect(cropped.srcRect, const Rect.fromLTWH(80, 90, 20, 10));
  });

  testWidgets(
    'late old URL decode is disposed and cannot replace current sprite',
    (tester) async {
      final old = image(100, 100);
      final current = image(100, 100);
      final requests = <String, Completer<ui.Image?>>{
        'old': Completer<ui.Image?>(),
        'new': Completer<ui.Image?>(),
      };
      final cache = <String, ui.Image?>{};
      Future<ui.Image?> loader(String url) => requests[url]!.future;
      await tester.pumpWidget(preview(cache, url: 'old', loader: loader));
      await tester.pumpWidget(preview(cache, url: 'new', loader: loader));
      requests['new']!.complete(current);
      await tester.pump();
      requests['old']!.complete(old);
      await tester.pump();
      expect(old.debugDisposed, isTrue);
      expect(cache['old'], isNull);
      expect(cache['new'], same(current));
      expect(
        tester.widget<CroppedImage>(find.byType(CroppedImage)).image,
        same(current),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      expect(
        current.debugDisposed,
        isFalse,
        reason: 'parent cache owns the accepted image',
      );
      current.dispose();
    },
  );

  testWidgets('unmounted pending decode is released instead of cached', (
    tester,
  ) async {
    final lateImage = image(100, 100);
    final pending = Completer<ui.Image?>();
    final cache = <String, ui.Image?>{};
    await tester.pumpWidget(preview(cache, loader: (_) => pending.future));
    await tester.pumpWidget(const SizedBox.shrink());
    pending.complete(lateImage);
    await tester.pump();
    expect(lateImage.debugDisposed, isTrue);
    expect(cache, isEmpty);
  });
}
