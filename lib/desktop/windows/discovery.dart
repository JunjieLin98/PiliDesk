import 'dart:math' as math;

import 'package:PiliPlus/desktop/windows/continuation.dart';
import 'package:PiliPlus/desktop/windows/home.dart';
import 'package:PiliPlus/desktop/windows/surface.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

enum DiscoveryLayout { feature, pick, grid }

/// Keep the server order. A two-cell inline continuation never consumes
/// a recommendation index or moves the refresh marker.
class RoseFeed extends StatelessWidget {
  const RoseFeed({
    super.key,
    required this.geometry,
    required this.length,
    required this.marker,
    required this.loadMore,
    required this.markerTile,
    required this.inline,
    required this.itemBuilder,
  });
  final DiscoveryGeometry geometry;
  final int length;
  final int? marker;
  final VoidCallback loadMore;
  final Widget markerTile;
  final Widget? inline;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context);
    final g = geometry;
    final count = length + (marker == null ? 0 : 1);
    final divider = marker?.clamp(0, length);
    final leading = inline == null
        ? 0
        : math.min(count, math.max(0, g.columns - 2));
    final height =
        g.cardWidth / g.ratio +
        14 +
        scale.scale(15) * 44 / 15 +
        scale.scale(13) * 20 / 13;
    Widget tile(BuildContext context, int slot) {
      if (slot == divider) return markerTile;
      final i = divider != null && slot > divider ? slot - 1 : slot;
      if (i == length - 1) loadMore();
      return itemBuilder(context, i);
    }

    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: g.margin),
      sliver: SliverMainAxisGroup(
        slivers: [
          if (inline != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: leading > 0 ? height : 0,
                        ),
                        child: inline!,
                      ),
                    ),
                    for (var i = 0; i < leading; i++) ...[
                      SizedBox(width: g.gap),
                      SizedBox(
                        width: g.cardWidth,
                        height: height,
                        child: tile(context, i),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          SliverGrid.builder(
            key: const ValueKey('discovery-grid'),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: g.columns,
              mainAxisExtent: height,
              crossAxisSpacing: g.gap,
              mainAxisSpacing: 24,
            ),
            itemCount: count - leading,
            itemBuilder: (context, i) => tile(context, i + leading),
          ),
        ],
      ),
    );
  }
}

class DiscoveryToggle extends StatelessWidget {
  const DiscoveryToggle({
    super.key,
    required this.enabled,
    required this.onToggle,
  });
  final bool enabled;
  final VoidCallback onToggle;
  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    if (size.width < 960 ||
        size.height < 610 ||
        MediaQuery.highContrastOf(context) ||
        MediaQuery.textScalerOf(context).scale(14) > 18) {
      return const SizedBox.shrink();
    }
    final wide = size.width >= 1080;
    final label = enabled ? '纯网格' : '显示精选';
    final icon = Icon(
      enabled ? Icons.grid_view_rounded : Icons.view_quilt_outlined,
      size: 17,
    );
    if (!wide) {
      return IconButton(tooltip: label, onPressed: onToggle, icon: icon);
    }
    return TextButton.icon(
      style: TextButton.styleFrom(
        foregroundColor: ColorScheme.of(context).onSurfaceVariant,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      icon: icon,
      onPressed: onToggle,
      label: Text(label, style: const TextStyle(fontSize: 13)),
    );
  }
}

/// Project the existing response. Only three indexes are kept, regardless of
/// how many pages are loaded. Never elevate items across a refresh boundary.
class DiscoveryPlan {
  DiscoveryPlan(
    this.length, {
    required int? marker,
    required bool featured,
    required bool Function(int) eligible,
  }) : marker = marker?.clamp(0, length) {
    if (!featured || length < 4) return;
    final end = math.min(6, math.min(length - 1, this.marker ?? length));
    for (var i = 0; i < end && picks.length < 3; i++) {
      if (eligible(i)) picks.add(i);
    }
    if (picks.length < 3) picks.clear();
  }
  final int length;
  final int? marker;
  final picks = <int>[];
  int get count => length - picks.length + (marker == null ? 0 : 1);
  int get loadAt => count - (marker == length ? 2 : 1);
  int? source(int slot) {
    var index = slot;
    if (marker case final m?) {
      final divider = m - picks.length;
      if (slot == divider) return null;
      if (slot > divider) index--;
    }
    for (final pick in picks) {
      if (pick <= index) index++;
    }
    return index;
  }

  // An async menu can complete after a refresh or a different removal.
  static int? remove(List<dynamic> items, Object item, int? marker) {
    final index = items.indexWhere((it) => identical(it, item));
    if (index < 0) return marker;
    items.removeAt(index);
    return marker != null && index < marker ? marker - 1 : marker;
  }
}

