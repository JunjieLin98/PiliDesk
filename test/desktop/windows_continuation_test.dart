import 'dart:async';

import 'package:PiliPlus/models_new/history/history.dart';
import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/models_new/later/data.dart';
import 'package:PiliPlus/models_new/later/list.dart';
import 'package:PiliPlus/pages/home/windows_resume.dart';
import 'package:flutter_test/flutter_test.dart';

HistoryItemModel row(
  int at,
  int? progress, {
  int? duration = 100,
  String type = 'archive',
  int? id = 1,
}) => HistoryItemModel(
  viewAt: at,
  title: '示例',
  cover: 'https://example.invalid/cover',
  history: History(oid: id, cid: 20, business: type),
  progress: progress,
  duration: duration,
);

void main() {
  test('newest resumable archive or episode, never infer a duration or restore completed playback', () {
    final chosen = row(60, 35);
    final bad = [
      row(100, -1),
      row(90, null),
      row(88, 22, duration: null),
      row(85, 0),
      row(83, 100),
      row(81, 111),
      row(79, 19, id: null),
      row(70, 17, type: 'live'),
      row(0, 8),
    ];
    expect(ResumeData.latest(bad), isNull);
    expect(
      ResumeData.latest([row(10, 10), ...bad, chosen, row(40, 25)]),
      same(chosen),
    );
    expect(chosen.playbackProgress, 35000);
    final episode = row(80, 21, type: 'pgc')..history.epid = 23;
    expect(ResumeData.latest([episode, chosen]), same(episode));
  });
  test('no reads for guest, private, paused or mixed account and no queue read for empty history', () async {
    var reads = 0;
    for (final allowed in [false, true]) {
      final loader = ResumeLoader(
        isAllowed: () => allowed,
        history: () async {
          reads++;
          return [];
        },
        later: () async => fail('unneeded later'),
      );
      expect(await loader.load(), isNull);
      expect(reads, allowed ? 1 : 0);
    }
    for (final args in [
      (0, 0, false, false),
      (8, 8, true, false),
      (8, 8, false, true),
      (8, 7, false, false),
      (8, 0, false, false),
    ]) {
      expect(
        ResumeLoader.permitted(args.$1, args.$2, args.$3, args.$4),
        isFalse,
      );
    }
    expect(ResumeLoader.permitted(8, 8, false, false), isTrue);
  });
  test(
    'coalesces reads and discards a late response after privacy change',
    () async {
      var reads = 0;
      var valid = true;
      final request = Completer<List<HistoryItemModel>>();
      final loader = ResumeLoader(
        isAllowed: () => valid,
        history: () {
          reads++;
          return request.future;
        },
        later: () async => fail('stale session'),
      );
      final a = loader.load();
      final b = loader.load();
      valid = false;
      request.complete([row(10, 5)]);
      expect(await a, isNull);
      expect(await b, isNull);
      expect(reads, 1);
    },
  );
  test('failed history collapses the pane and failed later cannot fabricate a queue', () async {
    final item = row(20, 7);
    final failure = ResumeLoader(
      isAllowed: () => true,
      history: () async => throw StateError('offline'),
      later: () async => fail('not reached'),
    );
    expect(await failure.load(), isNull);
    final partial = ResumeLoader(
      isAllowed: () => true,
      history: () async => [item],
      later: () async => throw StateError('offline'),
    );
    final result = await partial.load();
    expect(result?.item, same(item));
    expect(result?.queue, isEmpty);
    final later = LaterItemModel(
      title: '收藏的视频',
      bvid: 'BVtest',
      pic: 'https://example.invalid/v',
    );
    final ok = ResumeLoader(
      isAllowed: () => true,
      history: () async => [item],
      later: () async => LaterData(count: 8, list: [LaterItemModel(), later]),
    );
    final data = await ok.load();
    expect(data?.queue, [later]);
    expect(data?.count, 8);
  });
}
