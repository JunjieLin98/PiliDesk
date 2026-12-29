import 'package:material_ui/material_ui.dart';

/// Only desktop routes receive this palette. Native high contrast wins.
abstract final class DeskSurface {
  static Color focus(ColorScheme c) =>
      Color(c.brightness == Brightness.dark ? 0xfff8c7da : 0xffa33764);

  static WidgetStateProperty<BorderSide?> outline(
    BuildContext context,
    ColorScheme c,
  ) {
    final color = MediaQuery.highContrastOf(context) ? c.onSurface : focus(c);
    return WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused)
          ? BorderSide(width: 2, color: color)
          : BorderSide.none,
    );
  }

  static Color rail(ColorScheme c) =>
      Color(c.brightness == Brightness.dark ? 0xff231d22 : 0xfff7f0f3);
  static Color mark(ColorScheme c) =>
      Color(c.brightness == Brightness.dark ? 0xfff0b5cd : 0xffaa3867);
  static Color track(ColorScheme c) =>
      Color(c.brightness == Brightness.dark ? 0xff684859 : 0xffe0c5d0);
  static const _desktopFont = 'Segoe UI Variable Text';
  static const _desktopFallback = [
    'Segoe UI',
    'Microsoft YaHei UI',
    'Microsoft YaHei',
  ];

  static bool _hasExplicitFont(ThemeData theme) {
    final style = theme.textTheme.bodyMedium;
    final base = ThemeData(
      platform: theme.platform,
      brightness: theme.brightness,
      useMaterial3: theme.useMaterial3,
    ).textTheme.bodyMedium;
    return theme.appBarTheme.titleTextStyle?.fontFamily != null ||
        (style?.fontFamilyFallback?.isNotEmpty ?? false) ||
        style?.fontFamily != base?.fontFamily;
  }

  static ThemeData theme(BuildContext context, {bool cinema = false}) {
    final original = Theme.of(context);
    if (MediaQuery.highContrastOf(context)) return original;
    final dark = cinema || original.brightness == Brightness.dark;
    final source = dark && original.brightness != Brightness.dark
        ? ThemeData.dark()
        : original;
    final scheme = source.colorScheme;
    final customFont = _hasExplicitFont(original);
    final title = original.appBarTheme.titleTextStyle;
    final canvas = Color(dark ? 0xff111416 : 0xfffdfdfd);
    final panel = Color(dark ? 0xff181c1f : 0xfff5f7f8);
    final edge = Color(dark ? 0xff2c3337 : 0xffe1e6e8);
    final ink = Color(dark ? 0xffedf1f3 : 0xff182027);
    final secondary = Color(dark ? 0xffadb7be : 0xff58636d);
    final accent = Color(dark ? 0xfff0b5cd : 0xff902d54);
    final chosen = Color(dark ? 0xff442b38 : 0xfff8e2eb);
    final fill = Color(dark ? 0xfff0b5cd : 0xfff6bdd1);
    final onFill = Color(dark ? 0xff38192b : 0xff552137);
    return source.copyWith(
      scaffoldBackgroundColor: canvas,
      canvasColor: canvas,
      dividerColor: edge,
      primaryColor: accent,
      focusColor: Color(dark ? 0xfff8c7da : 0xffa33764).withValues(alpha: .19),
      textTheme: original.textTheme.apply(
        fontFamily: customFont ? null : _desktopFont,
        fontFamilyFallback: customFont ? null : _desktopFallback,
        bodyColor: ink,
        displayColor: ink,
      ),
      appBarTheme: source.appBarTheme.copyWith(
        backgroundColor: canvas,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: title?.copyWith(
          color: ink,
          fontFamily: customFont ? null : _desktopFont,
          fontFamilyFallback: customFont ? null : _desktopFallback,
        ),
      ),
      colorScheme: scheme.copyWith(
        surface: canvas,
        onSurface: ink,
        onSurfaceVariant: secondary,
        surfaceContainerLow: panel,
        surfaceContainer: panel,
        surfaceContainerLowest: Color(dark ? 0xff191e21 : 0xffffffff),
        surfaceContainerHigh: Color(dark ? 0xff252c30 : 0xffedf0f2),
        surfaceContainerHighest: Color(dark ? 0xff31393e : 0xffe5e9ed),
        primary: accent,
        onPrimary: dark ? onFill : Colors.white,
        primaryContainer: fill,
        onPrimaryContainer: onFill,
        outlineVariant: edge,
        secondary: accent,
        secondaryContainer: chosen,
        onSecondaryContainer: accent,
      ),
    );
  }
}

class DeskMark extends StatelessWidget {
  const DeskMark({super.key});
  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(27, 26),
    painter: _FoldedPlay(Theme.of(context).brightness == Brightness.dark),
  );
}

class _FoldedPlay extends CustomPainter {
  const _FoldedPlay(this.dark);
  final bool dark;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 36, size.height / 34);
    final brush = Paint();
    canvas
      ..drawPath(
        Path()
          ..moveTo(7, 3)
          ..lineTo(16, 3)
          ..lineTo(9, 31)
          ..lineTo(0, 31)
          ..close(),
        brush..color = Color(dark ? 0xfff0b5cd : 0xffd987aa),
      )
      ..drawPath(
        Path()
          ..moveTo(20, 3)
          ..lineTo(35, 16)
          ..quadraticBezierTo(36, 17, 35, 18)
          ..lineTo(13, 31)
          ..close(),
        brush..color = Color(dark ? 0xfff5fff9 : 0xff402735),
      )
      ..drawPath(
        Path()
          ..moveTo(13, 31)
          ..lineTo(18, 12)
          ..lineTo(25, 21)
          ..close(),
        brush..color = Color(dark ? 0xffc96691 : 0xffaa3867),
      );
  }

  @override
  bool shouldRepaint(_FoldedPlay oldDelegate) => oldDelegate.dark != dark;
}
