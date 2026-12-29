import 'package:PiliPlus/models_new/video/video_detail/page.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/services/audio_handler.dart';
import 'package:flutter_test/flutter_test.dart';

import 'offline_http.dart';

void main() {
  OfflineHttp();
  late VideoPlayerServiceHandler handler;
  setUp(() {
    handler = VideoPlayerServiceHandler()
      ..hasEpisodes = (() => false)
      ..onVideoDetailChange(
        Part(part: 'fixture', duration: 100),
        1,
        'fixture',
      );
  });
  tearDown(() => handler.clear());
  void report(PlayerStatus status, int ms, {bool buffering = false}) =>
      handler.onUpdateState(
        status,
        buffering,
        false,
        position: Duration(milliseconds: ms),
        speed: 1,
      );
  test(
    'same-second duplicate status does not republish media session position',
    () {
      report(PlayerStatus.playing, 1100);
      report(PlayerStatus.playing, 1400);
      expect(
        handler.playbackState.value.updatePosition,
        const Duration(milliseconds: 1100),
      );
      report(PlayerStatus.playing, 2100);
      expect(
        handler.playbackState.value.updatePosition,
        const Duration(milliseconds: 2100),
      );
      report(PlayerStatus.paused, 2200);
      expect(
        handler.playbackState.value.updatePosition,
        const Duration(milliseconds: 2200),
      );
    },
  );
  test('paused buffering state does not advertise playing', () {
    report(PlayerStatus.paused, 1100, buffering: true);
    expect(handler.playbackState.value.playing, isFalse);
  });
  test(
    'new media item publishes even at same position and playback status',
    () {
      report(PlayerStatus.playing, 1100);
      handler.onVideoDetailChange(
        Part(part: 'next', duration: 100),
        2,
        'fixture',
      );
      report(PlayerStatus.playing, 1400);
      expect(
        handler.playbackState.value.updatePosition,
        const Duration(milliseconds: 1400),
      );
    },
  );
}
