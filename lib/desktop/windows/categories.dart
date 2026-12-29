import 'package:PiliPlus/desktop/windows/panes.dart';
import 'package:material_ui/material_ui.dart';

/// Use the same TabController, labels and callbacks for list and tab navigation.
/// Only the navigation changes orientation. The content stays in one slot.
class DesktopCategories extends StatelessWidget {
  const DesktopCategories({
    super.key,
    required this.desktop,
    required this.tabs,
    required this.content,
    this.banner,
    this.alignment = CrossAxisAlignment.center,
  });

  final bool desktop;
  final TabBar tabs;
  final Widget content;
  final Widget? banner;
  final CrossAxisAlignment alignment;

  Widget _label(Widget label) {
    if (label is Tab && label.icon == null) {
      if (label.text case final text?) {
        return Text(text, maxLines: 1, overflow: TextOverflow.ellipsis);
      }
      return label.child ?? label;
    }
    return label;
  }

  Widget _body(bool split) => Column(
    crossAxisAlignment: alignment,
    children: [
      ?banner,
      if (!split) tabs,
      Expanded(key: const ValueKey('category-content'), child: content),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final controller = tabs.controller;
    if (!desktop || controller == null || tabs.tabs.length <= 1) {
      return _body(false);
    }
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return WindowsPanes(
      sidebarWidth: 168,
      minContentWidth: 720,
      sidebar: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(8),
          children: [
            for (final (index, label) in tabs.tabs.indexed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Semantics(
                  selected: controller.index == index,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      alignment: Alignment.centerLeft,
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      textStyle: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 13,
                      ),
                      foregroundColor: controller.index == index
                          ? colors.primary
                          : colors.onSurfaceVariant,
                      backgroundColor: controller.index == index
                          ? colors.primary.withValues(alpha: .08)
                          : null,
                      shape: const RoundedRectangleBorder(
                        borderRadius: BorderRadius.all(Radius.circular(8)),
                      ),
                    ),
                    onPressed: () {
                      controller.animateTo(index);
                      tabs.onTap?.call(index);
                    },
                    child: _label(label),
                  ),
                ),
              ),
          ],
        ),
      ),
      content: _body,
    );
  }
}
