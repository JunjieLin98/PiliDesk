import 'package:PiliPlus/desktop/windows/keys.dart';
import 'package:PiliPlus/desktop/windows/surface.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

typedef DesktopLink = ({
  String label,
  Widget icon,
  VoidCallback onTap,
});

// Decline the binding itself while editing. A no-op CallbackShortcuts
// callback would still consume the key before the Windows IME can see it.
class _NavigationKey extends SingleActivator {
  const _NavigationKey.search(this.search)
    : super(LogicalKeyboardKey.keyK, control: true, includeRepeats: false);
  const _NavigationKey.back()
    : search = null,
      super(LogicalKeyboardKey.arrowLeft, alt: true, includeRepeats: false);
  final FocusNode? search;
  @override
  bool accepts(KeyEvent event, HardwareKeyboard state) =>
      super.accepts(event, state) &&
      !WindowsKeys.composing &&
      (!WindowsKeys.editing || search?.hasFocus == true);
}

class _RefreshKey extends SingleActivator {
  const _RefreshKey(this.mainSearch)
    : super(LogicalKeyboardKey.f5, includeRepeats: false);

  final FocusNode? mainSearch;

  @override
  bool accepts(KeyEvent event, HardwareKeyboard state) =>
      super.accepts(event, state) &&
      !WindowsKeys.composing &&
      (!WindowsKeys.editing || mainSearch?.hasFocus == true);
}

/// Keep the same page subtree mounted as the rail expands and contracts.
class WindowsShell extends StatefulWidget {
  const WindowsShell({
    super.key,
    required this.pages,
    required this.selected,
    required this.library,
    required this.openSettings,
    required this.search,
    required this.searchFocus,
    required this.submit,
    required this.refresh,
    this.refreshInPage = false,
    required this.account,
    required this.startCompact,
    this.labelCompact = false,
    this.initialExpanded,
    this.onExpansionChanged,
    this.activeSection,
    this.searchPage = false,
    required this.child,
  });

  final List<DesktopLink> pages;
  final int selected;
  final List<DesktopLink> library;
  final VoidCallback openSettings;
  final TextEditingController search;
  final FocusNode searchFocus;
  final VoidCallback submit;
  final VoidCallback? refresh;
  final bool refreshInPage;
  final bool labelCompact;
  final bool? initialExpanded;
  final ValueChanged<bool>? onExpansionChanged;
  final String? activeSection;
  final bool searchPage;
  final Widget account;
  final bool startCompact;
  final Widget child;

  @override
  State<WindowsShell> createState() => _WindowsShellState();
}

class _WindowsShellState extends State<WindowsShell> {
  late bool? _expanded = widget.initialExpanded;

