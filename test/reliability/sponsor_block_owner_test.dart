import 'dart:async';

import 'package:PiliPlus/common/widgets/pair.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/skip_type.dart';
import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' show Color;
import 'package:media_kit/media_kit.dart';

class FixtureBlockConfig with BlockConfigMixin {
  @override
  bool get enablePgcSkip => false;
  @override
  bool get enableBlock => true;
  @override
  double get blockLimit => 0.0;
  @override
  List<Pair<SegmentType, SkipType>> get blockSettings => SegmentType.values
      .map((item) => Pair(first: item, second: SkipType.alwaysSkip))
      .toList();
  @override
  List<Color> get blockColor =>
      SegmentType.values.map((item) => item.color).toList();
  @override
  Set<String> get enableList =>
      SegmentType.values.map((item) => item.name).toSet();
}

class FixturePlayer extends Fake implements Player {
  final positions = StreamController<Duration>.broadcast(sync: true);
  final buffers = StreamController<Duration>.broadcast(sync: true);
  @override
  late final stream = PlayerStream(
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    positions.stream,
    const Stream.empty(),
    const Stream.empty(),
    buffers.stream,
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
  );
}

class FixtureBlock extends GetxController with BlockMixin {
  FixtureBlock(this.player);
  @override
  final FixturePlayer player;
  @override
  Object? blockPlaybackIdentity = Object();
  @override
  bool blockPlaybackActive = true;
  @override
  final blockConfig = FixtureBlockConfig();
  @override
  final bool autoPlay = false, preInitPlayer = false, isUgc = true;
  @override
  final int timeLength = 20000, currPosInMilliseconds = 0;
  final skips = <String>[];
  @override
  Future<void> onSeek(Duration duration) async {}
  @override
  Future<void> onSkip(SegmentModel item, {bool isSkip = true}) async {
    skips.add(item.uuid);
  }
}

SegmentItemModel segment(String uuid, {List<int>? times}) => SegmentItemModel(
  category: SegmentType.sponsor.name,
  segment: times ?? [1000, 5000],
  uuid: uuid,
  videoDuration: 20000,
);

Future<void> start(
  FixtureBlock block,
  FixturePlayer player, {
  bool Function()? active,
}) async {
  final pending = block.initSkip(active: active);
  player.buffers.add(const Duration(seconds: 8));
  await pending;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FixturePlayer player;
  late FixtureBlock block;
  setUp(() {
    player = FixturePlayer();
    block = FixtureBlock(player)..handleSBData([segment('fixture')]);
  });
  tearDown(() async {
    block.cancelBlockListener();
    await player.buffers.close();
    await player.positions.close();
  });

  test(
    'cancel during pending startup cannot resurrect a position subscription',
    () async {
      final pending = block.initSkip();
      block.cancelBlockListener();
      player.buffers.add(const Duration(seconds: 8));
      await pending;
      expect(block.blockListener, isNull);
      expect(player.positions.hasListener, isFalse);
    },
  );

  test(
    'parallel initialization leaves only one subscription which cancel removes',
    () async {
      final a = block.initSkip();
      final b = block.initSkip();
      player.buffers.add(const Duration(seconds: 8));
      await Future.wait([a, b]);
      expect(player.positions.hasListener, isTrue);
      block.cancelBlockListener();
      expect(player.positions.hasListener, isFalse);
    },
  );

  test(
    'source owner loss prevents old listener from seeking shared player',
    () async {
      var active = true;
      await start(block, player, active: () => active);
      active = false;
      player.positions.add(const Duration(seconds: 2));
      expect(block.skips, isEmpty);
    },
  );

  test('active source still skips valid segment', () async {
    await start(block, player, active: () => true);
    player.positions.add(const Duration(seconds: 2));
    expect(block.skips, ['fixture']);
  });

  test('malformed segment does not discard valid sibling', () async {
    block
      ..resetBlock()
      ..handleSBData([
        segment('bad', times: [1000]),
        segment('valid'),
      ]);
    expect(block.segmentProgressList, hasLength(1));
    await start(block, player);
    player.positions.add(const Duration(seconds: 2));
    expect(block.skips, ['valid']);
  });

  test('repeated segment metadata does not duplicate the segment bar', () {
    block.handleSBData([segment('fixture')]);
    expect(block.segmentProgressList, hasLength(1));
  });
  test('reset clears stale segment prompts while preserving unrelated episode prompt', () {
    final prompt = SegmentModel(
      uuid: 'stale',
      segmentType: SegmentType.sponsor,
      segment: (1000, 5000),
      skipType: SkipType.skipManually,
    );
    block.listData.addAll([prompt, 7]);
    block.resetBlock();
    expect(block.listData, [7]);
  });
  test('stale prompt removal index cannot delete a different prompt', () {
    block.listData.addAll([1, 2]);
    block.onRemoveItem(0, 2);
    expect(block.listData, [1]);
  });

  test(
    'same shared Player with replaced media identity rejects old subscriber',
    () async {
      await start(block, player);
      block.blockPlaybackIdentity = Object();
      player.positions.add(const Duration(seconds: 2));
      expect(block.skips, isEmpty);
      expect(player.positions.hasListener, isFalse);
    },
  );
  test('hidden/unready source never attaches', () async {
    block.blockPlaybackActive = false;
    await start(block, player);
    expect(block.blockListener, isNull);
    expect(player.positions.hasListener, isFalse);
  });
  test('updated UUID replaces previous segment instead of extending duplicate bars', () async {
    block.handleSBData([
      segment('fixture', times: [8000, 12000]),
    ]);
    expect(block.segmentProgressList, hasLength(1));
    await start(block, player);
    player.positions.add(const Duration(seconds: 2));
    expect(block.skips, isEmpty);
    player.positions.add(const Duration(seconds: 9));
    expect(block.skips, ['fixture']);
  });
  test('stale initialization cannot revoke the active listener', () async {
    await start(block, player, active: () => true);
    await start(block, player, active: () => false);
    expect(player.positions.hasListener, isTrue);
    player.positions.add(const Duration(seconds: 2));
    expect(block.skips, ['fixture']);
  });
}
