import 'package:flutter/widgets.dart';

/// 物理像素分桶上限，防止超大约束导致解码内存膨胀。
const int kMaxResizedImageCacheDimension = 4096;

/// 读取当前上下文的有效设备像素比，缺失 [MediaQuery] / [View] 时安全回退为 `1.0`。
double resolveResizedImageDevicePixelRatio(BuildContext context) {
  final double? dpr =
      MediaQuery.maybeDevicePixelRatioOf(context) ??
      View.maybeOf(context)?.devicePixelRatio;
  if (dpr == null || !dpr.isFinite || dpr <= 0.0) {
    return 1.0;
  }
  return dpr;
}

/// 结合显式逻辑尺寸与布局约束计算有限且为正的逻辑目标尺寸。
/// 若无法确定有限正尺寸，则返回 `null`。
double? resolveResizedImageLogicalDimension(
  double? explicit,
  double minConstraint,
  double maxConstraint,
) {
  final double low = minConstraint.isFinite && minConstraint >= 0.0
      ? minConstraint
      : 0.0;
  final double high = maxConstraint.isNaN
      ? double.infinity
      : (maxConstraint < low ? low : maxConstraint);

  final double candidate;
  if (explicit != null && !explicit.isNaN) {
    candidate = explicit.clamp(low, high);
  } else {
    candidate = high;
  }

  if (!candidate.isFinite || candidate <= 0.0) {
    return null;
  }
  return candidate;
}

/// 将逻辑像素与 DPR 换算后的物理像素向上分桶并限制上限，
/// 避免微小尺寸抖动造成重复解码，同时保持足够清晰度。
int? bucketResizedImagePhysicalPixels(
  double? logicalPixels,
  double devicePixelRatio, {
  int maxDimension = kMaxResizedImageCacheDimension,
}) {
  if (logicalPixels == null ||
      !logicalPixels.isFinite ||
      logicalPixels <= 0.0) {
    return null;
  }
  final double effectiveDpr =
      (devicePixelRatio.isFinite && devicePixelRatio > 0.0)
      ? devicePixelRatio
      : 1.0;
  final double physical = logicalPixels * effectiveDpr;
  if (!physical.isFinite || physical <= 0.0) {
    return null;
  }
  if (physical >= maxDimension) {
    return maxDimension;
  }

  final int ceilPx = physical.ceil();
  final int step;
  if (ceilPx <= 128) {
    step = 32;
  } else if (ceilPx <= 1024) {
    step = 64;
  } else {
    step = 128;
  }
  final int bucketed = ((ceilPx + step - 1) ~/ step) * step;
  return bucketed.clamp(1, maxDimension);
}

/// 不可变的单轴缩放请求规格，用于去重与缓存 [ImageProvider] 实例。
@immutable
final class ResizedImageSpec {
  const ResizedImageSpec({
    required this.baseImage,
    required this.cacheWidth,
    required this.cacheHeight,
  }) : assert(
         cacheWidth == null || cacheHeight == null,
         'Only a single cache dimension may be set to preserve aspect ratio.',
       );

  factory ResizedImageSpec.compute({
    required ImageProvider<Object> baseImage,
    required double? logicalWidth,
    required double? logicalHeight,
    required double devicePixelRatio,
    required bool isCacheWidth,
  }) {
    if (baseImage is ResizeImage) {
      return ResizedImageSpec(
        baseImage: baseImage,
        cacheWidth: null,
        cacheHeight: null,
      );
    }

    int? cacheWidth;
    int? cacheHeight;
    if (isCacheWidth) {
      cacheWidth = bucketResizedImagePhysicalPixels(
        logicalWidth,
        devicePixelRatio,
      );
      if (cacheWidth == null) {
        cacheHeight = bucketResizedImagePhysicalPixels(
          logicalHeight,
          devicePixelRatio,
        );
      }
    } else {
      cacheHeight = bucketResizedImagePhysicalPixels(
        logicalHeight,
        devicePixelRatio,
      );
      if (cacheHeight == null) {
        cacheWidth = bucketResizedImagePhysicalPixels(
          logicalWidth,
          devicePixelRatio,
        );
      }
    }

    return ResizedImageSpec(
      baseImage: baseImage,
      cacheWidth: cacheWidth,
      cacheHeight: cacheHeight,
    );
  }

  final ImageProvider<Object> baseImage;
  final int? cacheWidth;
  final int? cacheHeight;

