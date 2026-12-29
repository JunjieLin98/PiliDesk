import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:flutter_test/flutter_test.dart';

import 'controlled_player.dart';
import 'offline_http.dart';
import 'power_isolation.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  OfflineHttp(anonymous: true);
  late PlPlayerController controller;
  late ControlledPlayer native;
  setUp(() async {
    isolatePowerControls();
    controller = PlPlayerController.getInstance();
    native = ControlledPlayer();
    controller.attachHeadlessPlayer(native);
    await controller.setDataSource(
      NetworkSource(
        videoSource: 'https://fixture.invalid/A',
        audioSource: null,
      ),
      session: controller.claimPlayback(),
      cid: 42,
      autoplay: false,
      duration: const Duration(seconds: 120),
    );
    expect(controller.sourceReady, isTrue);
  });
  tearDown(() async {
    controller.volumeTimer?.cancel();
    if (PlPlayerController.instanceExists()) controller.dispose();
    await Future<void>.delayed(Duration.zero);
  });

  test(
    'self-removing position listener cannot abort seek or other listeners',
    () async {
      final calls = <String>[];
      late void Function(Duration) first;
      first = (_) {
        calls.add('first');
        controller.removePositionListener(first);
      };
      controller
        ..addPositionListener(first)
        ..addPositionListener((_) => calls.add('second'));
      await controller.seekTo(const Duration(seconds: 10));
      expect(calls, ['first', 'second']);
      expect(native.calls, contains('seek:10000'));
    },
  );

  test('listener removed before its turn is not notified', () async {
    final calls = <String>[];
    void second(Duration _) => calls.add('second');
    controller.addPositionListener((_) {
      calls.add('first');
      controller.removePositionListener(second);
    });
    controller.addPositionListener(second);
    await controller.seekTo(const Duration(seconds: 15));
    expect(calls, ['first']);
  });

  test(
    'final player disposal cancels pending volume indicator timer',
    () async {
      await controller.setVolume(controller.volume.value);
      final timer = controller.volumeTimer;
      expect(timer?.isActive, true);
      controller.dispose();
      expect(timer?.isActive, false);
    },
  );
}
