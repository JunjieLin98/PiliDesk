import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse, AppExitType;

import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/utils/desktop/windows_shutdown.dart';
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';

import 'package:flutter_test/flutter_test.dart';

import 'cinema_transport_volume_test.dart' show VolumePlayer;
import 'offline_http.dart';
import 'power_isolation.dart';

class _DrainingPlayer extends VolumePlayer {
  final drain = Completer<void>();
  final started = Completer<void>();
  @override
  Future<void> dispose() async {
    started.complete();
    await drain.future;
    await super.dispose();
  }
}

class ExitBinding extends AutomatedTestWidgetsFlutterBinding {
  final requests = <(AppExitType, int)>[];
  AppExitResponse result = AppExitResponse.exit;
  @override
  Future<AppExitResponse> exitApplication(
    AppExitType type, [
    int exitCode = 0,
  ]) async {
    requests.add((type, exitCode));
    return result;
  }
}

void main() {
  final binding = ExitBinding();
  OfflineHttp(anonymous: true);
  test('Windows exit cannot bypass Flutter teardown with TerminateProcess', () {
    final device = File('lib/utils/device_utils.dart').readAsStringSync();
    expect(device.contains('TerminateProcess('), isFalse);
  });

  test(
    'one deadline keeps a pending writer alive and retry never duplicates it',
    () async {
      final log = <String>[];
      final pending = Completer<void>();
      final shutdown = WindowsShutdown(
        timeout: const Duration(milliseconds: 60),
        stopDownloads: () {
          log.add('downloads');
          return pending.future;
        },
        stopPlayer: () async {
          log.add('playback');
        },
        flush: () async {
          log.add('flush');
        },
        close: () async {
          log.add('close');
        },
        exit: () async {
          log.add('exit');
        },
      );
      final first = shutdown.request();
      expect(shutdown.request(), same(first));
      expect(await first, isFalse);
      expect(log, ['downloads', 'playback']);
      pending.complete();
      await Future<void>.delayed(Duration.zero);
      expect(log, ['downloads', 'playback']);
      expect(await shutdown.request(), isTrue);
      expect(await shutdown.request(), isTrue);
      expect(log, ['downloads', 'playback', 'flush', 'close', 'exit']);
    },
  );

  test(
    'failed persistence retries only the failed stage, never a forced exit',
    () async {
      final log = <String>[];
      var throwFlush = true;
      final shutdown = WindowsShutdown(
        stopDownloads: () async {
          log.add('download');
        },
        stopPlayer: () async {
          log.add('playback');
        },
        flush: () async {
          log.add('flush');
          if (throwFlush) throw const FileSystemException();
        },
        close: () async {
          log.add('close');
        },
        exit: () async {
          log.add('exit');
        },
      );
      expect(await shutdown.request(), isFalse);
      expect(log, ['download', 'playback', 'flush']);
      throwFlush = false;
      expect(await shutdown.request(), isTrue);
      expect(log, ['download', 'playback', 'flush', 'flush', 'close', 'exit']);
    },
  );

  test(
    'a remote heartbeat cannot block local writes or leak a late error',
    () async {
      final remote = Completer<void>();
      await WindowsShutdown.bestEffortHeartbeat(
        remote.future,
        timeout: const Duration(milliseconds: 10),
      );
      remote.completeError(const SocketException('late isolated failure'));
      await WindowsShutdown.bestEffortHeartbeat(
        Future<void>.error(const SocketException('offline')),
      );
    },
  );

  test('exit releases the real playback owner once, writes volume and waits for native disposal', () async {
    isolatePowerControls();
    final controller = PlPlayerController.getInstance();
    final native = _DrainingPlayer();
    var released = 0;
    controller.attachHeadlessPlayer(native);
    await controller.setDataSource(
      NetworkSource(
        videoSource: 'https://fixture.invalid/source',
        audioSource: null,
      ),
      session: controller.claimPlayback(
        onRelease: () {
          released++;
          GStorage.watchProgress.put('42', 31415);
        },
      ),
      cid: 42,
      autoplay: false,
      duration: const Duration(seconds: 120),
    );
    await controller.setVolume(.6, showIndicator: false);
    var finished = false;
    final stopped = PlPlayerController.shutdown().then((_) {
      finished = true;
    });
    await native.started.future;
    final second = PlPlayerController.shutdown();
    expect(finished, isFalse);
    expect(released, 1);
    native.drain.complete();
    await Future.wait([stopped, second]);
    await GStorage.watchProgress.flush();
    expect(GStorage.watchProgress.get('42'), 31415);
    expect(GStorage.setting.get(SettingBoxKey.desktopVolume), .6);
    expect(native.disposed, isTrue);
    expect(released, 1);
    expect(PlPlayerController.instance, isNull);
  }, skip: !Platform.isWindows);

  test(
    'the shutdown boundary requests Flutter exit and respects cancellation',
    () async {
      final source = File('lib/utils/device_utils.dart').readAsStringSync();
      expect(source, isNot(contains('TerminateProcess(')));
      expect(source, contains('ServicesBinding.instance.exitApplication'));
      await DeviceUtils.exitApp();
      expect(binding.requests.single, (AppExitType.required, 0));
      binding.result = AppExitResponse.cancel;
      await expectLater(DeviceUtils.exitApp(), throwsStateError);
    },
    skip: !Platform.isWindows,
  );
}
