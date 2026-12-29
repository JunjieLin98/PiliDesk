import 'dart:async';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/model_hot_video_item.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/models_new/video/video_detail/episode.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/pages/video/introduction/local/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/pages/video/related/controller.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'offline_http.dart';

class FixturePlayer extends Fake implements PlPlayerController {
  @override
  PlayRepeat playRepeat = PlayRepeat.listCycle;
  @override
  bool get showRelatedVideo => true;
  @override
  bool get sourceReady => true;
  @override
  bool get isCompleted => true;
  int repeats = 0;
  @override
  Future<void> play({bool repeat = false, bool hideControls = true}) async {
    if (repeat) repeats++;
  }
}

class FixtureDetail extends Fake implements VideoDetailController {
  @override
  final FixturePlayer plPlayerController = FixturePlayer();
  @override
  String bvid = 'A';
  @override
  final cid = 1.obs;
  @override
  bool ownsPlayback = true;
  @override
  bool get sourceReady => ownsPlayback;
  @override
  Object? blockPlaybackIdentity = Object();
  @override
  bool get isPlayAll => false;
}

class FixtureEntry extends Fake implements BiliDownloadEntryInfo {}

class FixtureLocal extends LocalIntroController {
  FixtureLocal(List<BiliDownloadEntryInfo> entries, int current) {
    list = entries.obs;
    index.value = current;
  }
  final _fixture = FixtureDetail();
  @override
  FixtureDetail get videoDetailCtr => _fixture;
  final selected = <int>[];
  @override
  void playIndex(int index, {BiliDownloadEntryInfo? entry}) {
    selected.add(index);
  }
}

class FixtureRelated extends RelatedController {
  FixtureRelated({String? source}) : super(autoQuery: false, bvid: source);
  final requests = <Completer<LoadingState<List<HotVideoItemModel>?>>>[];
  @override
  Future<LoadingState<List<HotVideoItemModel>?>> customGetData() {
    final pending = Completer<LoadingState<List<HotVideoItemModel>?>>();
    requests.add(pending);
    return pending.future;
  }
}

class FixtureUgc extends UgcIntroController {
  FixtureUgc() {
    heroTag = 'fixture-related';
    videoDetailCtr.plPlayerController.playRepeat = PlayRepeat.autoPlayRelated;
  }
  final _fixture = FixtureDetail();
  @override
  FixtureDetail get videoDetailCtr => _fixture;
  final selected = <String?>[];
  @override
  Future<bool> onChangeEpisode(
    BaseEpisodeItem episode, {
    bool isStein = false,
  }) async {
    selected.add(episode.bvid);
    return true;
  }
}

class FixtureItem extends Fake implements HotVideoItemModel {
  FixtureItem(this.bvid);
  @override
  final String bvid;
  @override
  int get aid => 77;
  @override
  int get cid => 88;
  @override
  String get cover => '';
}

