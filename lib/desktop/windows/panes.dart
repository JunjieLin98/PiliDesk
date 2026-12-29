import 'package:material_ui/material_ui.dart';

/// Independent navigation and content scrolling with a stable content slot.
class WindowsPanes extends StatelessWidget {
  const WindowsPanes({
    super.key,
    required this.sidebar,
    required this.content,
    this.sidebarWidth = 232,
    this.minContentWidth = 520,
  });

  final Widget sidebar;
  final Widget Function(bool split) content;
  final double sidebarWidth;
  final double minContentWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, bounds) {
        final split = bounds.maxWidth >= sidebarWidth + minContentWidth;
        return Row(
          children: [
            SizedBox(
              width: split ? sidebarWidth : 0,
              child: split
                  ? DecoratedBox(
                      decoration: BoxDecoration(
                        color: ColorScheme.of(context).surfaceContainerLow,
                        border: Border(
                          right: BorderSide(
                            color: ColorScheme.of(context).outlineVariant,
                          ),
                        ),
                      ),
                      child: PrimaryScrollController.none(child: sidebar),
                    )
                  : null,
            ),
            Expanded(
              child: Builder(
                builder: (context) => content(split),
              ),
            ),
          ],
        );
      },
    );
  }
}
