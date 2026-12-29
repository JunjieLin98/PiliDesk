import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import 'controlled_player.dart';
import 'offline_http.dart';
import 'power_isolation.dart';

void main() {
  OfflineHttp(anonymous: true);
  PlPlayerController? latest;
  setUp(isolatePowerControls);
  tearDown(() async {
    final current = PlPlayerController.instance;
    if (current != null) current.dispose();
    if (latest != null && !identical(latest, current)) latest!.dispose();
    latest = null;
    Get.reset();
    await Future<void>.delayed(Duration.zero);
  });
  test('shared reference count remains live until the last dispose', () async {
    final native = ControlledPlayer();
    final old = PlPlayerController.getInstance()..attachHeadlessPlayer(native);
    final anotherPage = PlPlayerController.getInstance();
    expect(anotherPage, same(old));
    old.dispose();
    expect(PlPlayerController.instance, same(old));
    expect(native.disposed, isFalse);
    anotherPage.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(PlPlayerController.instance, isNull);
    expect(native.disposed, isTrue);
    expect(native.calls.where((call) => call == 'dispose'), hasLength(1));
  });
  test(
    'late disposal of released singleton cannot clear new instance',
    () async {
      final oldNative = ControlledPlayer();
      final old = PlPlayerController.getInstance()
        ..attachHeadlessPlayer(oldNative);
      final otherPage = PlPlayerController.getInstance();
      old.dispose();
      otherPage.dispose();
      await Future<void>.delayed(Duration.zero);
      final newNative = ControlledPlayer();
      latest = PlPlayerController.getInstance()
        ..attachHeadlessPlayer(newNative);
      old.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(PlPlayerController.instance, same(latest));
      expect(latest!.videoPlayerController, same(newNative));
      expect(newNative.disposed, isFalse);
      expect(oldNative.calls.where((call) => call == 'dispose'), hasLength(1));
    },
  );
  testWidgets(
    'late page after close-all cannot close or replace a new player',
    (tester) async {
      await tester.pumpWidget(
        const GetMaterialApp(home: Scaffold(body: Text('root'))),
      );
      final oldNative = ControlledPlayer();
      final old = PlPlayerController.getInstance()
        ..attachHeadlessPlayer(oldNative);
      final otherPage = PlPlayerController.getInstance();
      old.onCloseAll();
      await tester.pump();
      expect(PlPlayerController.instance, isNull);
      final newNative = ControlledPlayer();
      latest = PlPlayerController.getInstance()
        ..attachHeadlessPlayer(newNative);
      otherPage.dispose();
      old.onCloseAll();
      await tester.pump();
      expect(PlPlayerController.instance, same(latest));
      expect(latest!.videoPlayerController, same(newNative));
      expect(newNative.disposed, isFalse);
    },
  );
}
