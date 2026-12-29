import 'package:PiliPlus/desktop/windows/surface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<ThemeData> resolve(
    WidgetTester tester,
    ThemeData base, {
    bool cinema = false,
  }) async {
    late ThemeData result;
    await tester.pumpWidget(
      MaterialApp(
        theme: base,
        home: Builder(
          builder: (context) {
            result = DeskSurface.theme(context, cinema: cinema);
            return const SizedBox();
          },
        ),
      ),
    );
    return result;
  }

  for (final cinema in [false, true]) {
    testWidgets('custom family and weight survive cinema=$cinema', (
      tester,
    ) async {
      final base = ThemeData(
        platform: TargetPlatform.windows,
        fontFamily: 'Fixture Custom',
        fontFamilyFallback: const ['Fixture Fallback'],
        textTheme: const TextTheme(
          bodyMedium: TextStyle(fontWeight: FontWeight.w600),
        ),
        appBarTheme: const AppBarTheme(
          titleTextStyle: TextStyle(
            fontFamily: 'Fixture Custom',
            fontWeight: FontWeight.w600,
          ),
        ),
      );
      final theme = await resolve(tester, base, cinema: cinema);
      expect(theme.textTheme.bodyMedium?.fontFamily, 'Fixture Custom');
      expect(theme.textTheme.bodyMedium?.fontFamilyFallback, [
        'Fixture Fallback',
      ]);
      expect(theme.textTheme.bodyMedium?.fontWeight, FontWeight.w600);
      expect(theme.appBarTheme.titleTextStyle?.fontFamily, 'Fixture Custom');
      expect(theme.appBarTheme.titleTextStyle?.fontWeight, FontWeight.w600);
    });
  }
  testWidgets('default desktop font remains Segoe including cinema', (
    tester,
  ) async {
    final theme = await resolve(
      tester,
      ThemeData(platform: TargetPlatform.windows),
      cinema: true,
    );
    expect(theme.textTheme.bodyMedium?.fontFamily, 'Segoe UI Variable Text');
  });
}