class DiscoveryFeed extends StatelessWidget {
  const DiscoveryFeed({
    super.key,
    required this.length,
    required this.marker,
    required this.featured,
    required this.eligible,
    required this.maxWidth,
    required this.loadMore,
    required this.markerTile,
    required this.itemBuilder,
  });
  final int length;
  final int? marker;
  final bool featured;
  final bool Function(int) eligible;
  final double maxWidth;
  final VoidCallback loadMore;
  final Widget markerTile;
  final Widget Function(BuildContext, int, DiscoveryLayout) itemBuilder;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context);
    final title = scale.scale(14);
    return SliverLayoutBuilder(
      builder: (context, c) {
        final width = c.crossAxisExtent;
        final show =
            featured &&
            width >= 880 &&
            c.viewportMainAxisExtent >= 510 &&
            title <= 18 &&
            !MediaQuery.highContrastOf(context);
        final plan = DiscoveryPlan(
          length,
          marker: marker,
          featured: show,
          eligible: eligible,
        );
        final height = math.max((width * .18).clamp(206.0, 268.0), title * 13);
        return SliverMainAxisGroup(
          slivers: [
            if (plan.picks.isNotEmpty)
              SliverToBoxAdapter(
                child: SizedBox(
                  height: height + 22,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 22),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: itemBuilder(
                            context,
                            plan.picks[0],
                            DiscoveryLayout.feature,
                          ),
                        ),
                        const SizedBox(width: 16),
                        SizedBox(
                          width: (width * .35).clamp(320.0, 550.0),
                          child: Column(
                            children: [
                              Expanded(
                                child: itemBuilder(
                                  context,
                                  plan.picks[1],
                                  DiscoveryLayout.pick,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Expanded(
                                child: itemBuilder(
                                  context,
                                  plan.picks[2],
                                  DiscoveryLayout.pick,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            SliverGrid.builder(
              key: const ValueKey('discovery-grid'),
              gridDelegate: WindowsVideoGrid(
                maxWidth: maxWidth,
                detailsHeight: title * 2.8 + scale.scale(12) * 1.5 + 19,
                aspectRatio: 16 / 9,
              ),
              itemCount: plan.count,
              itemBuilder: (context, slot) {
                final i = plan.source(slot);
                if (i == null) return markerTile;
                if (slot == plan.loadAt) loadMore();
                return itemBuilder(context, i, DiscoveryLayout.grid);
              },
            ),
          ],
        );
      },
    );
  }
}

class DiscoveryCard extends StatefulWidget {
  const DiscoveryCard({
    super.key,
    required this.layout,
    required this.title,
    required this.author,
    required this.cover,
    required this.onOpen,
    this.onLater,
    this.onContext,
    this.onLongPress,
    this.views,
    this.comments,
    this.duration,
    this.date,
    this.badge,
    this.menu,
  });
  final DiscoveryLayout layout;
  final String title, author;
  final String? views, comments, duration, date, badge;
  final Widget cover;
  final Widget? menu;
  final VoidCallback onOpen;
  final VoidCallback? onLater, onLongPress;
  final GestureTapUpCallback? onContext;

  @override
  State<DiscoveryCard> createState() => _DiscoveryCardState();
}

class _DiscoveryCardState extends State<DiscoveryCard> {
  final _titleKey = GlobalKey();
  bool _hint = false;
  final _tooltip = GlobalKey<TooltipState>();
  bool _focused = false;
  void _onFocus(bool active) {
    setState(() => _focused = active);
    if (!active) {
      if (_hint && mounted) setState(() => _hint = false);
      return;
    }
    if (FocusManager.instance.highlightMode != FocusHighlightMode.traditional) {
      return;
    }
    _checkTitle();
    if (_hint) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _focused) _tooltip.currentState?.ensureTooltipVisible();
      });
    }
  }

  @override
  void didUpdateWidget(DiscoveryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.title != oldWidget.title || widget.layout != oldWidget.layout) {
      _hint = false;
    }
  }

  // Enter also fires when a feed loads under a stationary cursor. Wait for
  // actual motion and inspect the laid-out title without measuring it twice.
  void _checkTitle() {
    final text = _titleKey.currentContext?.findRenderObject();
    final clipped = text is RenderParagraph && text.didExceedMaxLines;
    if (_hint != clipped) setState(() => _hint = clipped);
  }

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final label = Semantics(label: widget.title, button: true);
    final hero = widget.layout == DiscoveryLayout.feature;
    final shape = BorderRadius.circular(hero ? 16 : 7);
    void showContextMenu() {
      final box = context.findRenderObject() as RenderBox;
      final center = box.size.center(Offset.zero);
      widget.onContext?.call(
        TapUpDetails(
          globalPosition: box.localToGlobal(center),
          localPosition: center,
          kind: PointerDeviceKind.mouse,
        ),
      );
    }

    return Material(
      color: widget.layout == DiscoveryLayout.pick
          ? colors.surfaceContainerLow
          : Colors.transparent,
      borderRadius: shape,
      child: Stack(
        fit: StackFit.expand,
        children: [
          switch (widget.layout) {
            DiscoveryLayout.feature => _feature(context),
            DiscoveryLayout.pick => _pick(context),
            DiscoveryLayout.grid => _grid(context),
          },
          Positioned.fill(
            child: Material(
              color: Colors.transparent,
              child: CallbackShortcuts(
                bindings: {
                  if (widget.onContext != null) ...{
                    const SingleActivator(LogicalKeyboardKey.contextMenu):
                        showContextMenu,
                    const SingleActivator(
                      LogicalKeyboardKey.f10,
                      shift: true,
                    ): showContextMenu,
                  },
                },
                child: InkWell(
                  borderRadius: shape,
                  onTap: widget.onOpen,
                  onFocusChange: _onFocus,
                  onSecondaryTapUp: widget.onContext,
                  onLongPress: widget.onLongPress,
                  hoverColor: (hero ? Colors.white : colors.primary).withValues(
                    alpha: .075,
                  ),
                  focusColor: colors.primary.withValues(alpha: .20),
                  child: MouseRegion(
                    onHover: (_) => _checkTitle(),
                    onExit: (_) {
                      if (_hint && !_focused) setState(() => _hint = false);
                    },
                    child: _hint
                        ? Tooltip(
                            key: _tooltip,
                            message: widget.title,
                            constraints: const BoxConstraints(maxWidth: 340),
                            waitDuration: const Duration(milliseconds: 600),
                            preferBelow: false,
                            verticalOffset: 46,
                            excludeFromSemantics: true,
                            triggerMode: TooltipTriggerMode.manual,
                            child: label,
                          )
                        : label,
                  ),
                ),
              ),
            ),
          ),
          if (_focused && widget.layout == DiscoveryLayout.grid)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  key: const Key('discovery-focus'),
                  decoration: BoxDecoration(
                    borderRadius: shape,
                    border: Border.all(
                      color: MediaQuery.highContrastOf(context)
                          ? colors.onSurface
                          : DeskSurface.focus(colors),
                      width: 2,
                    ),
                  ),
                ),
              ),
            ),
          if (hero) Positioned(left: 20, bottom: 18, child: _actions(context)),
          if (widget.menu != null)
            Positioned(
              right: hero
                  ? 10
                  : widget.layout == DiscoveryLayout.pick
                  ? 5
                  : 0,
              top: hero ? 10 : null,
              bottom: hero
                  ? null
                  : widget.layout == DiscoveryLayout.pick
                  ? 6
                  : 0,
              width: 30,
              height: widget.layout == DiscoveryLayout.grid ? 24 : 30,
              child: hero
                  ? Material(
                      color: colors.surface,
                      shape: const CircleBorder(),
                      child: widget.menu,
                    )
                  : widget.menu!,
            ),
        ],
      ),
    );
  }

  Widget _actions(BuildContext context) {
    final compact = MediaQuery.textScalerOf(context).scale(14) > 15;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        FilledButton.icon(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 36),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            backgroundColor: const Color(0xffe4edff),
            foregroundColor: const Color(0xff122748),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(9),
            ),
          ),
          onPressed: widget.onOpen,
          icon: const Icon(Icons.play_arrow_rounded, size: 19),
          label: const Text(
            '立即观看',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
        ),
        if (widget.onLater != null) ...[
          const SizedBox(width: 8),
          if (compact)
            IconButton(
              onPressed: widget.onLater,
              tooltip: '稍后再看',
              icon: const Icon(Icons.watch_later_outlined, color: Colors.white),
            )
          else
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 36),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                backgroundColor: const Color(0x24293754),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                side: const BorderSide(color: Colors.white38),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
              onPressed: widget.onLater,
              icon: const Icon(Icons.schedule, size: 16),
              label: const Text('稍后再看', style: TextStyle(fontSize: 13)),
            ),
        ],
      ],
    );
  }

  Widget _feature(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(16),
    child: LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        final ink = ColorScheme.of(context).brightness == Brightness.dark
            ? const Color(0xff1b2944)
            : const Color(0xff1a3053);
        return Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: ink),
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: w * .596,
              child: widget.cover,
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    ink,
                    ink,
                    ink.withValues(alpha: .93),
                    ink.withValues(alpha: 0),
                  ],
                  stops: const [0, .404, .465, .70],
                ),
              ),
            ),
            Positioned(
              left: 20,
              top: 16,
              bottom: 60,
              width: w * .465 - 24,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.auto_awesome_outlined,
                        color: Color(0xffbdd3ff),
                        size: 16,
                      ),
                      SizedBox(width: 7),
                      Text(
                        '为你推荐',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.2,
                          color: Color(0xffc6d9ff),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    widget.title,
                    key: _titleKey,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: w >= 760 ? 24 : 20,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    [
                      if (widget.author.isNotEmpty) widget.author,
                      if (widget.views != null) '${widget.views} 播放',
                      ?widget.duration,
                    ].join('  ·  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xffdae4f6),
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                  const Spacer(),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget _thumb({bool stats = false}) => ClipRRect(
    borderRadius: BorderRadius.circular(10),
    child: Stack(
      fit: StackFit.expand,
      children: [
        widget.cover,
        if (widget.duration != null || stats) ...[
          const Positioned(
            left: 0,
            bottom: 0,
            right: 0,
            height: 42,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Color(0xc9000000)],
                ),
              ),
            ),
          ),
          Positioned(
            left: 8,
            right: 8,
            bottom: 6,
            child: DefaultTextStyle.merge(
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: stats
                        ? FittedBox(
                            alignment: Alignment.centerLeft,
                            fit: BoxFit.scaleDown,
                            child: Row(
                              children: [
                                if (widget.views != null) ...[
                                  const Icon(
                                    Icons.play_circle_outline_rounded,
                                    size: 14,
                                    color: Colors.white,
                                    semanticLabel: '播放',
                                  ),
                                  const SizedBox(width: 3),
                                  Text(widget.views!),
                                ],
                                if (widget.comments != null) ...[
                                  const SizedBox(width: 10),
                                  const Icon(
                                    Icons.subtitles_outlined,
                                    size: 14,
                                    color: Colors.white,
                                    semanticLabel: '弹幕',
                                  ),
                                  const SizedBox(width: 3),
                                  Text(widget.comments!),
                                ],
                              ],
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                  if (widget.duration != null)
                    Text(widget.duration!, maxLines: 1),
                ],
              ),
            ),
          ),
        ],
      ],
    ),
  );

  Widget _title(BuildContext context) => Text(
    widget.title,
    key: _titleKey,
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      color: ColorScheme.of(context).onSurface,
      fontWeight: FontWeight.w600,
      height: 1.35,
      fontSize: 14,
    ),
  );

  Widget _details(BuildContext context, {bool side = false}) {
    final meta = [
      if (widget.author.isNotEmpty) widget.author,
      if (side && widget.views != null) '${widget.views} 播放',
      if (!side && widget.date != null) widget.date!,
    ].join(' · ');
    final colors = ColorScheme.of(context);
    return Padding(
      padding: EdgeInsets.only(right: widget.menu != null ? 29 : 0),
      child: Row(
        children: [
          if (widget.badge != null)
            Flexible(
              flex: 2,
              fit: FlexFit.loose,
              child: Padding(
                padding: const EdgeInsets.only(right: 5),
                child: Text(
                  widget.badge!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.onSecondaryContainer,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          Expanded(
            flex: 3,
            child: Text(
              meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.onSurfaceVariant,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _grid(BuildContext context) {
    final colors = ColorScheme.of(context);
    final scale = MediaQuery.textScalerOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(7),
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(
                  color: colors.surfaceContainerLow,
                  child: widget.cover,
                ),
                if (widget.badge != null && widget.badge!.isNotEmpty)
                  Positioned(
                    top: 6,
                    left: 6,
                    right: 6,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.surface.withValues(alpha: .94),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 2,
                          ),
                          child: Text(
                            widget.badge!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.onSurface,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: scale.scale(15) * 44 / 15,
          child: Text(
            widget.title,
            key: _titleKey,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.onSurface,
              fontSize: 15,
              height: 22 / 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: scale.scale(13) * 20 / 13,
          child: Padding(
            padding: EdgeInsets.only(right: widget.menu == null ? 0 : 34),
            child: VideoMetadata(
              author: widget.author,
              views: widget.views,
              duration: widget.duration,
            ),
          ),
        ),
      ],
    );
  }

  Widget _pick(BuildContext context) => Padding(
    padding: const EdgeInsets.all(8),
    child: Row(
      children: [
        Flexible(
          flex: 4,
          child: AspectRatio(aspectRatio: 16 / 9, child: _thumb()),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 6,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _title(context),
              const SizedBox(height: 6),
              _details(context, side: true),
            ],
          ),
        ),
      ],
    ),
  );
}
