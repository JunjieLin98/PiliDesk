part of 'view.dart';

Widget buildDmChart(
  Color color,
  List<double> dmTrend,
  VideoDetailController videoDetailController, [
  double offset = 0,
]) {
  return IgnorePointer(
    child: Container(
      height: 12,
      margin: EdgeInsets.only(
        bottom:
            videoDetailController.viewPointList.isNotEmpty &&
                videoDetailController.showVP.value
            ? 19.25 + offset
            : 4.25 + offset,
      ),
      child: LineChart(
        LineChartData(
          titlesData: const FlTitlesData(show: false),
          lineTouchData: const LineTouchData(enabled: false),
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          minX: 0,
          maxX: (dmTrend.length - 1).toDouble(),
          minY: 0,
          maxY: dmTrend.max,
          lineBarsData: [
            LineChartBarData(
              spots: List.generate(
                dmTrend.length,
                (index) => FlSpot(
                  index.toDouble(),
                  dmTrend[index],
                ),
              ),
              isCurved: true,
              barWidth: 1,
              color: color,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                color: color.withValues(alpha: 0.4),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

const _kBarMargin = 20.0;

Widget buildSeekPreviewWidget(
  PlPlayerController plPlayerController,
  ValueGetter<Size> getSize,
  ValueGetter<bool> isMounted,
) {
  return Obx(
    () {
      if (!plPlayerController.showPreview.value) {
        return const SizedBox.shrink();
      }

      try {
        final size = getSize();
        final maxWidth = size.width;
        final maxHeight = size.height;

        final data = plPlayerController.videoShot!.data;

        final double scale = PlatformUtils.isDesktop
            ? maxHeight > maxWidth
                  ? 3
                  : 4
            : plPlayerController.isFullScreen.value &&
                  !plPlayerController.isVertical
            ? 4
            : 3;
        double height = 27 * scale;
        final compatHeight = maxHeight - 140;
        if (compatHeight > 50) {
          height = math.min(height, compatHeight);
        }

        final int imgXLen = data.imgXLen;
        final int imgYLen = data.imgYLen;
        final int totalPerImage = data.totalPerImage;
        if (imgXLen <= 0 ||
            imgYLen <= 0 ||
            totalPerImage <= 0 ||
            data.image.isEmpty) {
          return const SizedBox.shrink();
        }
        double imgXSize = data.imgXSize;
        double imgYSize = data.imgYSize;

        return Obx(
          () {
            final index = plPlayerController.previewIndex.value;
            if (index == null || index < 0) return const SizedBox.shrink();
            int pageIndex = (index ~/ totalPerImage).clamp(
              0,
              data.image.length - 1,
            );
            int align = index % totalPerImage;
            int x = align % imgXLen;
            int y = align ~/ imgXLen;
            final url = data.image[pageIndex];

            final dx = plPlayerController.hoverDx;
            final hovering = dx != null;
            final position = hovering
                ? DurationUtils.formatDuration(
                    plPlayerController.seekPosition.value,
                  )
                : null;

            final child = ClipRRect(
              borderRadius: Style.mdRadius,
              child: VideoShotImage(
                url: url,
                x: x,
                y: y,
                imgXSize: imgXSize,
                imgYSize: imgYSize,
                imgXLen: imgXLen,
                imgYLen: imgYLen,
                height: height,
                imageCache: plPlayerController.previewCache,
                onSetSize: (xSize, ySize) => data
                  ..imgXSize = imgXSize = xSize
                  ..imgYSize = imgYSize = ySize,
                isMounted: isMounted,
                position: position,
              ),
            );

            if (hovering) {
              final ratio = imgXSize / imgYSize;
              final width =
                  height * (ratio.isFinite && ratio > 0 ? ratio : 16 / 9);
              final left = clampDouble(
                dx - width / 2 + _kBarMargin,
                _kBarMargin,
                math.max(_kBarMargin, maxWidth - width - _kBarMargin),
              );

              return Positioned(
                left: left,
                bottom: 80,
                child: child,
              );
            }
            return Center(child: child);
          },
        );
      } catch (e) {
        if (kDebugMode) rethrow;
        return const SizedBox.shrink();
      }
    },
  );
}

class VideoShotImage extends StatefulWidget {
  const VideoShotImage({
    super.key,
    required this.imageCache,
    required this.url,
    required this.x,
    required this.y,
    required this.imgXSize,
    required this.imgYSize,
    required this.height,
    required this.onSetSize,
    required this.isMounted,
    this.position,
    this.imgXLen = 10,
    this.imgYLen = 10,
    this.imageLoader,
  });

  final Map<String, ui.Image?> imageCache;
  final String url;
  final int x;
  final int y;
  final double imgXSize;
  final double imgYSize;
  final double height;
  final Function(double imgXSize, double imgYSize) onSetSize;
  final ValueGetter<bool> isMounted;
  final String? position;
  final int imgXLen, imgYLen;
  final Future<ui.Image?> Function(String url)? imageLoader;

  @override
  State<VideoShotImage> createState() => _VideoShotImageState();
}

Future<ui.Image?> _getImg(String url) async {
  final cacheKey = Utils.getFileName(url, fileExt: false);
  try {
    final fileInfo = await CacheManager.manager.getSingleFile(
      ImageUtils.safeThumbnailUrl(url),
      key: cacheKey,
      headers: Constants.baseHeaders,
    );
    return await _loadImg(fileInfo.path);
  } catch (_) {
    return null;
  }
}

Future<ui.Image?> _loadImg(String path) async {
  final codec = await ui.instantiateImageCodecFromBuffer(
    await ImmutableBuffer.fromFilePath(path),
  );
  // instantiateImageCodecFromBuffer owns and releases the ImmutableBuffer.
  try {
    final frame = await codec.getNextFrame();
    return frame.image;
  } finally {
    codec.dispose();
  }
}

class _VideoShotImageState extends State<VideoShotImage> {
  static final _requestTokens = Expando<Map<String, Object>>();
  late Size _size;
  late Rect _srcRect;
  late Rect _dstRect;
  late RRect _rrect;
  ui.Image? _image;
  bool _validGeometry = false;
  ({Map<String, ui.Image?> cache, String url, Object token})? _pending;

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  static bool _positive(double value) => value.isFinite && value > 0;

  void _updateGeometry() {
    _validGeometry = false;
    final image = _image;
    if (image == null ||
        !_positive(widget.height) ||
        widget.imgXLen <= 0 ||
        widget.imgYLen <= 0 ||
        widget.x < 0 ||
        widget.y < 0 ||
        widget.x >= widget.imgXLen ||
        widget.y >= widget.imgYLen) {
      return;
    }
    var tileWidth = widget.imgXSize;
    var tileHeight = widget.imgYSize;
    final inferred = tileWidth == 0 && tileHeight == 0;
    if (inferred) {
      tileWidth = image.width / widget.imgXLen;
      tileHeight = image.height / widget.imgYLen;
    }
    if (!_positive(tileWidth) || !_positive(tileHeight)) return;
    final displayWidth = widget.height * tileWidth / tileHeight;
    if (!_positive(displayWidth)) return;
    final left = widget.x * tileWidth;
    final top = widget.y * tileHeight;
    final right = left + tileWidth;
    final bottom = top + tileHeight;
    if (right > image.width + 1e-6 ||
        bottom > image.height + 1e-6 ||
        left >= image.width ||
        top >= image.height) {
      return;
    }
    _size = Size(displayWidth, widget.height);
    _dstRect = Offset.zero & _size;
    _rrect = RRect.fromRectAndRadius(_dstRect, const Radius.circular(10));
    _srcRect = Rect.fromLTRB(
      left,
      top,
      math.min(right, image.width.toDouble()),
      math.min(bottom, image.height.toDouble()),
    );
    _validGeometry = true;
    if (inferred) widget.onSetSize(tileWidth, tileHeight);
  }

  void _invalidatePending() {
    if (_pending case final request?) {
      final tokens = _requestTokens[request.cache];
      if (identical(tokens?[request.url], request.token)) {
        tokens!.remove(request.url);
        if (request.cache[request.url] == null) {
          request.cache.remove(request.url);
        }
      }
      _pending = null;
    }
  }

  void _loadImage() {
    _invalidatePending();
    final cache = widget.imageCache;
    final url = widget.url;
    _image = cache[url];
    _updateGeometry();
    if (_image != null) return;
    final token = Object();
    final tokens = _requestTokens[cache] ??= {};
    tokens[url] = token;
    cache[url] = null;
    _pending = (cache: cache, url: url, token: token);
    final ownerMounted = widget.isMounted;
    final loader = widget.imageLoader ?? _getImg;
    unawaited(_fetchImage(cache, url, token, ownerMounted, loader));
  }

  Future<void> _fetchImage(
    Map<String, ui.Image?> cache,
    String url,
    Object token,
    ValueGetter<bool> ownerMounted,
    Future<ui.Image?> Function(String) loader,
  ) async {
    ui.Image? image;
    try {
      image = await loader(url);
    } catch (_) {}
    final tokens = _requestTokens[cache];
    final current = identical(tokens?[url], token);
    if (!current ||
        !cache.containsKey(url) ||
        !mounted ||
        !ownerMounted() ||
        !identical(widget.imageCache, cache) ||
        widget.url != url) {
      image?.dispose();
      if (current) {
        tokens!.remove(url);
        if (cache[url] == null) cache.remove(url);
      }
      return;
    }
    tokens!.remove(url);
    _pending = null;
    if (image == null) {
      cache.remove(url);
      return;
    }
    // The controller cache owns the returned image. Widgets borrow only.
    cache[url] = image;
    setState(() {
      _image = image;
      _updateGeometry();
    });
  }

  @override
  void didUpdateWidget(VideoShotImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        !identical(oldWidget.imageCache, widget.imageCache) ||
        (_image != null && !identical(widget.imageCache[widget.url], _image)) ||
        (_pending != null && !widget.imageCache.containsKey(widget.url)) ||
        (_image == null &&
            _pending == null &&
            widget.imageCache[widget.url] != null)) {
      _loadImage();
    } else {
      _updateGeometry();
    }
  }

  @override
  void dispose() {
    _invalidatePending();
    // Never dispose a borrowed cached image here.
    _image = null;
    super.dispose();
  }

  late final _imgPaint = Paint()..filterQuality = FilterQuality.medium;
  late final _borderPaint = Paint()
    ..color = Colors.white
    ..style = PaintingStyle.stroke
    ..strokeWidth = kPreviewStroke;

  @override
  Widget build(BuildContext context) {
    if (_image != null && _validGeometry) {
      return CroppedImage(
        size: _size,
        image: _image!,
        srcRect: _srcRect,
        dstRect: _dstRect,
        rrect: _rrect,
        imgPaint: _imgPaint,
        borderPaint: _borderPaint,
        position: widget.position,
      );
    }
    return const SizedBox.shrink();
  }
}

const double _triangleHeight = 5.6;

class _DanmakuTip extends SingleChildRenderObjectWidget {
  const _DanmakuTip({this.offset = 0, super.child});

  final double offset;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderDanmakuTip(offset: offset);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderDanmakuTip renderObject,
  ) {
    renderObject.offset = offset;
  }
}

class _RenderDanmakuTip extends RenderProxyBox {
  _RenderDanmakuTip({
    required this._offset,
  });

  double _offset;
  double get offset => _offset;
  set offset(double value) {
    if (_offset == value) return;
    _offset = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final paint = Paint()
      ..color = const Color(0xB3000000)
      ..style = .fill;

    final radius = size.height / 2;
    const triangleBase = _triangleHeight * 2 / 3;

    final triangleCenterX = (size.width / 2 + _offset).clamp(
      radius + triangleBase,
      size.width - radius - triangleBase,
    );
    final path = Path()
      // triangle (exceed)
      ..moveTo(triangleCenterX - triangleBase, 0)
      ..lineTo(triangleCenterX, -_triangleHeight)
      ..lineTo(triangleCenterX + triangleBase, 0)
      // top
      ..lineTo(size.width - radius, 0)
      // right
      ..arcToPoint(
        Offset(size.width - radius, size.height),
        radius: Radius.circular(radius),
      )
      // bottom
      ..lineTo(radius, size.height)
      // left
      ..arcToPoint(
        Offset(radius, 0),
        radius: Radius.circular(radius),
      )
      ..close();

    context.canvas
      ..save()
      ..translate(offset.dx, offset.dy)
      ..drawPath(path, paint)
      ..drawPath(
        path,
        paint
          ..color = const Color(0x7EFFFFFF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.25,
      )
      ..restore();

    super.paint(context, offset);
  }
}

class _VideoTime extends LeafRenderObjectWidget {
  const _VideoTime({
    required this.position,
    required this.duration,
  });

  final String position;
  final String duration;

  static final double _fontSize = PlatformUtils.isDesktop ? 12 : 10;

  @override
  _RenderVideoTime createRenderObject(BuildContext context) => _RenderVideoTime(
    fontSize: MediaQuery.textScalerOf(context).scale(_fontSize),
    position: position,
    duration: duration,
  );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderVideoTime renderObject,
  ) {
    renderObject
      ..position = position
      ..duration = duration;
  }
}

class _RenderVideoTime extends RenderBox {
  _RenderVideoTime({
    required this._fontSize,
    required this._position,
    required this._duration,
  });

  final double _fontSize;

  String _duration;
  set duration(String value) {
    if (_duration == value) return;
    _duration = value;
    final paragraph = _buildParagraph(_durationColor, _duration, _fontSize);
    if (paragraph.maxIntrinsicWidth != _cache?.maxIntrinsicWidth) {
      markNeedsLayout();
    } else {
      markNeedsSemanticsUpdate();
    }
    _cache?.dispose();
    _cache = paragraph;
  }

  String _position;
  set position(String value) {
    _position = value;
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  static const _positionColor = Colors.white;
  static const _durationColor = Color(0xFFD0D0D0);

  ui.Paragraph? _cache;

  static ui.Paragraph _buildParagraph(
    Color color,
    String time,
    double fontSize,
  ) {
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              fontSize: fontSize,
              height: 1.4,
              fontFamily: 'Monospace',
            ),
          )
          ..pushStyle(
            ui.TextStyle(
              color: color,
              fontSize: fontSize,
              height: 1.4,
              fontFamily: 'Monospace',
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          )
          ..addText(time);
    return builder.build()
      ..layout(const ui.ParagraphConstraints(width: .infinity));
  }

  @override
  ui.Size computeDryLayout(covariant BoxConstraints constraints) {
    final paragraph = _cache ??= _buildParagraph(
      _durationColor,
      _duration,
      _fontSize,
    );
    return Size(paragraph.maxIntrinsicWidth, paragraph.height * 2);
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..textDirection = .ltr
      ..label = 'position:$_position\nduration:$_duration';
  }

  @override
  void performLayout() {
    size = computeDryLayout(constraints);
  }

  @override
  void paint(PaintingContext context, ui.Offset offset) {
    final para = _buildParagraph(_positionColor, _position, _fontSize);
    context.canvas
      ..drawParagraph(
        para,
        Offset(
          offset.dx + _cache!.maxIntrinsicWidth - para.maxIntrinsicWidth,
          offset.dy,
        ),
      )
      ..drawParagraph(_cache!, Offset(offset.dx, offset.dy + para.height));
    para.dispose();
  }

  @override
  void dispose() {
    _cache?.dispose();
    _cache = null;
    super.dispose();
  }

  @override
  bool get isRepaintBoundary => true;
}
