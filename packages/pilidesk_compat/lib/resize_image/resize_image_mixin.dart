import 'package:flutter/widgets.dart';

import 'package:piliplus_share/resize_image/image.dart';

/// 为 [ResizedImage] 子类状态提供基于布局约束与 DPR 的按需缩放解析能力。
///
/// 典型混入方式：
/// `with WidgetsBindingObserver, ResizedImageMixin<MyImage>, _ImageMixin<MyImage>, SingleTickerProviderStateMixin`
mixin ResizedImageMixin<T extends ResizedImage> on State<T> {
  /// 最近一次布局测得的有效逻辑尺寸（首次布局前为 `null`）。
  Size? imgSize;

  ImageProvider<Object>? _baseImage;
  ImageProvider<Object>? _resizeImage;
  double? _lastDevicePixelRatio;
  ResizedImageSpec? _lastResolvedSpec;
  bool _hasResolvedOnce = false;

  bool _postFrameCallbackScheduled = false;
  Size? _pendingImgSize;
  double? _pendingDevicePixelRatio;
  ResizedImageSpec? _pendingSpec;

  /// 当前用于解析图片流的 [ImageProvider]。
  /// 保证非空，在首次布局前安全回退为基础图片。
  ImageProvider<Object> get resizeImage => _resizeImage ?? widget.image;

  /// 初始化或切换基础 [ImageProvider]。
  ///
  /// 必须在下游可能同步触发图片解析之前保证 [resizeImage] 已初始化：
  /// - 首次布局前（`imgSize == null`）：直接设置为基础 `image`；
  /// - 已有有效布局尺寸时：立即基于已知尺寸与 DPR 生成缩放 provider，
  ///   避免同步解析阶段退回全尺寸解码或重复触发解析。
  void initImage(ImageProvider<Object> image) {
    _baseImage = image;
    _pendingSpec = null;
    _pendingImgSize = null;
    _pendingDevicePixelRatio = null;

    final Size? currentSize = imgSize;
    final double? currentDpr = _lastDevicePixelRatio;
    if (currentSize != null && currentDpr != null) {
      final ResizedImageSpec spec = ResizedImageSpec.compute(
        baseImage: image,
        logicalWidth: currentSize.width > 0.0 ? currentSize.width : null,
        logicalHeight: currentSize.height > 0.0 ? currentSize.height : null,
        devicePixelRatio: currentDpr,
        isCacheWidth: widget.isCacheWidth,
      );
      _resizeImage = spec.buildProvider();
      _lastResolvedSpec = spec;
      _hasResolvedOnce = true;
    } else {
      _resizeImage = image;
      _lastResolvedSpec = null;
      _hasResolvedOnce = false;
    }
  }

  /// 当需要重新解析并监听图片流时由框架在帧后安全回调。
  void onResolveImage();

  @override
  void didUpdateWidget(covariant T oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.image != oldWidget.image) {
      _baseImage = widget.image;
    }
  }

  @override
  void dispose() {
    _pendingSpec = null;
    _pendingImgSize = null;
    _pendingDevicePixelRatio = null;
    super.dispose();
  }

  /// 包裹子组件并通过 [LayoutBuilder] 监听尺寸与 DPR 变化。
  ///
  /// - 绝不在 `build` / 布局阶段同步调用 [onResolveImage]；
  /// - 即使处于无界约束下也会调度首次 [onResolveImage]，并在解析后稳定去重，
  ///   避免无首图或死循环回调。
  Widget resizedImageWrapper({required Widget child}) {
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
        final Size measuredSize = Size(
          logicalWidth ?? 0.0,
          logicalHeight ?? 0.0,
        );
        final ResizedImageSpec nextSpec = ResizedImageSpec.compute(
          baseImage: _baseImage ?? widget.image,
          logicalWidth: logicalWidth,
          logicalHeight: logicalHeight,
          devicePixelRatio: dpr,
          isCacheWidth: widget.isCacheWidth,
        );

        _scheduleResolveIfNeeded(
          measuredSize: measuredSize,
          dpr: dpr,
          spec: nextSpec,
        );
        return child;
      },
    );
  }

  void _scheduleResolveIfNeeded({
    required Size measuredSize,
    required double dpr,
    required ResizedImageSpec spec,
  }) {
    if (_hasResolvedOnce && _lastResolvedSpec == spec) {
      imgSize = measuredSize;
      _lastDevicePixelRatio = dpr;
      _pendingSpec = null;
      _pendingImgSize = null;
      _pendingDevicePixelRatio = null;
      return;
    }

    _pendingImgSize = measuredSize;
    _pendingDevicePixelRatio = dpr;
    _pendingSpec = spec;

    if (_postFrameCallbackScheduled) {
      return;
    }
    _postFrameCallbackScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback(_handlePostFrameResolve);
  }

  void _handlePostFrameResolve(Duration _) {
    _postFrameCallbackScheduled = false;
    if (!mounted) {
      return;
    }

    final ResizedImageSpec? spec = _pendingSpec;
    final Size? measuredSize = _pendingImgSize;
    final double? dpr = _pendingDevicePixelRatio;
    _pendingSpec = null;
    _pendingImgSize = null;
    _pendingDevicePixelRatio = null;

    if (spec == null) {
      return;
    }
    if (_hasResolvedOnce && _lastResolvedSpec == spec) {
      if (measuredSize != null) {
        imgSize = measuredSize;
      }
      if (dpr != null) {
        _lastDevicePixelRatio = dpr;
      }
      return;
    }

    imgSize = measuredSize ?? Size.zero;
    _lastDevicePixelRatio = dpr ?? 1.0;
    _lastResolvedSpec = spec;
    _hasResolvedOnce = true;
    _resizeImage = spec.buildProvider();
    onResolveImage();
  }
}
