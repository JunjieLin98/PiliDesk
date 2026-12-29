import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/pages/common/common_intro_controller.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/pages/video/widgets/cinema_transport.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/services/audio_session.dart';
import 'package:audio_session/audio_session.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import 'controlled_player.dart';
import 'audio_session_readiness_test.dart' show FixtureSession;
import 'offline_http.dart';
import 'power_isolation.dart';

class VolumePlayer extends ControlledPlayer {
  final volumes = <double>[];
  String filter = '';
  @override
  String getProperty(String property) => filter;
  @override
  void setProperty(String property, String value) {
    filter = value;
  }

  @override
  Future<void> setVolume(double volume, {bool synchronized = true}) async {
    volumes.add(volume);
  }
}

class TransportDetail extends Fake implements VideoDetailController {
  TransportDetail(this.plPlayerController);
  @override
  final PlPlayerController plPlayerController;
  @override
  final videoState = true.obs;
  @override
  bool get autoPlay => true;
  @override
  bool get isUgc => true;
  @override
  bool get isPlayAll => false;
  @override
  bool get isFileSource => true;
}

class TransportIntro extends Fake implements CommonIntroController {
  @override
  final videoDetail = VideoDetailData().obs;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  OfflineHttp(anonymous: true);
  late PlPlayerController controller;
  late VolumePlayer native;
  setUp(() async {
    isolatePowerControls();
    await GStorage.setting.put(SettingBoxKey.maxVolume, 2.0);
    controller = PlPlayerController.getInstance();
    native = VolumePlayer();
    controller.attachHeadlessPlayer(native);
    await controller.setDataSource(
      NetworkSource(
        videoSource: 'https://fixture.invalid/source',
        audioSource: null,
      ),
      session: controller.claimPlayback(),
      cid: 42,
      autoplay: false,
      duration: const Duration(seconds: 120),
    );
    native.volumes.clear();
  });
  tearDown(() {
    if (PlPlayerController.instanceExists()) controller.dispose();
  });

  test('setting configured volume while muted restores audio', () async {
    controller.volume.value = .6;
    controller.isMuted = true;
    await controller.setVolume(.6, showIndicator: false);
    expect(controller.isMuted, isFalse);
    expect(native.volumes, contains(60.0));
  });

  Future<void> mount(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 220);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final tools = ValueNotifier(false);
    addTearDown(tools.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CinemaTransport(
            detail: TransportDetail(controller),
            intro: TransportIntro(),
            start: () {},
            tools: tools,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('cinema volume icon and slider reflect keyboard mute', (
    tester,
  ) async {
    controller.volume.value = .6;
    controller.isMuted = true;
    await mount(tester);
    expect(find.byIcon(Icons.volume_off_outlined), findsOneWidget);
    expect(tester.widget<Slider>(find.byType(Slider)).value, 0.0);
  });

  testWidgets('cinema slider respects configured amplified volume', (
    tester,
  ) async {
    controller.volume.value = 1.4;
    await mount(tester);
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.max, 2.0);
    expect(slider.value, 1.4);
  });

  testWidgets('cinema rate menu shows custom configured playback rates', (
    tester,
  ) async {
    controller.speedList = [.25, 1.0, 2.5];
    await mount(tester);
    final menu = tester.widget<PopupMenuButton<double>>(
      find.byType(PopupMenuButton<double>),
    );
    final items = menu.itemBuilder(
      tester.element(find.byType(PopupMenuButton<double>)),
    );
    expect(
      items.whereType<PopupMenuItem<double>>().map((i) => i.value),
      containsAll([.25, 1.0, 2.5]),
    );
  });

  test('temporary mute restores audible value without saving zero', () async {
    controller.volume.value = .6;
    await GStorage.setting.put(SettingBoxKey.desktopVolume, .6);
    await controller.toggleMute();
    expect(controller.isMuted, isTrue);
    expect(controller.volume.value, .6);
    expect(native.volumes.last, 0);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(GStorage.setting.get(SettingBoxKey.desktopVolume), .6);
    await controller.toggleMute();
    expect(controller.isMuted, isFalse);
    expect(native.volumes.last, 60.0);
  });

  test('zero slider volume can restore the last audible volume', () async {
    controller.volume.value = .6;
    await controller.setVolume(0, showIndicator: false);
    expect(controller.isMuted, isTrue);
    expect(controller.volume.value, 0);
    await controller.toggleMute();
    expect(controller.isMuted, isFalse);
    expect(controller.volume.value, .6);
    expect(native.volumes.last, 60.0);
  });
  test(
    'temporary system duck does not persist a reduced user volume',
    () async {
      controller.volume.value = .8;
      controller.playerStatus = PlayerStatus.playing;
      await GStorage.setting.put(SettingBoxKey.desktopVolume, .8);
      final fixture = FixtureSession()..ready.complete();
      final session = AudioSessionHandler(
        loadSession: () => Future.value(fixture),
      );
      addTearDown(() async {
        await session.dispose();
        await fixture.close();
      });
      await session.initSession();
      fixture.interruptions.add(
        AudioInterruptionEvent(true, AudioInterruptionType.duck),
      );
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(controller.volume.value, .4);
      expect(GStorage.setting.get(SettingBoxKey.desktopVolume), .8);
      fixture.interruptions.add(
        AudioInterruptionEvent(false, AudioInterruptionType.duck),
      );
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(controller.volume.value, .8);
      expect(GStorage.setting.get(SettingBoxKey.desktopVolume), .8);
    },
  );
  test(
    'pending manual volume save is not canceled by a temporary duck',
    () async {
      controller.volume.value = .8;
      controller.playerStatus = PlayerStatus.playing;
      await GStorage.setting.put(SettingBoxKey.desktopVolume, .8);
      final fixture = FixtureSession()..ready.complete();
      final session = AudioSessionHandler(
        loadSession: () => Future.value(fixture),
      );
      addTearDown(() async {
        await session.dispose();
        await fixture.close();
      });
      await session.initSession();
      await controller.setVolume(.6, showIndicator: false);
      fixture.interruptions.add(
        AudioInterruptionEvent(true, AudioInterruptionType.duck),
      );
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(controller.volume.value, .3);
      expect(GStorage.setting.get(SettingBoxKey.desktopVolume), .6);
    },
  );
  test(
    'manual mute during system duck is not undone by interruption end',
    () async {
      controller.volume.value = .8;
      controller.playerStatus = PlayerStatus.playing;
      final fixture = FixtureSession()..ready.complete();
      final session = AudioSessionHandler(
        loadSession: () => Future.value(fixture),
      );
      addTearDown(() async {
        await session.dispose();
        await fixture.close();
      });
      await session.initSession();
      fixture.interruptions.add(
        AudioInterruptionEvent(true, AudioInterruptionType.duck),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.volume.value, .4);
      await controller.toggleMute();
      expect(controller.isMuted, isTrue);
      fixture.interruptions.add(
        AudioInterruptionEvent(false, AudioInterruptionType.duck),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.isMuted, isTrue);
      expect(native.volumes.last, 0);
    },
  );
}