  @override
  void didUpdateWidget(WindowsShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialExpanded != oldWidget.initialExpanded) {
      _expanded = widget.initialExpanded;
    }
  }

  Widget _searchBox(ColorScheme colors) => LayoutBuilder(
    builder: (context, bounds) {
      final wide =
          bounds.maxWidth >= 354 &&
          MediaQuery.textScalerOf(context).scale(13) < 19;
      final height =
          34.0 +
          (MediaQuery.textScalerOf(context).scale(14) - 14).clamp(0, 28) * 1.5;
      final outline = OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(color: colors.outlineVariant),
      );
      return TextField(
        controller: widget.search,
        focusNode: widget.searchFocus,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => widget.submit(),
        onTapOutside: (_) => widget.searchFocus.unfocus(),
        style: Theme.of(context).textTheme.bodyMedium,
        textAlignVertical: TextAlignVertical.center,
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: colors.surfaceContainerLowest,
          hintStyle: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14),
          hintText: wide ? '搜索视频、用户或链接' : '搜索',
          hintMaxLines: 1,
          border: outline,
          enabledBorder: outline,
          focusedBorder: outline.copyWith(
            borderSide: BorderSide(color: colors.primary, width: 1.5),
          ),
          suffixIconConstraints: BoxConstraints.tightFor(height: height),
          suffixIcon: ValueListenableBuilder(
            valueListenable: widget.search,
            builder: (context, value, _) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (value.text.isNotEmpty)
                  IconButton(
                    constraints: BoxConstraints.tightFor(
                      width: 34,
                      height: height,
                    ),
                    padding: EdgeInsets.zero,
                    tooltip: '清空搜索',
                    onPressed: () {
                      widget.search.clear();
                      widget.searchFocus.requestFocus();
                    },
                    icon: const Icon(Icons.close, size: 17),
                  )
                else if (wide)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLow,
                      border: Border.all(color: colors.outlineVariant),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Text(
                        'Ctrl+K',
                        style: TextStyle(
                          fontSize: 11,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                IconButton(
                  constraints: BoxConstraints.tightFor(
                    width: 38,
                    height: height,
                  ),
                  padding: EdgeInsets.zero,
                  tooltip: '搜索',
                  onPressed: widget.submit,
                  icon: const Icon(Icons.search, size: 20),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  void _focusSearch() {
    widget.searchFocus.requestFocus();
    widget.search.selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.search.text.length,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = DeskSurface.theme(context);
    final colors = theme.colorScheme;
    return Theme(
      data: theme,
      child: Material(
        color: colors.surface,
        child: CallbackShortcuts(
          bindings: {
            if (!widget.searchPage)
              _NavigationKey.search(widget.searchFocus): _focusSearch,
            if (widget.refresh != null)
              _RefreshKey(widget.selected >= 0 ? widget.searchFocus : null):
                  widget.refresh!,
            const _NavigationKey.back(): () {
              if (!WindowsKeys.editing && Navigator.canPop(context)) {
                Navigator.maybePop(context);
              }
            },
          },
          child: FocusScope(
            autofocus: true,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                final small = width < 600 || width / scale < 490;
                final wide = width >= 1020 && width / scale >= 880;
                final expanded = !small && (_expanded ?? !widget.startCompact);
                final icons = !expanded || width / scale >= 800;
                final height = 56.0 + (scale - 1).clamp(0, 2) * 16;
                final tabs = widget.pages.indexed
                    .where((e) => e.$2.label != '我的')
                    .toList();
                final active = widget.library.any(
                  (p) => p.label == widget.activeSection,
                );
                final library = [
                  ...widget.library,
                  (
                    label: '设置',
                    icon: const Icon(Icons.settings_outlined),
                    onTap: widget.openSettings,
                  ),
                ];
                Widget label(String name, Widget icon, bool selected) {
                  return Semantics(
                    selected: selected,
                    child: SizedBox(
                      height: height,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: wide ? 14 : 7,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (icons)
                                  IconTheme.merge(
                                    data: IconThemeData(
                                      size: 18,
                                      color: selected
                                          ? colors.primary
                                          : colors.onSurfaceVariant,
                                    ),
                                    child: icon,
                                  ),
                                if (icons && expanded) const SizedBox(width: 7),
                                if (expanded)
                                  Text(
                                    name,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: selected
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: selected
                                          ? colors.primary
                                          : colors.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (selected)
                            Positioned(
                              bottom: 0,
                              child: Container(
                                width: 26,
                                height: 3,
                                decoration: BoxDecoration(
                                  color: MediaQuery.highContrastOf(context)
                                      ? colors.primary
                                      : DeskSurface.mark(colors),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                }

                Widget menu(
                  List<DesktopLink> items,
                  Widget child,
                  String tooltip,
                ) => PopupMenuButton<int>(
                  tooltip: tooltip,
                  padding: EdgeInsets.zero,
                  position: PopupMenuPosition.under,
                  onSelected: (index) => items[index].onTap(),
                  itemBuilder: (_) => [
                    for (final (i, item) in items.indexed)
                      PopupMenuItem(
                        value: i,
                        height: 42,
                        child: Row(
                          children: [
                            IconTheme.merge(
                              data: const IconThemeData(size: 18),
                              child: item.icon,
                            ),
                            const SizedBox(width: 12),
                            Flexible(child: Text(item.label)),
                          ],
                        ),
                      ),
                  ],
                  child: child,
                );
                final centerSearch =
                    width >= 1240 &&
                    scale <= 1.1 &&
                    (!expanded || width / scale >= 1280);
                final searchWidth =
                    (width * (width >= 1240 && width < 1380 ? .28 : .31)).clamp(
                      360.0,
                      492.0,
                    );
                return Column(
                  children: [
                    Container(
                      height: height,
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerLow,
                        border: Border(
                          bottom: BorderSide(color: colors.outlineVariant),
                        ),
                      ),
                      padding: EdgeInsets.symmetric(
                        horizontal: wide
                            ? 24
                            : small
                            ? 4
                            : 12,
                      ),
                      child: Material(
                        color: Colors.transparent,
                        child: Row(
                          children: [
                            // The centered layout reserves a minimum, not
                            // a hard maximum. Localized labels may need more
                            // room; the flexible search absorbs that growth.
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                minWidth: centerSearch
                                    ? (width - searchWidth) / 2 - 24
                                    : 0,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (!small) ...[
                                    Tooltip(
                                      message: expanded ? '收起导航' : '展开导航',
                                      child: InkWell(
                                        onTap: () {
                                          setState(() => _expanded = !expanded);
                                          widget.onExpansionChanged?.call(
                                            !expanded,
                                          );
                                        },
                                        borderRadius: BorderRadius.circular(5),
                                        child: Padding(
                                          padding: const EdgeInsets.all(8),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const DeskMark(),
                                              if (wide) ...[
                                                const SizedBox(width: 9),
                                                const SizedBox(
                                                  width: 78,
                                                  child: FittedBox(
                                                    alignment:
                                                        Alignment.centerLeft,
                                                    fit: BoxFit.scaleDown,
                                                    child: Text(
                                                      'PiliDesk',
                                                      style: TextStyle(
                                                        fontSize: 19,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        letterSpacing: -.5,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    SizedBox(width: wide ? 28 : 4),
                                  ],
                                  if (!small || width >= 390)
                                    for (final (i, p) in tabs)
                                      Tooltip(
                                        message: p.label,
                                        child: InkWell(
                                          onTap: p.onTap,
                                          child: label(
                                            p.label,
                                            p.icon,
                                            widget.selected == i,
                                          ),
                                        ),
                                      ),
                                  menu(
                                    [
                                      if (small && width < 390) ...widget.pages,
                                      ...library,
                                    ],
                                    label(
                                      '资料库',
                                      Icon(
                                        small && width < 390
                                            ? Icons.menu
                                            : Icons.library_books_outlined,
                                      ),
                                      active,
                                    ),
                                    '资料库与设置',
                                  ),
                                ],
                              ),
                            ),
                            if (!centerSearch) SizedBox(width: wide ? 24 : 6),
                            Expanded(
                              child: Align(
                                alignment: wide
                                    ? Alignment.centerLeft
                                    : Alignment.center,
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: wide ? searchWidth : 492,
                                  ),
                                  child: widget.searchPage
                                      ? Text(
                                          '搜索',
                                          style: theme.textTheme.titleMedium,
                                        )
                                      : _searchBox(colors),
                                ),
                              ),
                            ),
                            if (widget.refresh != null &&
                                !widget.refreshInPage &&
                                width >= 390)
                              IconButton(
                                tooltip: '刷新 (F5)',
                                onPressed: widget.refresh,
                                icon: const Icon(Icons.refresh, size: 19),
                              ),
                            if (wide)
                              for (final item in widget.library)
                                if (item.label == '离线缓存')
                                  IconButton(
                                    tooltip: item.label,
                                    onPressed: item.onTap,
                                    icon: IconTheme.merge(
                                      data: const IconThemeData(size: 19),
                                      child: item.icon,
                                    ),
                                  ),
                            SizedBox(width: small ? 2 : 8),
                            widget.account,
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: Material(
                        color: colors.surface,
                        clipBehavior: Clip.hardEdge,
                        child: LayoutBuilder(
                          builder: (context, bounds) => MediaQuery(
                            data: MediaQuery.of(context)
                                .copyWith(size: bounds.biggest),
                            child: widget.child,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Reuse the same guarded destinations as the top menu. The route app bar
/// remains responsible for back, search, and multi-selection.
class WindowsLibraryTitle extends StatelessWidget {
  const WindowsLibraryTitle(this.fallback, {super.key});
  final String fallback;
  @override
  Widget build(BuildContext context) {
    final shell = context.findAncestorWidgetOfExactType<WindowsShell>();
    if (shell == null || shell.activeSection == null) return Text(fallback);
    final c = ColorScheme.of(context);
    return LayoutBuilder(
      builder: (context, b) {
        final compact =
            b.maxWidth / MediaQuery.textScalerOf(context).scale(14) * 14 < 440;
        return Row(
          children: [
            Flexible(
              flex: compact ? 1 : 0,
              child: Text(
                shell.activeSection!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: compact ? 20 : 25,
                  height: 1.36,
                  fontWeight: FontWeight.w700,
                  color: c.onSurface,
                ),
              ),
            ),
            if (!compact) ...[
              const SizedBox(height: 16, child: VerticalDivider(width: 40)),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  primary: false,
                  child: Row(
                    children: [
                      for (final p in shell.library)
                        if (p.label != shell.activeSection)
                          TextButton(
                            onPressed: p.onTap,
                            style: TextButton.styleFrom(
                              foregroundColor: c.onSurfaceVariant,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                            ),
                            child: Text(
                              p.label,
                              style: const TextStyle(fontSize: 15),
                            ),
                          ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Keep protected pages unmounted until the user has signed in.
class WindowsAccountGate extends StatelessWidget {
  const WindowsAccountGate({
    super.key,
    required this.section,
    required this.signedIn,
    required this.onLogin,
    required this.child,
    this.showBack = false,
  });
  final String section;
  final bool signedIn;
  final VoidCallback onLogin;
  final Widget child;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    if (signedIn) return child;
    final theme = Theme.of(context);
    return Column(
      children: [
        if (showBack)
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 76),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  const BackButton(),
                  const SizedBox(width: 12),
                  Expanded(child: WindowsLibraryTitle(section)),
                ],
              ),
            ),
          ),
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.account_circle_outlined,
                    size: 48,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: 16),
                  Text('登录后查看$section', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 18),
                  FilledButton(onPressed: onLogin, child: const Text('去登录')),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