  /// 构建最终用于解码的 [ImageProvider]：
  /// - 仅传单一有限维度以保持原始宽高比；
  /// - 设置 `allowUpscaling: false` 禁止放大；
  /// - 维度未知或已是 [ResizeImage] 时直接返回原始 provider。
  ImageProvider<Object> buildProvider() {
    if (baseImage is ResizeImage) {
      return baseImage;
    }
    final int? width = (cacheWidth != null && cacheWidth! > 0)
        ? cacheWidth
        : null;
    final int? height =
        (width == null && cacheHeight != null && cacheHeight! > 0)
        ? cacheHeight
        : null;
    if (width == null && height == null) {
      return baseImage;
    }
    return ResizeImage(
      baseImage,
      width: width,
      height: height,
      allowUpscaling: false,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ResizedImageSpec &&
            other.baseImage == baseImage &&
            other.cacheWidth == cacheWidth &&
            other.cacheHeight == cacheHeight);
  }

  @override
  int get hashCode => Object.hash(baseImage, cacheWidth, cacheHeight);
}

/// 按当前布局约束与 DPR 自动按需降采样解码的图片组件。
///
/// 允许被外部组件（例如 `OctoImage`）继承并覆写 [createState]。
class ResizedImage extends StatefulWidget {
  const ResizedImage({
    super.key,
    required this.image,
    this.semanticLabel,
    this.excludeFromSemantics = false,
    this.width,
    this.height,
    this.color,
    this.opacity,
    this.colorBlendMode,
    this.fit,
    this.alignment = Alignment.center,
    this.repeat = ImageRepeat.noRepeat,
    this.centerSlice,
    this.matchTextDirection = false,
    this.gaplessPlayback = false,
    this.isAntiAlias = false,
    this.filterQuality = FilterQuality.medium,
    this.errorBuilder,
    this.isCacheWidth = true,
  });

  ResizedImage.asset(
    String name, {
    super.key,
    AssetBundle? bundle,
    this.errorBuilder,
    this.semanticLabel,
    this.excludeFromSemantics = false,
    double? scale,
    this.width,
    this.height,
    this.color,
    this.opacity,
    this.colorBlendMode,
    this.fit,
    this.alignment = Alignment.center,
    this.repeat = ImageRepeat.noRepeat,
    this.centerSlice,
    this.matchTextDirection = false,
    this.gaplessPlayback = false,
    this.isAntiAlias = false,
    String? package,
    this.filterQuality = FilterQuality.medium,
    int? cacheWidth,
    int? cacheHeight,
    this.isCacheWidth = true,
  }) : image = ResizeImage.resizeIfNeeded(
         cacheWidth,
         cacheHeight,
         scale != null
             ? ExactAssetImage(
                 name,
                 bundle: bundle,
                 scale: scale,
                 package: package,
               )
             : AssetImage(
                 name,
                 bundle: bundle,
                 package: package,
               ),
       );

  final ImageProvider<Object> image;
  final String? semanticLabel;
  final bool excludeFromSemantics;
  final double? width;
  final double? height;
  final Color? color;
  final Animation<double>? opacity;
  final BlendMode? colorBlendMode;
  final BoxFit? fit;
  final AlignmentGeometry alignment;
  final ImageRepeat repeat;
  final Rect? centerSlice;
  final bool matchTextDirection;
  final bool gaplessPlayback;
  final bool isAntiAlias;
  final FilterQuality filterQuality;
  final ImageErrorWidgetBuilder? errorBuilder;
  final bool isCacheWidth;

  @override
  State<ResizedImage> createState() => _ResizedImageState();
}

class _ResizedImageState extends State<ResizedImage> {
  ResizedImageSpec? _cachedSpec;
  ImageProvider<Object>? _cachedProvider;

  @override
  Widget build(BuildContext context) {
    final double dpr = resolveResizedImageDevicePixelRatio(context);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double? logicalWidth = resolveResizedImageLogicalDimension(
          widget.width,
          constraints.minWidth,
          constraints.maxWidth,
        );
        final double? logicalHeight = resolveResizedImageLogicalDimension(
          widget.height,
          constraints.minHeight,
          constraints.maxHeight,
        );
        final ResizedImageSpec spec = ResizedImageSpec.compute(
          baseImage: widget.image,
          logicalWidth: logicalWidth,
          logicalHeight: logicalHeight,
          devicePixelRatio: dpr,
          isCacheWidth: widget.isCacheWidth,
        );
        if (_cachedSpec != spec || _cachedProvider == null) {
          _cachedSpec = spec;
          _cachedProvider = spec.buildProvider();
        }

        return Image(
          image: _cachedProvider!,
          semanticLabel: widget.semanticLabel,
          excludeFromSemantics: widget.excludeFromSemantics,
          width: widget.width,
          height: widget.height,
          color: widget.color,
          opacity: widget.opacity,
          colorBlendMode: widget.colorBlendMode,
          fit: widget.fit,
          alignment: widget.alignment,
          repeat: widget.repeat,
          centerSlice: widget.centerSlice,
          matchTextDirection: widget.matchTextDirection,
          gaplessPlayback: widget.gaplessPlayback,
          isAntiAlias: widget.isAntiAlias,
          filterQuality: widget.filterQuality,
          errorBuilder: widget.errorBuilder,
        );
      },
    );
  }
}
