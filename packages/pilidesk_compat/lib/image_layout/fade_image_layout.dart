import 'package:flutter/widgets.dart';

/// 在占位组件与目标图片之间执行淡入淡出过渡的布局组件。
///
/// [controller] 由调用方持有与释放，本组件不会调用 `controller.dispose()`。
/// - 仅存在 [placeholder] 时直接显示 [placeholder]。
/// - 存在 [image] 且无 [controller] 或无 [placeholder] 时直接显示 [image]。
/// - 三者同时存在时，每次从占位切换到图片仅触发一次 `0 -> 1` 过渡；
///   普通重建不重复启动；过渡完成后移除占位，避免其参与绘制、命中或语义树。
class FadeImageLayout extends StatefulWidget {
  const FadeImageLayout({
    super.key,
    this.image,
    this.placeholder,
    this.controller,
  });

  final Widget? image;
  final Widget? placeholder;
  final AnimationController? controller;

  @override
  State<FadeImageLayout> createState() => _FadeImageLayoutState();
}

class _FadeImageLayoutState extends State<FadeImageLayout> {
  static const ValueKey<String> _placeholderSlotKey = ValueKey<String>(
    'piliplus_share.fade_image_layout.placeholder',
  );
  static const ValueKey<String> _imageSlotKey = ValueKey<String>(
    'piliplus_share.fade_image_layout.image',
  );

  bool _pendingResetToStart = false;
  int _transitionToken = 0;

  bool get _hasCrossfadeInputs =>
      widget.image != null &&
      widget.placeholder != null &&
      widget.controller != null;

  bool _isInstant(AnimationController controller) {
    return controller.duration == null || controller.duration == Duration.zero;
  }

  @override
  void initState() {
    super.initState();
    if (_hasCrossfadeInputs) {
      final AnimationController controller = widget.controller!;
      if (_isInstant(controller)) {
        if (!controller.isCompleted) {
          _scheduleTransition(resetToStart: false);
        }
      } else if (!controller.isCompleted && !controller.isAnimating) {
        _scheduleTransition(resetToStart: false);
      }
    }
  }

  @override
  void didUpdateWidget(covariant FadeImageLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_hasCrossfadeInputs) {
      _cancelPendingTransition();
      return;
    }

    final AnimationController controller = widget.controller!;
    final bool imageJustAppeared =
        oldWidget.image == null && widget.image != null;
    final bool placeholderJustAppeared =
        oldWidget.placeholder == null && widget.placeholder != null;
    final bool controllerChanged = oldWidget.controller != widget.controller;

    if (imageJustAppeared) {
      _scheduleTransition(resetToStart: true);
    } else if (controllerChanged || placeholderJustAppeared) {
      if (_isInstant(controller)) {
        if (!controller.isCompleted) {
          _scheduleTransition(resetToStart: false);
        }
      } else if (!controller.isCompleted && !controller.isAnimating) {
        _scheduleTransition(resetToStart: false);
      }
    }
  }

  @override
  void dispose() {
    _cancelPendingTransition();
    super.dispose();
  }

  void _cancelPendingTransition() {
    _transitionToken += 1;
    _pendingResetToStart = false;
  }

  void _scheduleTransition({required bool resetToStart}) {
    final AnimationController? controller = widget.controller;
    if (controller == null) {
      return;
    }
    final bool instant = _isInstant(controller);
    _transitionToken += 1;
    final int scheduledToken = _transitionToken;
    _pendingResetToStart = resetToStart && !instant;

    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (!mounted || scheduledToken != _transitionToken) {
        return;
      }
      _pendingResetToStart = false;
      final AnimationController? activeController = widget.controller;
      if (!_hasCrossfadeInputs || activeController == null) {
        return;
      }

      if (activeController.duration == null) {
        if (activeController.value != activeController.upperBound) {
          activeController.value = activeController.upperBound;
        }
        return;
      }

      if (activeController.duration == Duration.zero) {
        if (!activeController.isCompleted) {
          activeController.forward(from: activeController.lowerBound);
        }
        return;
      }

      if (resetToStart) {
        activeController.forward(from: activeController.lowerBound);
      } else if (!activeController.isCompleted &&
          !activeController.isAnimating) {
        activeController.forward();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final Widget? image = widget.image;
    final Widget? placeholder = widget.placeholder;
    final AnimationController? controller = widget.controller;

    if (image == null && placeholder == null) {
      return const SizedBox.shrink();
    }
    if (image == null) {
      return placeholder!;
    }
    if (placeholder == null || controller == null || _isInstant(controller)) {
      return image;
    }

    return AnimatedBuilder(
      animation: controller,
      child: image,
      builder: (BuildContext context, Widget? imageChild) {
        final double progress = _pendingResetToStart
            ? 0.0
            : controller.value.clamp(0.0, 1.0);
        final bool showPlaceholder =
            _pendingResetToStart || (!controller.isCompleted && progress < 1.0);

        return Stack(
          alignment: Alignment.center,
          fit: StackFit.passthrough,
          children: <Widget>[
            if (showPlaceholder)
              IgnorePointer(
                key: _placeholderSlotKey,
                ignoring: progress > 0.0,
                child: Opacity(
                  opacity: 1.0 - progress,
                  child: placeholder,
                ),
              ),
            IgnorePointer(
              key: _imageSlotKey,
              ignoring: showPlaceholder && progress == 0.0,
              child: Opacity(
                opacity: progress,
                child: imageChild,
              ),
            ),
          ],
        );
      },
    );
  }
}