HotVideoItemModel item(String bvid) => FixtureItem(bvid);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  OfflineHttp();
  tearDown(Get.reset);
  test('empty offline cyclic queue does not select any item', () {
    final local = FixtureLocal([], -1);
    expect(local.nextPlay(), isFalse);
    expect(local.selected, isEmpty);
  });
  test('missing offline current entry is not implicit first item', () {
    final local = FixtureLocal([FixtureEntry(), FixtureEntry()], -1);
    expect(local.nextPlay(), isFalse);
    expect(local.selected, isEmpty);
  });
  test('offline inactive playback cannot select adjacent item', () {
    final local = FixtureLocal([FixtureEntry(), FixtureEntry()], 0);
    local.videoDetailCtr.ownsPlayback = false;
    expect(local.nextPlay(), isFalse);
    expect(local.selected, isEmpty);
  });
  test('offline index after end cannot choose previous', () {
    final local = FixtureLocal([FixtureEntry(), FixtureEntry()], 2);
    expect(local.prevPlay(), isFalse);
    expect(local.selected, isEmpty);
  });

  Future<FixtureRelated> mount(WidgetTester t) async {
    late FixtureRelated related;
    await t.pumpWidget(
      GetMaterialApp(
        home: const Scaffold(body: Text('root')),
        getPages: [
          GetPage(
            name: '/fixture',
            page: () {
              related = Get.put<RelatedController>(
                FixtureRelated(),
                tag: 'fixture-related',
              ) as FixtureRelated;
              return const Scaffold(body: Text('fixture'));
            },
          ),
        ],
      ),
    );
    Get.toNamed('/fixture', arguments: {'bvid': 'A'});
    await t.pumpAndSettle();
    return related;
  }

  testWidgets('loading related is accepted rather than exiting immediately', (
    t,
  ) async {
    final related = await mount(t);
    final ugc = FixtureUgc();
    final pending = related.queryData();
    final accepted = ugc.nextPlayOnCompletion();
    expect(accepted, isA<Future<bool>>());
    expect(ugc.playRelated(), isTrue);
    expect(related.requests, hasLength(1));
    related.requests.single.complete(Success([item('next')]));
    await pending;
    expect(await accepted, isTrue);
    await t.pump();
    expect(ugc.selected, ['next']);
  });
  test('single offline cycle uses the source-owned replay', () {
    final local = FixtureLocal([FixtureEntry()], 0);
    expect(local.nextPlay(), isTrue);
    expect(local.videoDetailCtr.plPlayerController.repeats, 1);
    local.videoDetailCtr.ownsPlayback = false;
    expect(local.nextPlay(), isFalse);
    expect(local.videoDetailCtr.plPlayerController.repeats, 1);
  });
  for (final change in ['source', 'mode', 'ownership']) {
    testWidgets('pending related ignores changed $change', (t) async {
      final related = await mount(t);
      final ugc = FixtureUgc();
      final accepted = ugc.nextPlayOnCompletion();
      expect(accepted, isA<Future<bool>>());
      switch (change) {
        case 'source':
          ugc.videoDetailCtr.blockPlaybackIdentity = Object();
        case 'mode':
          ugc.videoDetailCtr.plPlayerController.playRepeat = PlayRepeat.pause;
        case 'ownership':
          ugc.videoDetailCtr.ownsPlayback = false;
      }
      related.requests.single.complete(Success([item('stale')]));
      expect(await accepted, isTrue);
      expect(ugc.selected, isEmpty);
    });
  }
  testWidgets(
    'failed related completion reports no continuation only after response',
    (t) async {
      final related = await mount(t);
      final ugc = FixtureUgc();
      final accepted = ugc.nextPlayOnCompletion();
      expect(accepted, isA<Future<bool>>());
      related.requests.single.complete(const Error('fixture failed'));
      expect(await accepted, isFalse);
      expect(ugc.selected, isEmpty);
    },
  );
  test('explicit related source does not depend on route arguments', () {
    final related = FixtureRelated(source: 'explicit');
    expect(related.bvid, 'explicit');
  });
  testWidgets('switching from pending related A to B ignores late A', (
    t,
  ) async {
    final related = await mount(t);
    final ugc = FixtureUgc();
    final old = ugc.nextPlayOnCompletion();
    ugc.videoDetailCtr.bvid = 'B';
    ugc.videoDetailCtr.blockPlaybackIdentity = Object();
    final newer = ugc.nextPlayOnCompletion();
    expect(related.requests, hasLength(2));
    related.requests.last.complete(Success([item('new-related')]));
    expect(await newer, isTrue);
    related.requests.first.complete(Success([item('old-related')]));
    expect(await old, isTrue);
    expect(ugc.selected, ['new-related']);
    expect(related.readyFor('B'), isTrue);
  });
  testWidgets('stale cached results cannot autoplay after episode switch', (
    t,
  ) async {
    final related = await mount(t);
    final ugc = FixtureUgc();
    final pending = related.queryData();
    related.requests.single.complete(Success([item('old-related')]));
    await pending;
    ugc.videoDetailCtr.bvid = 'B';
    related.bvid = 'B';
    final newer = related.queryData();
    ugc.playRelated();
    expect(ugc.selected, isEmpty);
    related.requests.last.complete(Success([item('new-related')]));
    await newer;
    await t.pump();
    expect(ugc.selected, ['new-related']);
  });
}
