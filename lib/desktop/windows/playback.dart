import 'dart:math' show min, max;

import 'package:PiliPlus/desktop/windows/keys.dart';
import 'package:PiliPlus/desktop/windows/surface.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Below an offline video, show the active entry. Keep the queue and its
/// scroll controller mounted just once in the side panel.
class WindowsLocalIntro extends StatelessWidget {
  const WindowsLocalIntro({
    super.key,
    required this.title,
    required this.details,
    required this.menu,
  });
  final String title;
  final List<String> details;
  final Widget menu;
  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    return SingleChildScrollView(
      primary: false,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                SelectableText(
                  title,
                  style: TextStyle(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w600,
                    fontSize: 20,
                    height: 1.36,
                  ),
                ),
                Text(
                  details.where((s) => s.isNotEmpty).join('   ·   '),
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.55,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          menu,
        ],
      ),
    );
  }
}

/// Both side panels stay mounted when the video takes over the window.
class WindowsPlayback extends StatefulWidget {
  const WindowsPlayback({
    super.key,
    required this.player,
    required this.intro,
    required this.panel,
    required this.fullScreen,
    this.theater = true,
    this.title,
    this.controls,
  });

  final Widget player;
  final Widget intro;
  final Widget panel;
  final bool fullScreen;
  final bool theater;
  final Widget? title, controls;

  @override
  State<WindowsPlayback> createState() => WindowsPlaybackState();
}

