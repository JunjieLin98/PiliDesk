import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:media_kit_video/media_kit_video.dart';

// ignore: camel_case_types
typedef simpleVideo = SimpleVideo;

class SimpleVideo extends StatefulWidget {
  final VideoController controller;
  final double? aspectRatio;
  final FilterQuality filterQuality;

  const SimpleVideo({
    super.key,
    required this.controller,
    this.aspectRatio,
    this.filterQuality = FilterQuality.low,
  });

  @override
  State<SimpleVideo> createState() => SimpleVideoState();
}

class SimpleVideoState extends State<SimpleVideo> {
  late double _devicePixelRatio;
  late bool _visible;
  late Listenable _listenable;
  StreamSubscription<(int, int)>? _subscription;
  int _generation = 0;

  void _bindController() {
    final generation = ++_generation;
    unawaited(_subscription?.cancel());
    final controller = widget.controller;
    _visible =
        controller.player.state.width > 0 && controller.player.state.height > 0;
    _listenable = Listenable.merge([controller.id, controller.rect]);
    _subscription = controller.player.stream.size.listen((value) {
      if (!mounted || generation != _generation) return;
      final visible = value.$1 > 0 && value.$2 > 0;
      if (_visible != visible) {
        setState(() => _visible = visible);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _bindController();
  }

  @override
  void didUpdateWidget(covariant SimpleVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      _bindController();
    }
  }

  @override
  void dispose() {
    _generation++;
    unawaited(_subscription?.cancel());
    _subscription = null;
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return ListenableBuilder(
      listenable: _listenable,
      builder: (context, _) {
        final id = controller.id.value;
        final rect = controller.rect.value;
        if (id == null ||
            rect == null ||
            !_visible ||
            _devicePixelRatio <= 0 ||
            !_devicePixelRatio.isFinite ||
            !rect.width.isFinite ||
            !rect.height.isFinite ||
            rect.width <= 0 ||
            rect.height <= 0) {
          return const SizedBox();
        }
        final aspectRatio = widget.aspectRatio;
        final height = rect.height / _devicePixelRatio;
        final width =
            aspectRatio != null && aspectRatio.isFinite && aspectRatio > 0
            ? height * aspectRatio
            : rect.width / _devicePixelRatio;
        if (!width.isFinite || !height.isFinite || width <= 0 || height <= 0) {
          return const SizedBox();
        }
        return SizedBox(
          width: width,
          height: height,
          child: Texture(
            key: ValueKey((controller, id)),
            textureId: id,
            filterQuality: widget.filterQuality,
          ),
        );
      },
    );
  }
}
