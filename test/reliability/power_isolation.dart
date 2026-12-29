import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void isolatePowerControls() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  binding.defaultBinaryMessenger.setMockMessageHandler(
    'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
    (_) => Future.value(const StandardMessageCodec().encodeMessage([null])),
  );
}
