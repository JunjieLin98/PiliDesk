import 'package:PiliPlus/desktop/windows/surface.dart';
import 'package:material_ui/material_ui.dart';

/// Client width, before subtracting the optional rail. Never infer it from
/// the desktop monitor (Snap and text scaling change independently).
class DiscoveryGeometry {
  DiscoveryGeometry(this.width, this.hasResume, this.scale);
  final double width, scale;
  final bool hasResume;

  @override
  bool operator ==(Object other) =>
      other is DiscoveryGeometry &&
      width == other.width &&
      scale == other.scale &&
      hasResume == other.hasResume;

  @override
  int get hashCode => Object.hash(width, scale, hasResume);

  late final double rail = hasResume && width > 1100 && scale <= 1.3
      ? (width * 4 / 15).clamp(320.0, 384.0)
      : 0.0;
  late final double margin = width >= 1100
      ? 32
      : width >= 760
      ? 24
      : 16;
  late final double gap = width >= 1100 ? 20 : 16;
  late final int columns = _count();
  int _count() {
    final available = width - rail;
    final n = rail > 0
        ? (width >= 1380 ? 4 : 3)
        : width >= 1240 && !hasResume
        ? 5
        : width > 960
        ? 4
        : width >= 740
        ? 3
        : width >= 440
        ? 2
        : 1;
    final base = width > 1660
        ? ((available - 2 * margin + gap) / (250 + gap)).floor().clamp(n, 8)
        : n;
    return (base / scale.clamp(1.0, 3.0)).floor().clamp(1, 8);
  }

  double get cardWidth =>
      (width - rail - 2 * margin - gap * (columns - 1)) / columns;
  // Balanced matte for both 4:3 app and 16:9 web thumbnails.
  double get ratio => 3 / 2;
}

class DiscoveryScope extends InheritedWidget {
  const DiscoveryScope({
    super.key,
    required this.geometry,
    required this.inline,
    required super.child,
  });
  final DiscoveryGeometry geometry;
  final Widget? inline;
  static DiscoveryScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DiscoveryScope>()!;
  @override
  bool updateShouldNotify(DiscoveryScope oldWidget) =>
      oldWidget.geometry != geometry || oldWidget.inline != inline;
}

typedef QueueRow = ({
  Widget cover,
  String title,
  String? author,
  String? duration,
  VoidCallback open,
});

class ContinuationPane extends StatelessWidget {
  const ContinuationPane({
    super.key,
    required this.title,
    this.author,
    required this.seconds,
    required this.duration,
    required this.cover,
    required this.onResume,
    required this.onClose,
    required this.onAll,
    required this.queue,
    this.count,
    required this.inline,
  });
  final String title;
  final String? author;
  final int seconds, duration;
  final int? count;
  final Widget cover;
  final VoidCallback onResume, onClose, onAll;
  final List<QueueRow> queue;
  final bool inline;

  static String clock(int s) {
    String pair(int n) => n.toString().padLeft(2, '0');
    return [
      if (s >= 3600) pair(s ~/ 3600),
      pair(s ~/ 60 % 60),
      pair(s % 60),
    ].join(':');
  }

