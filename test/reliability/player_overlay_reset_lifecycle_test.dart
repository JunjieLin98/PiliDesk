import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/widgets/player_transform_reset.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class ResetHarness extends StatefulWidget {
  const ResetHarness({super.key});
  @override
  State<ResetHarness> createState() => ResetHarnessState();
}

class ResetHarnessState extends State<ResetHarness>
    with TickerProviderStateMixin {
  late final transform = TransformationController(
    Matrix4.diagonal3Values(1.5, 1.5, 1),
  );
  late final resetter = PlayerTransformReset(this, transform);
  @override
  Widget build(BuildContext context) => const SizedBox();
  @override
  void dispose() {
    resetter.dispose();
    transform.dispose();
    super.dispose();
  }
}

void main() {
  testWidgets(
    'disposing player during transform reset releases the active ticker',
    (tester) async {
      final key = GlobalKey<ResetHarnessState>();
      await tester.pumpWidget(ResetHarness(key: key));
      unawaited(key.currentState!.resetter.reset());
      await tester.pump(const Duration(milliseconds: 40));
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'manual transform cancels reset and replacement reset completes safely',
    (tester) async {
      final key = GlobalKey<ResetHarnessState>();
      await tester.pumpWidget(ResetHarness(key: key));
      final state = key.currentState!;
      final first = state.resetter.reset();
      await tester.pump(const Duration(milliseconds: 60));
      state.resetter.cancel();
      state.transform.value = Matrix4.diagonal3Values(1.8, 1.8, 1);
      await tester.pump(const Duration(milliseconds: 300));
      await first;
      expect(state.transform.value.getMaxScaleOnAxis(), closeTo(1.8, .0001));
      final second = state.resetter.reset();
      await tester.pump(const Duration(milliseconds: 30));
      final newest = state.resetter.reset();
      await tester.pumpAndSettle();
      await Future.wait([second, newest]);
      expect(state.transform.value.getMaxScaleOnAxis(), closeTo(1, .0001));
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    },
  );
}
