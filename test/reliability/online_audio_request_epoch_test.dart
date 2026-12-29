import 'dart:async';

import 'package:PiliPlus/grpc/bilibili/app/listener/v1.pb.dart';
import 'package:PiliPlus/grpc/bilibili/pagination.pb.dart';
import 'package:flutter/widgets.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/audio/online_controller.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';

import 'offline_http.dart';

class FixtureOnlineAudio extends OnlineAudioController {
  FixtureOnlineAudio() {
    itemType = 1;
    id = Int64(99);
    from = PlaylistSource.DEFAULT;
    oid = Int64(99);
    subId = [Int64(999)];
    playlist = [
      DetailItem(
        item: PlayItem(oid: Int64(1), itemType: 1, subId: [Int64(101)]),
      ),
      DetailItem(
        item: PlayItem(oid: Int64(2), itemType: 2, subId: [Int64(201)]),
      ),
    ];
  }
  @override
  bool get enableSponsorBlock => false;
  bool closed = false;
  @override
  bool get isClosed => closed;
  final pending = <Completer<LoadingState<PlayURLResp>>>[];
  final opened = <String>[];
  final updated = <Int64>[];
  @override
  Future<LoadingState<PlayURLResp>> fetchAudioPlayUrl({
    required int itemType,
    required Int64 oid,
    required List<Int64> subId,
  }) {
    final c = Completer<LoadingState<PlayURLResp>>();
    pending.add(c);
    return c.future;
  }

  final listPending = <Completer<LoadingState<PlaylistResp>>>[];
  @override
  Future<LoadingState<PlaylistResp>> fetchAudioPlayList({
    required Int64 id,
    Int64? oid,
    List<Int64>? subId,
    int? itemType,
    PlaylistSource? from,
    String? next,
    Int64? extraId,
    required ListOrder order,
  }) {
    final c = Completer<LoadingState<PlaylistResp>>();
    listPending.add(c);
    return c.future;
  }

  @override
  Future<void> onOpenMedia(String url, {bool grpc = true}) async {
    opened.add(url);
  }

  @override
  void updateCurrItem(DetailItem item) {
    updated.add(item.item.oid);
  }
}

PlayURLResp response(String url) => PlayURLResp(
  playerInfo: [
    MapEntry(
      Int64(1),
      PlayInfo(
        playUrl: PlayURL(durl: [ResponseUrl(url: url)]),
      ),
    ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  OfflineHttp();
  test('stale audio URL cannot replace latest selected audio item', () async {
    final c = FixtureOnlineAudio()
      ..playIndex(0)
      ..playIndex(1);
    c.pending[1].complete(Success(response('https://fixture.invalid/new.mp4')));
    await Future<void>.delayed(Duration.zero);
    c.pending[0].complete(Success(response('https://fixture.invalid/old.mp4')));
    await Future<void>.delayed(Duration.zero);
    expect(c.opened, ['https://fixture.invalid/new.mp4']);
    expect(c.updated, [Int64(2)]);
  });
  test('closed online audio controller ignores a late playable URL', () async {
    final c = FixtureOnlineAudio()
      ..playIndex(0)
      ..closed = true
      ..pending.single.complete(
        Success(response('https://fixture.invalid/old.mp4')),
      );
    await Future<void>.delayed(Duration.zero);
    expect(c.opened, isEmpty);
    expect(c.updated, isEmpty);
  });
  test(
    'missing audio in successful response cannot claim a selected item',
    () async {
      final c = FixtureOnlineAudio()
        ..playIndex(0)
        ..pending.single.complete(Success(PlayURLResp()));
      await Future<void>.delayed(Duration.zero);
      expect(c.opened, isEmpty);
      expect(c.updated, isEmpty);
    },
  );
  test('invalid playlist index leaves selection unchanged', () {
    final c = FixtureOnlineAudio()
      ..playIndex(-1)
      ..playIndex(2);
    expect(c.index, isNull);
    expect(c.pending, isEmpty);
  });
  test('UGC classification follows current item type', () {
    final c = FixtureOnlineAudio();
    expect(c.isUgc, isTrue);
    c.itemType = 2;
    expect(c.isUgc, isFalse);
  });
  test('failed audio selection preserves previous selection and lets the same item retry', () async {
    final c = FixtureOnlineAudio()
      ..playIndex(0)
      ..pending.single.complete(Success(PlayURLResp()));
    await Future<void>.delayed(Duration.zero);
    expect(c.index, isNull);
    expect(c.oid, Int64(99));
    expect(c.subId, [Int64(999)]);
    c.playIndex(0);
    expect(c.pending.length, 2);
    c.pending.last.complete(
      Success(response('https://fixture.invalid/retry.mp4')),
    );
    await Future<void>.delayed(Duration.zero);
    expect(c.index, 0);
    expect(c.oid, Int64(1));
    expect(c.opened, ['https://fixture.invalid/retry.mp4']);
  });
  DetailItem item(int id) => DetailItem(
    item: PlayItem(oid: Int64(id), itemType: 1, subId: [Int64(id * 10)]),
  );
  PlaylistResp page(List<int> ids, {String next = 'next', bool end = false}) =>
      PlaylistResp(
        list: ids.map(item),
        reachStart: true,
        reachEnd: end,
        paginationReply: PaginationReply(next: next),
      );
  for (final kind in ['duplicate', 'empty', 'stale']) {
    testWidgets('audio list pagination preserves cursor ownership: $kind', (
      tester,
    ) async {
      late BuildContext context;
      await tester.pumpWidget(
        Builder(
          builder: (value) {
            context = value;
            return const SizedBox();
          },
        ),
      );
      final c = FixtureOnlineAudio()
        ..onChangeOrder(ListOrder.ORDER_REVERSE)
        ..listPending.single.complete(
          Success(page([99], next: kind == 'empty' ? '' : 'cursor')),
        );
      await tester.pump();
      final one = c.loadNext(context);
      if (kind == 'empty') {
        expect(c.listPending.length, 1);
        await one;
        return;
      }
      if (kind == 'duplicate') {
        final two = c.loadNext(context);
        expect(c.listPending.length, 2);
        c.listPending.last.complete(Success(page([100], end: true)));
        await tester.pump();
        await Future.wait([one, two]);
        expect(c.playlist!.map((e) => e.item.oid.toInt()), [99, 100]);
      } else {
        c.onChangeOrder(ListOrder.ORDER_RANDOM);
        c.listPending.last.complete(Success(page([99, 101], end: true)));
        await tester.pump();
        c.listPending[1].complete(Success(page([100], end: true)));
        await tester.pump();
        await one;
        expect(c.playlist!.map((e) => e.item.oid.toInt()), [99, 101]);
      }
    });
  }
}
