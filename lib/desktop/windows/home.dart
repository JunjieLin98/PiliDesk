import 'dart:math' show max, min;

import 'package:PiliPlus/common/style.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

class WindowsHomeTabs extends StatelessWidget {
  const WindowsHomeTabs({
    super.key,
    required this.controller,
    required this.labels,
    required this.reselect,
    this.trailing,
  });

  final TabController controller;
  final List<String> labels;
  final VoidCallback reselect;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final selected = controller.index;
        return LayoutBuilder(
          builder: (context, b) {
            final margin = b.maxWidth >= 940
                ? 32.0
                : b.maxWidth >= 740
                ? 24.0
                : 16.0;
            return Padding(
              padding: EdgeInsets.symmetric(horizontal: margin),
              child: SizedBox(
                height: 76 + (scale - 1).clamp(0, 2) * 22,
                child: Row(
                  children: [
                    InkWell(
                      onTap: reselect,
                      child: Text(
                        labels[selected],
                        style: TextStyle(
                          color: colors.onSurface,
                          fontSize: 25,
                          height: 34 / 25,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    const SizedBox(
                      height: 16,
                      child: VerticalDivider(width: 1),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        primary: false,
                        child: Row(
                          children: [
                            for (final (index, label) in labels.indexed)
                              if (index != selected)
                                TextButton(
                                  onPressed: () => controller.animateTo(index),
                                  style: TextButton.styleFrom(
                                    foregroundColor: colors.onSurfaceVariant,
                                    minimumSize: const Size(0, 38),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                  ),
                                  child: Text(
                                    label,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                                ),
                          ],
                        ),
                      ),
                    ),
                    ?trailing,
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Respect the configured maximum card width after accounting for gutters.
/// Covers retain their aspect ratio. Metadata tracks the current text scale.
class WindowsVideoGrid extends SliverGridDelegate {
  const WindowsVideoGrid({
    required this.maxWidth,
    required this.detailsHeight,
    this.aspectRatio = Style.aspectRatio,
  });
  final double aspectRatio;
  static const columnLimit = 8;
  static const gutter = 16.0;
  static double contentWidth(double maxWidth) =>
      columnLimit * maxWidth + (columnLimit - 1) * gutter;
  final double maxWidth;
  final double detailsHeight;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    const spacing = gutter;
    final available = constraints.crossAxisExtent;
    final preferred = ((available + spacing) / (maxWidth + spacing)).ceil();
    final readable = ((available + spacing) / (min(190.0, maxWidth) + spacing))
        .floor();
    final count = max(1, min(columnLimit, min(preferred, readable)));
    final width = (available - (count - 1) * spacing) / count;
    return SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: count,
      mainAxisSpacing: 14,
      crossAxisSpacing: spacing,
      mainAxisExtent: width / aspectRatio + detailsHeight,
    ).getLayout(constraints);
  }

  @override
  bool shouldRelayout(WindowsVideoGrid oldDelegate) =>
      aspectRatio != oldDelegate.aspectRatio ||
      maxWidth != oldDelegate.maxWidth ||
      detailsHeight != oldDelegate.detailsHeight;
}
