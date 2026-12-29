import 'package:flutter/rendering.dart';

/// 在标准 [BoxConstraints] 基础上附带视频高度元数据的约束类。
///
/// [videoHeight] 与 [minVideoHeight] 参与相等性比较与哈希计算，
/// 当仅元数据变化时可触发下游 [RenderObject] 重新布局。
class VideoBoxConstraints extends BoxConstraints {
  const VideoBoxConstraints({
    super.minWidth = 0.0,
    super.maxWidth = double.infinity,
    super.minHeight = 0.0,
    super.maxHeight = double.infinity,
    required this.videoHeight,
    required this.minVideoHeight,
  }) : assert(
         videoHeight > double.negativeInfinity && videoHeight < double.infinity,
         'videoHeight must be finite.',
       ),
       assert(
         minVideoHeight > double.negativeInfinity &&
             minVideoHeight < double.infinity,
         'minVideoHeight must be finite.',
       );

  VideoBoxConstraints.tight(
    super.size, {
    required this.videoHeight,
    required this.minVideoHeight,
  }) : assert(videoHeight.isFinite, 'videoHeight must be finite.'),
       assert(minVideoHeight.isFinite, 'minVideoHeight must be finite.'),
       super.tight();

  const VideoBoxConstraints.tightFor({
    super.width,
    super.height,
    required this.videoHeight,
    required this.minVideoHeight,
  }) : assert(
         videoHeight > double.negativeInfinity && videoHeight < double.infinity,
         'videoHeight must be finite.',
       ),
       assert(
         minVideoHeight > double.negativeInfinity &&
             minVideoHeight < double.infinity,
         'minVideoHeight must be finite.',
       ),
       super.tightFor();

  /// 当前视频区域高度（有限值）。
  final double videoHeight;

  /// 视频区域最小高度（有限值）。
  final double minVideoHeight;

  @override
  VideoBoxConstraints copyWith({
    double? minWidth,
    double? maxWidth,
    double? minHeight,
    double? maxHeight,
    double? videoHeight,
    double? minVideoHeight,
  }) {
    return VideoBoxConstraints(
      minWidth: minWidth ?? this.minWidth,
      maxWidth: maxWidth ?? this.maxWidth,
      minHeight: minHeight ?? this.minHeight,
      maxHeight: maxHeight ?? this.maxHeight,
      videoHeight: videoHeight ?? this.videoHeight,
      minVideoHeight: minVideoHeight ?? this.minVideoHeight,
    );
  }

  @override
  VideoBoxConstraints normalize() {
    if (isNormalized) {
      return this;
    }
    final BoxConstraints normalized = super.normalize();
    return VideoBoxConstraints(
      minWidth: normalized.minWidth,
      maxWidth: normalized.maxWidth,
      minHeight: normalized.minHeight,
      maxHeight: normalized.maxHeight,
      videoHeight: videoHeight,
      minVideoHeight: minVideoHeight,
    );
  }

  @override
  VideoBoxConstraints loosen() {
    assert(debugAssertIsValid());
    return VideoBoxConstraints(
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      videoHeight: videoHeight,
      minVideoHeight: minVideoHeight,
    );
  }

  @override
  VideoBoxConstraints tighten({double? width, double? height}) {
    final BoxConstraints tightened = super.tighten(
      width: width,
      height: height,
    );
    return VideoBoxConstraints(
      minWidth: tightened.minWidth,
      maxWidth: tightened.maxWidth,
      minHeight: tightened.minHeight,
      maxHeight: tightened.maxHeight,
      videoHeight: videoHeight,
      minVideoHeight: minVideoHeight,
    );
  }

  @override
  VideoBoxConstraints enforce(BoxConstraints constraints) {
    final BoxConstraints enforced = super.enforce(constraints);
    return VideoBoxConstraints(
      minWidth: enforced.minWidth,
      maxWidth: enforced.maxWidth,
      minHeight: enforced.minHeight,
      maxHeight: enforced.maxHeight,
      videoHeight: videoHeight,
      minVideoHeight: minVideoHeight,
    );
  }

  @override
  VideoBoxConstraints deflate(EdgeInsetsGeometry edges) {
    final BoxConstraints deflated = super.deflate(edges);
    return VideoBoxConstraints(
      minWidth: deflated.minWidth,
      maxWidth: deflated.maxWidth,
      minHeight: deflated.minHeight,
      maxHeight: deflated.maxHeight,
      videoHeight: videoHeight,
      minVideoHeight: minVideoHeight,
    );
  }

  @override
  bool debugAssertIsValid({
    bool isAppliedConstraint = false,
    InformationCollector? informationCollector,
  }) {
    assert(() {
      if (!videoHeight.isFinite) {
        throw FlutterError.fromParts(<DiagnosticsNode>[
          ErrorSummary(
            'VideoBoxConstraints has non-finite videoHeight: $videoHeight.',
          ),
          if (informationCollector != null) ...informationCollector(),
        ]);
      }
      if (!minVideoHeight.isFinite) {
        throw FlutterError.fromParts(<DiagnosticsNode>[
          ErrorSummary(
            'VideoBoxConstraints has non-finite minVideoHeight: $minVideoHeight.',
          ),
          if (informationCollector != null) ...informationCollector(),
        ]);
      }
      return true;
    }());
    return super.debugAssertIsValid(
      isAppliedConstraint: isAppliedConstraint,
      informationCollector: informationCollector,
    );
  }

  @override
  bool operator ==(Object other) {
    assert(debugAssertIsValid());
    if (identical(this, other)) {
      return true;
    }
    if (other.runtimeType != runtimeType) {
      return false;
    }
    assert(other is VideoBoxConstraints && other.debugAssertIsValid());
    return other is VideoBoxConstraints &&
        other.minWidth == minWidth &&
        other.maxWidth == maxWidth &&
        other.minHeight == minHeight &&
        other.maxHeight == maxHeight &&
        other.videoHeight == videoHeight &&
        other.minVideoHeight == minVideoHeight;
  }

  @override
  int get hashCode {
    assert(debugAssertIsValid());
    return Object.hash(
      minWidth,
      maxWidth,
      minHeight,
      maxHeight,
      videoHeight,
      minVideoHeight,
    );
  }

  @override
  String toString() {
    return '${super.toString()} '
        '(videoHeight: $videoHeight, minVideoHeight: $minVideoHeight)';
  }
}
