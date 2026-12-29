import 'package:PiliPlus/desktop/windows/continuation.dart';
import 'package:PiliPlus/desktop/windows/refresh.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('equivalent discovery geometry does not invalidate scope', () {
    final previous = DiscoveryScope(
      geometry: DiscoveryGeometry(1440, true, 1),
      inline: null,
      child: const SizedBox(),
    );
    final same = DiscoveryScope(
      geometry: DiscoveryGeometry(1440, true, 1),
      inline: null,
      child: const SizedBox(),
    );
    final resized = DiscoveryScope(
      geometry: DiscoveryGeometry(1024, true, 1),
      inline: null,
      child: const SizedBox(),
    );
    final scale = DiscoveryScope(
      geometry: DiscoveryGeometry(1440, true, 1.2),
      inline: null,
      child: const SizedBox(),
    );
    expect(same.updateShouldNotify(previous), isFalse);
    expect(resized.updateShouldNotify(previous), isTrue);
    expect(scale.updateShouldNotify(previous), isTrue);
  });
  testWidgets(
    'nested tab scope compares full stable controller and index path',
    (tester) async {
      final first = TabController(length: 2, vsync: const TestVSync());
      final second = TabController(length: 2, vsync: const TestVSync());
      final replacement = TabController(length: 2, vsync: const TestVSync());
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      addTearDown(replacement.dispose);
      final command = WindowsRefreshCommand();
      late WindowsRefreshScope innerOld,
          innerSame,
          innerDifferentParent,
          innerDifferentController;
      await tester.pumpWidget(
        MaterialApp(
          home: WindowsRefreshScope(
            command: command,
            child: Builder(
              builder: (context) {
                final parentTabs = WindowsRefreshScope.tabs(context, first, [
                  Builder(
                    builder: (context) {
                      innerOld =
                          WindowsRefreshScope.tabs(context, second, [
                                const SizedBox(),
                              ]).first
                              as WindowsRefreshScope;
                      innerSame =
                          WindowsRefreshScope.tabs(context, second, [
                                const SizedBox(),
                              ]).first
                              as WindowsRefreshScope;
                      innerDifferentController =
                          WindowsRefreshScope.tabs(context, replacement, [
                                const SizedBox(),
                              ]).first
                              as WindowsRefreshScope;
                      return const SizedBox();
                    },
                  ),
                  Builder(
                    builder: (context) {
                      innerDifferentParent =
                          WindowsRefreshScope.tabs(context, second, [
                                const SizedBox(),
                              ]).first
                              as WindowsRefreshScope;
                      return const SizedBox();
                    },
                  ),
                ]);
                return Column(children: parentTabs);
              },
            ),
          ),
        ),
      );
      expect(innerSame.updateShouldNotify(innerOld), isFalse);
      expect(innerDifferentParent.updateShouldNotify(innerOld), isTrue);
      expect(innerDifferentController.updateShouldNotify(innerOld), isTrue);
    },
  );
}
