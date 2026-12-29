import 'dart:typed_data';

import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart';
import 'package:PiliPlus/grpc/bilibili/pagination.pb.dart';
import 'package:PiliPlus/grpc/grpc_req.dart';
import 'package:PiliPlus/grpc/reply.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:dio/dio.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';

import 'offline_http.dart';

class ReplyFixture implements HttpClientAdapter {
  ReplyFixture(this.page);
  final MainListReply Function(int, String) page;
  final offsets = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    final req = MainListReq.fromBuffer(
      GrpcReq.decompressProtobuf(options.data as Uint8List),
    );
    offsets.add(req.pagination.offset);
    // Safety fuse: even on the old recursive implementation, the test
    // cannot issue unbounded requests or contact any real server.
    if (offsets.length > 8) {
      return ResponseBody.fromBytes(
        [],
        200,
        headers: {
          'grpc-status': ['1'],
        },
      );
    }
    final result = page(offsets.length, req.pagination.offset);
    return ResponseBody.fromBytes(
      GrpcReq.compressProtobuf(result.writeToBuffer()),
      200,
      headers: {
        'content-type': ['application/grpc'],
        'grpc-status': ['0'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

MainListReply empty(String next, {bool end = false}) => MainListReply(
  paginationReply: FeedPaginationReply(nextOffset: next),
  cursor: CursorReply(isEnd: end),
);
Future<LoadingState<MainListReply>> request(String? offset) =>
    ReplyGrpc.mainList(
      type: 1,
      oid: 123,
      mode: Mode.MAIN_LIST_HOT,
      offset: offset,
    );

void main() {
  OfflineHttp();
  setUp(() {
    ReplyGrpc.antiGoodsReply = false;
    ReplyGrpc.blockAtOnlyReply = false;
    ReplyGrpc.blockReplyAtCount = null;
    ReplyGrpc.enableFilter = false;
  });
  test('repeated reply cursor cannot cause an unbounded sequence', () async {
    final adapter = ReplyFixture((_, _) => empty('same'));
    Request.dio.httpClientAdapter = adapter;
    final result = await request('same');
    expect(adapter.offsets, ['same']);
    expect(result.isSuccess, isFalse);
  });
  test(
    'consecutive empty pages have a finite automatic fetch budget',
    () async {
      final adapter = ReplyFixture((count, _) => empty('next-$count'));
      Request.dio.httpClientAdapter = adapter;
      final result = await request(null);
      expect(adapter.offsets.length, 5);
      expect(result.isSuccess, isFalse);
    },
  );
  test(
    'a later visible page is still returned with the correct cursor',
    () async {
      final adapter = ReplyFixture(
        (count, _) => count == 1
            ? empty('next')
            : MainListReply(
                cursor: CursorReply(isEnd: false),
                paginationReply: FeedPaginationReply(nextOffset: 'later'),
                replies: [
                  ReplyInfo(
                    id: Int64(42),
                    mid: Int64(99),
                    content: Content(message: 'fixture-visible'),
                  ),
                ],
              ),
      );
      Request.dio.httpClientAdapter = adapter;
      final result = await request(null);
      expect(adapter.offsets, ['', 'next']);
      expect(result.isSuccess, isTrue);
      expect(result.data.replies.single.id, Int64(42));
      expect(result.data.paginationReply.nextOffset, 'later');
    },
  );
  test('natural end remains a success without extra requests', () async {
    final adapter = ReplyFixture((_, _) => empty('', end: true));
    Request.dio.httpClientAdapter = adapter;
    final result = await request(null);
    expect(adapter.offsets.length, 1);
    expect(result.isSuccess, isTrue);
  });
}
