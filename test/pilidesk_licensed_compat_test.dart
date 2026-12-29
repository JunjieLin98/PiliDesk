import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
// Exercise the exact locked transitive package without adding a runtime dependency.
// ignore: depend_on_referenced_packages
import 'package:octo_image/octo_image.dart';
import 'package:piliplus_share/image_layout/fade_image_layout.dart';
import 'package:piliplus_share/image_layout/image_layout.dart';
import 'package:piliplus_share/resize_image/image.dart';
import 'package:piliplus_share/video_box_constraints.dart';

Future<Uint8List> makePng({Color color = Colors.pink}) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
      .drawRect(const Rect.fromLTWH(0, 0, 256, 256), Paint()..color = color);
  final picture = recorder.endRecording();
  final image = await picture.toImage(256, 256);
  picture.dispose();
  final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
      .asUint8List();
  image.dispose();
  return bytes;
}

Widget frame(Widget child) => MaterialApp(
  home: Scaffold(body: Center(child: child)),
);

void main() {
  test(
    'video metadata participates in equality and ordinary tight dimensions',
    () {
      final a = VideoBoxConstraints.tight(
        const Size(120, 40),
        videoHeight: 100,
        minVideoHeight: 80,
      );
      const b = VideoBoxConstraints.tightFor(
        width: 120,
        height: 40,
        videoHeight: 120,
        minVideoHeight: 80,
      );
      expect(a.biggest, const Size(120, 40));
      expect(a.videoHeight, 100);
      expect(a.minVideoHeight, 80);
      expect(a, isNot(b));
      expect(
        a,
        VideoBoxConstraints.tight(
          const Size(120, 40),
          videoHeight: 100,
          minVideoHeight: 80,
        ),
      );
    },
  );
  testWidgets('gallery progress remains centered and layout constrained', (
    tester,
  ) async {
    const image = Key('content');
    const placeholder = Key('placeholder');
    const progress = Key('progress');
    await tester.pumpWidget(
      frame(
        const SizedBox(
          width: 180,
          height: 100,
          child: ImageLayout(
            image: SizedBox(key: image, width: 60, height: 40),
            placeholder: SizedBox(key: placeholder, width: 30, height: 30),
            progress: SizedBox(key: progress, width: 12, height: 12),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(
      tester.getCenter(find.byKey(progress)),
      tester.getCenter(find.byType(ImageLayout)),
    );
    expect(find.byKey(placeholder), findsOneWidget);
    await tester.pumpWidget(frame(const ImageLayout()));
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'caller-owned fade reaches final image and is not restarted by rebuild',
    (tester) async {
      final controller = AnimationController(
        vsync: tester,
        duration: const Duration(milliseconds: 120),
      );
      addTearDown(controller.dispose);
      const image = Key('image');
      const placeholder = Key('placeholder');
      Widget make() => frame(
        SizedBox(
          width: 100,
          height: 80,
          child: FadeImageLayout(
            controller: controller,
            image: const ColoredBox(key: image, color: Colors.pink),
            placeholder: const ColoredBox(key: placeholder, color: Colors.grey),
          ),
        ),
      );
      await tester.pumpWidget(make());
      await tester.pump();
      await tester.pumpAndSettle();
      expect(controller.value, closeTo(1, 0.001));
      expect(find.byKey(image), findsOneWidget);
      await tester.pumpWidget(make());
      await tester.pump();
      expect(controller.value, closeTo(1, 0.001));
      await tester.pumpWidget(frame(const SizedBox.shrink()));
      controller.value = 0.5;
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'direct and Octo image actually decode in tight and loose layouts',
    (tester) async {
      final bytes = await tester.runAsync(makePng);
      final provider = MemoryImage(bytes!);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final child in [
        ResizedImage(image: provider, width: 32, height: 32),
        OctoImage(
          image: provider,
          width: 32,
          height: 32,
          fadeInDuration: Duration.zero,
        ),
        OctoImage(image: provider, fadeInDuration: Duration.zero),
      ]) {
        await tester.pumpWidget(frame(child));
        for (var i = 0; i < 12; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 40));
        }
        final images = tester
            .widgetList<RawImage>(find.byType(RawImage))
            .where((w) => w.image != null);
        expect(
          images,
          isNotEmpty,
          reason: '${child.runtimeType} must display a decoded frame',
        );
        if (child.width == 32) {
          expect(
            images.first.image!.width,
            lessThan(256),
            reason: 'tight thumbnail reduces decode memory',
          );
        }
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(frame(const SizedBox.shrink()));
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Octo updates provider, dimensions and DPR without a stale or missing frame',
    (tester) async {
      final first = MemoryImage((await tester.runAsync(makePng))!);
      final second = MemoryImage(
        (await tester.runAsync(() => makePng(color: Colors.blue)))!,
      );
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      Future<void> pumpDecoded() async {
        for (var i = 0; i < 14; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 40));
        }
      }

      ui.Image currentImage() {
        return tester
            .widgetList<RawImage>(find.byType(RawImage))
            .firstWhere((w) => w.image != null)
            .image!;
      }

      Widget card(ImageProvider provider, double size) => frame(
        SizedBox(
          width: size,
          height: size,
          child: OctoImage(
            image: provider,
            width: size,
            height: size,
            fadeInDuration: Duration.zero,
          ),
        ),
      );
      await tester.pumpWidget(card(first, 32));
      await pumpDecoded();
      final width1 = currentImage().width;
      expect(width1, lessThan(256));
      tester.view.devicePixelRatio = 2;
      await tester.pumpWidget(card(first, 96));
      await pumpDecoded();
      expect(currentImage().width, greaterThan(width1));
      await tester.pumpWidget(card(second, 96));
      await pumpDecoded();
      final pixel = await tester.runAsync(
        () => currentImage().toByteData(format: ui.ImageByteFormat.rawRgba),
      );
      expect(pixel, isNotNull);
      expect(
        pixel!.getUint8(2),
        greaterThan(pixel.getUint8(0)),
        reason: 'the replacement blue frame must win',
      );
      await tester.pumpWidget(frame(const SizedBox.shrink()));
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Octo with unconstrained dimensions displays a complete frame and can be removed',
    (tester) async {
      final provider = MemoryImage((await tester.runAsync(makePng))!);
      await tester.pumpWidget(
        frame(
          UnconstrainedBox(
            child: OctoImage(image: provider, fadeInDuration: Duration.zero),
          ),
        ),
      );
      for (var i = 0; i < 14; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(
        tester
            .widgetList<RawImage>(find.byType(RawImage))
            .any((w) => w.image != null),
        isTrue,
      );
      await tester.pumpWidget(frame(const SizedBox.shrink()));
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );
}
