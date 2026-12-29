import 'package:material_ui/material_ui.dart';

/// Owns the short transform-to-identity animation for a player's video surface.
class PlayerTransformReset {
  PlayerTransformReset(this.vsync, this.transform);

  final TickerProvider vsync;
  final TransformationController transform;
  AnimationController? _active;
  bool _disposed = false;

  Future<void> reset() async {
    if (_disposed) return;
    cancel();
    final controller = AnimationController(
      vsync: vsync,
      duration: const Duration(milliseconds: 255),
    );
    _active = controller;
    final animation = controller.drive(
      Matrix4Tween(
        begin: Matrix4.copy(transform.value),
        end: Matrix4.identity(),
      ).chain(CurveTween(curve: Curves.easeOut)),
    );
    controller.addListener(() {
      if (identical(_active, controller)) transform.value = animation.value;
    });
    try {
      await controller.forward(from: 0).orCancel;
    } on TickerCanceled {
      // A new gesture/reset or widget disposal supersedes the old animation.
    } finally {
      if (identical(_active, controller)) {
        _active = null;
        controller.dispose();
      }
    }
  }

  void cancel() {
    final controller = _active;
    _active = null;
    controller?.dispose();
  }

  void dispose() {
    _disposed = true;
    cancel();
  }
}