class WindowsPlaybackState extends State<WindowsPlayback> {
  final _scope = FocusScopeNode(debugLabel: 'Desktop playback');

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_onRouteShortcut);
    // The outer PlayerFocus also asks for initial focus. Settle on the inner
    // scope once, so playback keys can still bubble to the original player.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          ModalRoute.isCurrentOf(context) != false &&
          !_scope.hasFocus &&
          !WindowsKeys.editing) {
        _scope.requestFocus();
      }
    });
  }

  FocusNode? _beforeFullScreen;
  FocusNode? _beforePanel;
  final _interaction = FocusNode(
    skipTraversal: true,
    debugLabel: 'Interaction panel',
  );

  @override
  void didUpdateWidget(WindowsPlayback oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_cinema || oldWidget.fullScreen == widget.fullScreen) return;
    if (widget.fullScreen) {
      final previous = FocusManager.instance.primaryFocus;
      _beforeFullScreen =
          previous != null && previous.ancestors.contains(_scope)
          ? previous
          : null;
      return;
    }
    final target = _beforeFullScreen;
    _beforeFullScreen = null;
    if (target == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          widget.fullScreen ||
          ModalRoute.isCurrentOf(context) != true ||
          WindowsKeys.editing ||
          target.context?.mounted != true ||
          !target.canRequestFocus ||
          !target.ancestors.contains(_scope)) {
        return;
      }
      target.requestFocus();
    });
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_onRouteShortcut);
    _interaction.dispose();
    _scope.dispose();
    super.dispose();
  }

  // Ctrl+B belongs to the active video route, not its current focus subtree.
  // Never consume the shortcut in an editor, covered route or fullscreen.
  KeyEventResult _onRouteShortcut(KeyEvent event) {
    if (event is! KeyDownEvent ||
        !const SingleActivator(
          LogicalKeyboardKey.keyB,
          control: true,
        ).accepts(event, HardwareKeyboard.instance) ||
        !mounted ||
        widget.fullScreen ||
        ModalRoute.isCurrentOf(context) != true ||
        !WindowsKeys.routeActive(context) ||
        WindowsKeys.editing) {
      return KeyEventResult.ignored;
    }
    _toggle(fromKeyboard: true);
    return KeyEventResult.handled;
  }

  double? _preferredWidth;
  bool get _cinema => widget.theater && widget.controls != null;
  late bool _collapsed = _cinema;
  bool _overlayOpen = false;
  bool _narrow = false;
  bool _hover = false;
  bool _dragging = false;

  void revealPanel() {
    if (_narrow && !_cinema) {
      if (!_overlayOpen) setState(() => _overlayOpen = true);
    } else if (_collapsed) {
      setState(() => _collapsed = false);
    }
  }

  void _toggle({bool fromKeyboard = false}) {
    final enter = _cinema && _collapsed && fromKeyboard;
    final restore = _cinema && !_collapsed ? _beforePanel : null;
    _beforePanel = enter ? FocusManager.instance.primaryFocus : null;
    setState(() {
      if (_narrow && !_cinema) {
        _overlayOpen = !_overlayOpen;
      } else {
        _collapsed = !_collapsed;
      }
    });
    if (!enter && restore == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          widget.fullScreen ||
          ModalRoute.isCurrentOf(context) != true ||
          WindowsKeys.editing) {
        return;
      }
      if (enter && !_collapsed) {
        final target = _interaction.traversalDescendants.firstOrNull;
        (target ?? _interaction).requestFocus();
      } else if (_collapsed &&
          restore != null &&
          restore.context?.mounted == true &&
          restore.canRequestFocus &&
          restore.ancestors.contains(_scope)) {
        restore.requestFocus();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.theater
        ? DeskSurface.theme(context, cinema: _cinema)
        : Theme.of(context);
    final colors = style.colorScheme;
    final full = widget.fullScreen;
    return Theme(
      data: style,
      child: Material(
        color: colors.surface,
        child: FocusScope(
          node: _scope,
          onKeyEvent: (_, event) {
            if (full || WindowsKeys.editing || event is! KeyDownEvent) {
              return KeyEventResult.ignored;
            }
            if (event.logicalKey == LogicalKeyboardKey.escape &&
                _narrow &&
                (_cinema ? !_collapsed : _overlayOpen)) {
              _toggle();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final height = constraints.maxHeight;
              if (_cinema) return _stage(width, height, colors, full);
              _narrow = width < 900;
              final hidden = full || (_narrow ? !_overlayOpen : _collapsed);
              final overlay = _narrow && !hidden;
              final maxPanel = (width - 540).clamp(360.0, 560.0).toDouble();
              // Narrow overlays must leave room for the mouse-accessible close
              // button, including when app scaling reduces the logical width.
              final panelWidth = _narrow
                  ? (width - 40).clamp(0.0, 360.0).toDouble()
                  : (_preferredWidth ?? width * (widget.theater ? 0.27 : 0.31))
                        .clamp(360.0, maxPanel)
                        .toDouble();
              final framed =
                  widget.theater && !hidden && !_narrow && width >= 1080;
              final gap = framed ? 12.0 : 0.0;
              final inset = hidden || _narrow ? 0.0 : panelWidth + gap;
              final introHeight =
                  (height - gap - (width - inset - gap * 2) * 9 / 16)
                      .clamp(height * .18, height * .40)
                      .toDouble();
              return Stack(
                children: [
                  Positioned(
                    left: gap,
                    right: inset + gap,
                    top: gap,
                    bottom: full ? 0 : introHeight,
                    child: ExcludeFocus(
                      excluding: overlay,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(gap),
                        clipBehavior: framed ? Clip.antiAlias : Clip.none,
                        child: ColoredBox(
                          color: Colors.black,
                          child: widget.player,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: inset,
                    bottom: 0,
                    height: introHeight,
                    child: ExcludeFocus(
                      excluding: full || overlay,
                      child: Offstage(
                        offstage: full,
                        child: Padding(
                          padding: EdgeInsets.only(
                            right: 44 + gap,
                            left: gap,
                            top: gap / 2,
                          ),
                          child: widget.intro,
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: Offstage(
                      offstage: !overlay,
                      child: GestureDetector(
                        onTap: _toggle,
                        child: const ColoredBox(color: Colors.black38),
                      ),
                    ),
                  ),
                  Positioned(
                    right: gap,
                    top: gap,
                    bottom: gap,
                    width: panelWidth,
                    child: ExcludeFocus(
                      excluding: hidden,
                      child: Offstage(
                        offstage: hidden,
                        child: Material(
                          color: widget.theater
                              ? colors.surfaceContainerLow
                              : colors.surface,
                          borderRadius: BorderRadius.circular(gap),
                          clipBehavior: framed ? Clip.antiAlias : Clip.none,
                          elevation: overlay ? 8 : 0,
                          child: widget.panel,
                        ),
                      ),
                    ),
                  ),
                  if (!hidden && !_narrow)
                    Positioned(
                      right: inset - 5 + gap / 2,
                      width: 10,
                      top: 0,
                      bottom: 0,
                      child: _divider(
                        colors,
                        panelWidth,
                        maxPanel,
                        height,
                        framed,
                      ),
                    ),
                  // Keep the toggle below the video, or in the overlay scrim.
                  if (!full)
                    Positioned(
                      right: overlay ? panelWidth : inset + 5 + gap,
                      top: overlay ? 8 : height - introHeight + 4,
                      width: 36,
                      height: 36,
                      child: IconButton.filledTonal(
                        padding: EdgeInsets.zero,
                        tooltip: hidden ? '展开侧栏 (Ctrl+B)' : '收起侧栏 (Ctrl+B)',
                        onPressed: _toggle,
                        icon: Icon(
                          overlay
                              ? Icons.close
                              : hidden
                              ? Icons.chevron_left
                              : Icons.chevron_right,
                          size: 20,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _divider(
    ColorScheme colors,
    double panelWidth,
    double maxPanel,
    double height,
    bool framed,
  ) {
    final hot = _hover || _dragging;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: () => setState(() => _preferredWidth = null),
        onHorizontalDragStart: (_) => setState(() => _dragging = true),
        onHorizontalDragEnd: (_) => setState(() => _dragging = false),
        onHorizontalDragCancel: () => setState(() => _dragging = false),
        onHorizontalDragUpdate: (event) => setState(() {
          _preferredWidth = (panelWidth - event.delta.dx)
              .clamp(360.0, maxPanel)
              .toDouble();
        }),
        child: VerticalDivider(
          thickness: hot || framed ? 3 : 1,
          indent: framed && !hot ? (height * .5 - 26).clamp(0.0, height) : 0,
          endIndent: framed && !hot ? (height * .5 - 26).clamp(0.0, height) : 0,
          color: hot ? colors.primary : colors.outlineVariant,
        ),
      ),
    );
  }

  // Keep the three stateful regions in fixed Stack slots. Only constraints
  // change on panel toggles, Snap, full screen and the return from PiP.
  Widget _stage(double width, double height, ColorScheme c, bool full) {
    _narrow = width <= 960;
    final split = !full && !_collapsed && !_narrow;
    final below = !full && !_collapsed && _narrow;
    final maxPanel = (width - 560).clamp(360.0, 560.0);
    final panelWidth = (_preferredWidth ?? 384.0).clamp(360.0, maxPanel);
    final viewport = split ? width - panelWidth : width;
    final bar = full
        ? 0.0
        : min(height * .22, (height * .13).clamp(36.0, 48.0));
    final transport = full
        ? 0.0
        : min(height * .30, (height * .17).clamp(52.0, 60.0));
    final available = max(0.0, height - bar - transport);
    final target = below ? available - min(204.0, available * .42) : available;
    final frameHeight = full ? height : min(target, viewport * 9 / 16);
    final frameWidth = full ? width : min(viewport, frameHeight * 16 / 9);
    final end = bar + frameHeight + transport;
    final details = max(0.0, height - end);
    final compact =
        width < 720 || MediaQuery.textScalerOf(context).scale(14) > 18;
    return Stack(
      children: [
        Positioned(
          left: (viewport - frameWidth) / 2,
          top: bar,
          width: frameWidth,
          height: frameHeight,
          child: ColoredBox(color: Colors.black, child: widget.player),
        ),
        Positioned(
          left: 0,
          width: width,
          top: 0,
          height: full ? 48 : bar,
          child: ExcludeFocus(
            excluding: full,
            child: Offstage(
              offstage: full,
              child: Row(
                children: [
                  Expanded(child: widget.title ?? const SizedBox.shrink()),
                  Tooltip(
                    message: _collapsed ? '展开侧栏 (Ctrl+B)' : '收起侧栏 (Ctrl+B)',
                    child: TextButton(
                      onPressed: _toggle,
                      style: TextButton.styleFrom(
                        foregroundColor: c.onSurface,
                        minimumSize: const Size(36, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ).copyWith(side: DeskSurface.outline(context, c)),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.vertical_split_outlined, size: 18),
                          if (!compact) ...[
                            const SizedBox(width: 8),
                            Text(
                              _collapsed ? '展开互动区' : '收起互动区',
                              style: const TextStyle(fontSize: 13),
                            ),
                            const SizedBox(width: 10),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                border: Border.all(color: c.outlineVariant),
                                color: c.surfaceContainerHigh,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                child: Text(
                                  'Ctrl + B',
                                  style: TextStyle(fontSize: 11),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          top: bar + frameHeight,
          left: 0,
          width: viewport,
          height: full ? 60 : transport,
          child: ExcludeFocus(
            excluding: full,
            child: Offstage(
              offstage: full,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  trackGap: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  inactiveTrackColor: c.surfaceContainerHighest,
                  activeTrackColor: c.primary,
                  thumbColor: c.primary,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 5,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 10,
                  ),
                ),
                child: widget.controls!,
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          width: viewport,
          top: end,
          height: max(144.0, details),
          child: ExcludeFocus(
            excluding: full || below || details < 144,
            child: Offstage(
              offstage: full || below || details < 144,
              child: widget.intro,
            ),
          ),
        ),
        Positioned(
          right: 0,
          top: below ? end : bar,
          width: _narrow ? width : panelWidth,
          height: below ? details : max(0.0, height - bar),
          child: ExcludeFocus(
            excluding: _collapsed || full,
            child: Offstage(
              offstage: _collapsed || full,
              child: Material(
                color: c.surfaceContainerLow,
                child: Focus(focusNode: _interaction, child: widget.panel),
              ),
            ),
          ),
        ),
        if (split)
          Positioned(
            top: bar,
            bottom: 0,
            right: panelWidth - 5,
            width: 10,
            child: _divider(c, panelWidth, maxPanel, height - bar, false),
          ),
      ],
    );
  }
}
