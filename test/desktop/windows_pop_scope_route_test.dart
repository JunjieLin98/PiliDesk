import 'package:PiliPlus/common/widgets/flutter/pop_scope.dart' as app;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

void main() {
  tearDown(Get.reset);

  testWidgets('custom pop scope binds to ordinary Navigator and unregisters', (
    tester,
  ) async {
    final nav = GlobalKey<NavigatorState>();
    final guard = ValueNotifier(true);
    addTearDown(guard.dispose);
    final outcomes = <bool>[];
    await tester.pumpWidget(
      MaterialApp(navigatorKey: nav, home: const Text('root')),
    );
    nav.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => ValueListenableBuilder(
          valueListenable: guard,
          builder: (_, enabled, _) => enabled
              ? app.PopScope(
                  canPop: false,
                  onPopInvokedWithResult: (didPop, _) => outcomes.add(didPop),
                  child: const Text('ordinary page'),
                )
              : const Text('ordinary page'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await nav.currentState!.maybePop();
    await tester.pumpAndSettle();
    expect(find.text('ordinary page'), findsOneWidget);
    expect(outcomes, [false]);
    guard.value = false;
    await tester.pumpAndSettle();
    await nav.currentState!.maybePop();
    await tester.pumpAndSettle();
    expect(find.text('root'), findsOneWidget);
    expect(outcomes, [
      false,
    ], reason: 'disposed guard must no longer receive pop events');
  });

  testWidgets(
    'guard mounted underneath login belongs to the actual lower route',
    (tester) async {
      final authenticated = ValueNotifier(false);
      final selected = ValueNotifier(true);
      addTearDown(authenticated.dispose);
      addTearDown(selected.dispose);
      final outcomes = <bool>[];
      await tester.pumpWidget(
        GetMaterialApp(
          home: const Scaffold(body: Text('root')),
          getPages: [
            GetPage(
              name: '/content',
              page: () => Scaffold(
                body: ValueListenableBuilder(
                  valueListenable: authenticated,
                  builder: (_, signedIn, _) {
                    if (!signedIn) return const Text('signed out');
                    return ValueListenableBuilder(
                      valueListenable: selected,
                      builder: (_, selecting, _) => app.PopScope(
                        canPop: !selecting,
                        onPopInvokedWithResult: (didPop, _) {
                          outcomes.add(didPop);
                          if (!didPop) selected.value = false;
                        },
                        child: const Text('private list'),
                      ),
                    );
                  },
                ),
              ),
            ),
            GetPage(
              name: '/login',
              page: () => const Scaffold(body: Text('login overlay')),
            ),
          ],
        ),
      );
      Get.toNamed('/content');
      await tester.pumpAndSettle();
      Get.toNamed('/login');
      await tester.pumpAndSettle();
      expect(find.text('login overlay'), findsOneWidget);
      authenticated.value = true;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // Login must not inherit the blocking pop entry of the lower list.
      final nav = Get.key.currentState!;
      await nav.maybePop();
      await tester.pumpAndSettle();
      expect(find.text('login overlay'), findsNothing);
      expect(find.text('private list'), findsOneWidget);
      expect(outcomes, isEmpty);
      await nav.maybePop();
      await tester.pumpAndSettle();
      expect(find.text('private list'), findsOneWidget);
      expect(outcomes, [false]);
      expect(selected.value, isFalse);
      await nav.maybePop();
      await tester.pumpAndSettle();
      expect(find.text('root'), findsOneWidget);
      expect(outcomes, [false, true]);
    },
  );
}