  @override
  Widget build(BuildContext context) {
    final c = ColorScheme.of(context);
    final contrast = MediaQuery.highContrastOf(context);
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final mark = contrast ? c.primary : DeskSurface.mark(c);
    final background = contrast ? c.surface : DeskSurface.rail(c);
    final titleStyle = TextStyle(
      fontSize: inline ? 16 : 20,
      height: 1.4,
      fontWeight: FontWeight.w600,
      color: c.onSurface,
    );
    final meta = TextStyle(
      fontSize: 13,
      height: 20 / 13,
      color: c.onSurfaceVariant,
    );
    final image = ClipRRect(
      borderRadius: BorderRadius.circular(7),
      child: AspectRatio(aspectRatio: 16 / 9, child: cover),
    );
    final progress = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DefaultTextStyle.merge(
          style: meta.copyWith(
            fontFeatures: [const FontFeature.tabularFigures()],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                clock(seconds),
                style: TextStyle(
                  color: c.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(clock(duration)),
            ],
          ),
        ),
        const SizedBox(height: 6),
        LinearProgressIndicator(
          value: seconds / duration,
          minHeight: 4,
          color: mark,
          backgroundColor: contrast ? c.outlineVariant : DeskSurface.track(c),
          borderRadius: BorderRadius.circular(3),
        ),
      ],
    );
    final button = FilledButton.icon(
      onPressed: onResume,
      icon: const Icon(Icons.play_arrow_rounded, size: 17),
      label: const Text(
        '继续播放',
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      style: FilledButton.styleFrom(
        backgroundColor: c.primaryContainer,
        foregroundColor: c.onPrimaryContainer,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        minimumSize: const Size(0, 38),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ).copyWith(side: DeskSurface.outline(context, c)),
    );
    Widget heading(String text, IconData icon, Widget action) => Row(
      children: [
        Icon(icon, size: 18, color: c.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: inline ? 14 : 17,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        action,
      ],
    );
    final close = IconButton(
      tooltip: '隐藏继续观看',
      onPressed: onClose,
      icon: const Icon(Icons.vertical_split_outlined, size: 18),
    );
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (inline)
          heading(
            '继续观看',
            Icons.history,
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (queue.isNotEmpty)
                  TextButton(onPressed: onAll, child: const Text('稍后再看')),
                close,
              ],
            ),
          ),
        Tooltip(
          message: title,
          child: Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: titleStyle,
          ),
        ),
        if (author?.isNotEmpty == true) ...[
          const SizedBox(height: 4),
          Text(
            author!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: meta,
          ),
        ],
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, b) => b.maxWidth < 268 * scale
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [progress, const SizedBox(height: 8), button],
                )
              : Row(
                  children: [
                    button,
                    const SizedBox(width: 16),
                    Expanded(child: progress),
                  ],
                ),
        ),
      ],
    );
    if (inline) {
      return Material(
        color: background,
        borderRadius: BorderRadius.circular(7),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
          child: LayoutBuilder(
            builder: (context, b) => Row(
              children: [
                if (b.maxWidth > 430 * scale) ...[
                  SizedBox(width: b.maxWidth * .34, child: image),
                  const SizedBox(width: 16),
                ],
                Expanded(child: details),
              ],
            ),
          ),
        ),
      );
    }
    return Material(
      color: background,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: c.outlineVariant)),
        ),
        child: ListView(
          primary: false,
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          children: [
            SizedBox(height: 76, child: heading('继续观看', Icons.history, close)),
            InkWell(onTap: onResume, child: image),
            const SizedBox(height: 14),
            details,
            if (queue.isNotEmpty) ...[
              const Divider(height: 56),
              heading(
                count == null ? '稍后再看' : '稍后再看  $count',
                Icons.watch_later_outlined,
                TextButton(
                  onPressed: onAll,
                  child: Text('查看全部  ›', style: meta),
                ),
              ),
              const SizedBox(height: 10),
              for (final e in queue)
                Padding(
                  padding: const EdgeInsets.only(bottom: 20),
                  child: InkWell(
                    onTap: e.open,
                    child: Row(
                      children: [
                        SizedBox(
                          width: 120,
                          child: AspectRatio(
                            aspectRatio: 16 / 9,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(5),
                              child: e.cover,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                e.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14,
                                  height: 1.45,
                                ),
                              ),
                              VideoMetadata(
                                author: e.author ?? '',
                                duration: e.duration,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Reserve time before allocating space for variable-length metadata.
/// Callers keep the action target outside this row.
class VideoMetadata extends StatelessWidget {
  const VideoMetadata({
    super.key,
    required this.author,
    this.duration,
    this.views,
  });
  final String author;
  final String? duration, views;
  @override
  Widget build(BuildContext context) {
    final c = ColorScheme.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
    final time = duration?.trim();
    return DefaultTextStyle.merge(
      style: TextStyle(
        fontSize: 13,
        height: 20 / 13,
        color: c.onSurfaceVariant,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      child: LayoutBuilder(
        builder: (context, b) {
          final showCount =
              views?.isNotEmpty == true &&
              (time == null || b.maxWidth >= 172 * scale);
          return Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    if (author.isNotEmpty) Flexible(child: Text(author)),
                    if (showCount) ...[
                      if (author.isNotEmpty) const SizedBox(width: 8),
                      Icon(
                        Icons.smart_display_outlined,
                        size: 14,
                        color: c.onSurfaceVariant,
                        semanticLabel: '播放',
                      ),
                      const SizedBox(width: 4),
                      Flexible(child: Text(views!)),
                    ],
                  ],
                ),
              ),
              if (time != null && time.isNotEmpty) ...[
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: (b.maxWidth - 6).clamp(0.0, double.infinity),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      time,
                      style: TextStyle(
                        color: c.onSurface,
                        fontSize: 12,
                        height: 19 / 12,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
