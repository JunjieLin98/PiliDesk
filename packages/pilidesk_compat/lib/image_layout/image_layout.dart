import 'package:flutter/widgets.dart';

// Callback contracts used by PiliDesk's image viewer.
typedef PImagePlaceholderBuilder = Widget? Function(
  BuildContext context,
  int? frame,
  bool wasSynchronouslyLoaded,
);
typedef PImageProgressBuilder = Widget? Function(
  BuildContext context,
  ImageChunkEvent? progress,
);

/// 组合显示图片、占位视图以及居中进度指示器的布局组件。
///
/// 绘制与命中层级由底到顶依次为：[image] -> [placeholder] -> [progress]。
/// - 当三者均为 `null` 时安全收缩为 [SizedBox.shrink]。
/// - 在松约束或无界约束下保留 [image] / [placeholder] 的自然尺寸，避免撑爆或崩溃。
/// - 使用稳定槽位键保证 [placeholder]/[progress] 移除时不会重建 [image] 状态。
class ImageLayout extends StatelessWidget {
  const ImageLayout({
    super.key,
    this.image,
    this.placeholder,
    this.progress,
  });

  final Widget? image;
  final Widget? placeholder;
  final Widget? progress;

  static const ValueKey<String> _imageSlotKey = ValueKey<String>(
    'piliplus_share.image_layout.image',
  );
  static const ValueKey<String> _placeholderSlotKey = ValueKey<String>(
    'piliplus_share.image_layout.placeholder',
  );
  static const ValueKey<String> _progressSlotKey = ValueKey<String>(
    'piliplus_share.image_layout.progress',
  );

  @override
  Widget build(BuildContext context) {
    if (image == null && placeholder == null && progress == null) {
      return const SizedBox.shrink();
    }

    return Stack(
      alignment: Alignment.center,
      fit: StackFit.passthrough,
      children: <Widget>[
        if (image != null)
          KeyedSubtree(
            key: _imageSlotKey,
            child: image!,
          ),
        if (placeholder != null)
          KeyedSubtree(
            key: _placeholderSlotKey,
            child: placeholder!,
          ),
        if (progress != null)
          Align(
            key: _progressSlotKey,
            alignment: Alignment.center,
            widthFactor: 1.0,
            heightFactor: 1.0,
            child: progress,
          ),
      ],
    );
  }
}
