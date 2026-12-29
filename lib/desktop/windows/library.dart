import 'package:PiliPlus/desktop/windows/continuation.dart';
import 'package:PiliPlus/desktop/windows/surface.dart';
import 'package:material_ui/material_ui.dart';

abstract final class LibraryDate {
  static DateTime? local(int? seconds) =>
      seconds == null || seconds <= 0 || seconds > 8640000000000
      ? null
      : DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  static String? heading(int? seconds, DateTime now) {
    final date = local(seconds);
    if (date == null) return null;
    if (DateUtils.isSameDay(date, now)) return '今天';
    if (DateUtils.isSameDay(date, DateTime(now.year, now.month, now.day - 1))) {
      return '昨天';
    }
    return '${date.year} 年 ${date.month} 月 ${date.day} 日';
  }

  static String? progress(int? p, int? total) {
    if (p == -1) return '已看完';
    if (p == null || total == null || total <= 0 || p < 0 || p > total) {
      return null;
    }
    if (p == total) return '已看完';
    return '${ContinuationPane.clock(p)} / ${ContinuationPane.clock(total)}';
  }
}

class WindowsHistoryRow extends StatelessWidget {
  const WindowsHistoryRow({
    super.key,
    required this.heading,
    required this.timestamp,
    required this.title,
    required this.subtitle,
    required this.progress,
    required this.duration,
    required this.thumbnail,
    required this.menu,
    required this.open,
    required this.select,
    required this.selecting,
  });
  final String? heading, title;
  final String subtitle;
  final int? timestamp, progress, duration;
  final Widget thumbnail, menu;
  final VoidCallback open;
  final VoidCallback? select;
  final bool selecting;
  @override
  Widget build(BuildContext context) {
    final c = ColorScheme.of(context);
    final time = LibraryDate.local(timestamp);
    final state = LibraryDate.progress(progress, duration);
    final watched = state == '已看完';
    final total = duration;
    final display = total != null && total > 0 && (state == null || watched)
        ? [if (watched) state, ContinuationPane.clock(total)].join(' · ')
        : state;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final meta = TextStyle(
      fontSize: 13,
      color: c.onSurfaceVariant,
      height: 20 / 13,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    String pair(int n) => n.toString().padLeft(2, '0');
    final stamp = time == null ? '' : '${pair(time.hour)}:${pair(time.minute)}';
    return LayoutBuilder(
      builder: (context, b) {
        final width = b.maxWidth / scale;
        final compact = width < 790;
        final narrow = width < 520;
        final side = width >= 1040 ? 48.0 : 16.0;
        final group = heading == null
            ? null
            : Text(
                heading!,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              );
        final progressText = Text(
          display ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: meta.copyWith(color: c.onSurface),
        );
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: side),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (compact && group != null)
                Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 4),
                  child: group,
                ),
              InkWell(
                onTap: open,
                onSecondaryTap: select,
                onLongPress: select,
                child: Container(
                  constraints: BoxConstraints(
                    minHeight: 96 * scale.clamp(1.0, 2.0),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: c.outlineVariant)),
                  ),
                  child: Row(
                    children: [
                      if (!compact) SizedBox(width: 96 * scale, child: group),
                      if (!narrow)
                        SizedBox(
                          width: 72 * scale,
                          child: Text(stamp, style: meta),
                        ),
                      if (b.maxWidth >= 380) ...[
                        SizedBox(
                          width: narrow ? 96 : 128,
                          child: AspectRatio(
                            aspectRatio: 16 / 9,
                            child: thumbnail,
                          ),
                        ),
                        SizedBox(width: narrow ? 10 : 22),
                      ],
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (narrow && stamp.isNotEmpty)
                              Text(stamp, style: meta),
                            if (title?.isNotEmpty == true)
                              Tooltip(
                                message: title!,
                                child: Text(
                                  title!,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    height: 1.35,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            if (subtitle.isNotEmpty)
                              Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: meta,
                              ),
                            if (compact && display != null) progressText,
                          ],
                        ),
                      ),
                      if (!compact) ...[
                        const SizedBox(width: 16),
                        SizedBox(
                          width: 172 * scale,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              progressText,
                              if (state != null && !watched) ...[
                                const SizedBox(height: 6),
                                LinearProgressIndicator(
                                  value: progress! / duration!,
                                  minHeight: 3,
                                  borderRadius: BorderRadius.circular(2),
                                  color: DeskSurface.mark(c),
                                  backgroundColor: DeskSurface.track(c),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (width >= 1050)
                          SizedBox(
                            width: 162 * scale,
                            child: !selecting && state != null
                                ? TextButton.icon(
                                    onPressed: open,
                                    icon: Icon(
                                      watched ? Icons.replay : Icons.play_arrow,
                                      size: 16,
                                    ),
                                    label: Text(
                                      watched
                                          ? '重新播放'
                                          : progress == 0
                                          ? '播放'
                                          : '继续观看',
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                  )
                                : null,
                          ),
                      ],
                      SizedBox(width: 36, height: 36, child: menu),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class WindowsSearchGrid extends StatelessWidget {
  const WindowsSearchGrid({
    super.key,
    required this.count,
    required this.builder,
  });
  final int count;
  final IndexedWidgetBuilder builder;
  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return SliverLayoutBuilder(
      builder: (context, c) {
        final two = c.crossAxisExtent / scale >= 1100;
        return SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: two ? 48 : 16),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: two ? 2 : 1,
              crossAxisSpacing: 48,
              mainAxisExtent: 166 * scale.clamp(1.0, 3.0),
            ),
            itemBuilder: builder,
            itemCount: count,
          ),
        );
      },
    );
  }
}

/// The cache grid and local playlist both allocate 100 logical pixels after
/// padding. Keep the clock and action in normal flow even at large text sizes.
class WindowsCacheDetails extends StatelessWidget {
  const WindowsCacheDetails({
    super.key,
    required this.title,
    this.subtitle,
    required this.metadata,
    required this.durationMs,
    this.progressMs,
    this.current = false,
    required this.menu,
  });
  final String title, metadata;
  final String? subtitle;
  final int durationMs;
  final int? progressMs;
  final bool current;
  final Widget menu;

  @override
  Widget build(BuildContext context) {
    final c = ColorScheme.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final part = subtitle?.trim();
    final time = durationMs >= 1000
        ? ContinuationPane.clock(durationMs ~/ 1000)
        : null;
    final p = progressMs;
    final watched = time != null && p != null && p > 0;
    final done = watched && p >= durationMs - 400;
    final progress = !watched
        ? null
        : done
        ? '已看完'
        : '${ContinuationPane.clock(p ~/ 1000)} / $time';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Tooltip(
            message: [
              title,
              if (part != null && part != title) part,
            ].join('\n'),
            child: Align(
              alignment: Alignment.topLeft,
              child: Text.rich(
                TextSpan(
                  text: title,
                  children: [
                    if (part != null && part.isNotEmpty && part != title)
                      TextSpan(
                        text: '\n$part',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.normal,
                          color: c.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
                style: TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: current ? c.primary : c.onSurface,
                  fontWeight: current ? FontWeight.w600 : FontWeight.w500,
                ),
                maxLines: (3 / scale).floor().clamp(1, 3),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: Tooltip(
                message: [metadata, ?progress].join(' · '),
                child: VideoMetadata(
                  author: done ? '已看完 · $metadata' : metadata,
                  duration: time,
                ),
              ),
            ),
            menu,
          ],
        ),
        if (watched)
          LinearProgressIndicator(
            value: done ? 1 : p / durationMs,
            minHeight: 2,
            semanticsLabel: progress,
          ),
      ],
    );
  }
}
