import 'dart:io';
import 'dart:ui' show AppExitType;

import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/desktop/window_controller.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter_test/flutter_test.dart' hide TestWindow;
import 'package:hive_ce/hive.dart';
import 'package:nativeapi/nativeapi.dart';

import 'desktop_window_state_test.dart' show TestWindow;
import 'windows_shutdown_test.dart' show ExitBinding;

class _Request extends Fake implements EventRequest {
  int calls = 0;
  @override
  bool cancel() {
    calls++;
    return true;
  }
}

void main() {
  final binding = ExitBinding();
  test('Windows close events and tray action share a single exit after durable Hive writes', () async {
    final folder = await Directory.systemTemp.createTemp('pilidesk-exit-');
    Hive.init(folder.path);
    addTearDown(() async {
      await Hive.close();
      await folder.delete(recursive: true);
    });
    GStorage.userInfo = await Hive.openBox<UserInfoData>('users');
    GStorage.localCache = await Hive.openBox('cache');
    GStorage.setting = await Hive.openBox('settings');
    GStorage.historyWord = await Hive.openBox('history');
    GStorage.video = await Hive.openBox('video');
    GStorage.watchProgress = await Hive.openBox<int>('watchProgress');
    GStorage.reply = null;
    Accounts.account = await Hive.openBox<LoginAccount>('accounts');
    final window = TestWindow();
    final controller = WindowController.forTesting(window)
      ..minimizeOnExit = false;
    final event = _Request();
    window
      ..rectangle = const Rectangle(x: -800, y: 123, width: 760, height: 500)
      ..emit(WindowMovedEvent(windowId: 1, newPosition: window.position))
      ..emit(WindowCloseRequestedEvent(windowId: 1, request: event))
      ..emit(WindowCloseRequestedEvent(windowId: 1, request: event));
    await controller.onClose();
    expect(event.calls, 2);
    expect(binding.requests.single, (AppExitType.required, 0));
    expect(GStorage.setting.isOpen, isFalse);
    expect(GStorage.watchProgress.isOpen, isFalse);
    expect(Accounts.account.isOpen, isFalse);
    controller.dispose();
    final settings = await Hive.openBox('settings');
    expect(settings.get(SettingBoxKey.windowPosition), [-800.0, 123.0]);
  }, skip: !Platform.isWindows);
}
