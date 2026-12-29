import 'dart:async';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/pgc_episode_type.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/episode.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/result.dart';
import 'package:PiliPlus/models_new/video/video_detail/episode.dart'
    hide EpisodeItem;
import 'package:PiliPlus/pages/video/introduction/pgc/controller.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'offline_http.dart';

class FixturePgc extends PgcIntroController {
  FixturePgc() {
    seasonId = 1;
    epId = 11;
    isPgc = false;
    pgcItem = PgcInfoModel(
      seasonId: 1,
      episodes: [EpisodeItem(id: 11, cid: 111)],
    );
    heroTag = 'fixture';
  }
  bool closed = false;
  int changed = 0;
  Completer<bool>? episodeGate;
  final pending = Completer<LoadingState<PgcInfoModel>>();
  @override
  bool get isClosed => closed;
  @override
  Future<LoadingState<PgcInfoModel>> fetchSeasonInfo(int seasonId, int epId) =>
      pending.future;
  @override
  Future<bool> onChangeEpisode(
    BaseEpisodeItem episode, {
    PgcEpisodeType? episodeType,
  }) async {
    changed++;
    return await episodeGate?.future ?? true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  OfflineHttp();
  for (final close in [true, false]) {
    testWidgets('season response ignores departed owner: close=$close', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: FlutterSmartDialog.init(),
          home: const Scaffold(body: SizedBox()),
        ),
      );
      final c = FixturePgc();
      final result = c.changeSeason(2, 1);
      await tester.pump();
      if (close) {
        c.closed = true;
      } else {
        c.epId = 12;
      }
      c.pending.complete(
        Success(
          PgcInfoModel(seasonId: 2, episodes: [EpisodeItem(id: 21, cid: 211)]),
        ),
      );
      await tester.pump();
      expect(await result, isFalse);
      expect(c.changed, 0);
      expect(c.seasonId, 1);
      await tester.pumpAndSettle();
    });
  }
  testWidgets(
    'season change waits for episode selection and restores previous metadata on failure',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: FlutterSmartDialog.init(),
          home: const Scaffold(body: SizedBox()),
        ),
      );
      final c = FixturePgc()..episodeGate = Completer<bool>();
      final previous = c.pgcItem;
      var completed = false;
      final result = c.changeSeason(2, 1).then((value) {
        completed = true;
        return value;
      });
      await tester.pump();
      c.pending.complete(
        Success(
          PgcInfoModel(seasonId: 2, episodes: [EpisodeItem(id: 21, cid: 211)]),
        ),
      );
      await tester.pump();
      expect(c.changed, 1);
      expect(completed, isFalse);
      c.episodeGate!.complete(false);
      await tester.pump();
      expect(await result, isFalse);
      expect(identical(c.pgcItem, previous), isTrue);
      expect(c.seasonId, 1);
      expect(c.seasonIndex, 0);
      await tester.pumpAndSettle();
    },
  );
  testWidgets('successful season switch commits only after episode selection', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: FlutterSmartDialog.init(),
        home: const Scaffold(body: SizedBox()),
      ),
    );
    final c = FixturePgc()..episodeGate = Completer<bool>();
    final target = PgcInfoModel(
      seasonId: 2,
      episodes: [EpisodeItem(id: 21, cid: 211)],
    );
    final result = c.changeSeason(2, 1);
    await tester.pump();
    c.pending.complete(Success(target));
    await tester.pump();
    c.episodeGate!.complete(true);
    await tester.pump();
    expect(await result, isTrue);
    expect(identical(c.pgcItem, target), isTrue);
    expect(c.seasonId, 2);
    expect(c.seasonIndex, 1);
    await tester.pumpAndSettle();
  });
}
