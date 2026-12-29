import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/grpc/grpc_req.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models/user/danmaku_rule.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/pages/danmaku/controller.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'offline_http.dart';

class FixturePlayer extends Fake implements PlPlayerController {
  @override
  final mergeDanmaku = false;
  @override
  final filters = RuleFilter.empty();
  @override
  final midHash = 'fixture';
  @override
  final dmState = <int>{};
  @override
  late DataSource dataSource;
}

FileSource fileSource(String dir) => FileSource.fromEntry(
  BiliDownloadEntryInfo(
    isCompleted: true,
    totalBytes: 1,
    downloadedBytes: 1,
    title: 'fixture',
    typeTag: '80',
    cover: '',
    preferedVideoQuality: 80,
    guessedTotalBytes: 1,
    totalTimeMilli: 1000,
    danmakuCount: 1,
    avid: 1,
    bvid: 'fixture',
  )..entryDirPath = dir,
);
DmSegMobileReply reply(String text, {int state = 0}) => DmSegMobileReply(
  state: state,
  elems: [DanmakuElem(progress: 1000, content: text)],
);

class DanmakuAdapter implements HttpClientAdapter {
  final started = Completer<void>(), release = Completer<void>();
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    final req = DmSegMobileReq.fromBuffer(
      GrpcReq.decompressProtobuf(options.data as Uint8List),
    );
    final old = req.oid.toInt() == 1;
    if (old) {
      started.complete();
      await release.future;
    }
    return ResponseBody.fromBytes(
      GrpcReq.compressProtobuf(
        reply(old ? 'old' : 'new', state: old ? 1 : 0).writeToBuffer(),
      ),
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

Future<List<String>> waitFor(PlDanmakuController controller) async {
  for (var i = 0; i < 100; i++) {
    final values = controller.getCurrentDanmaku(1000);
    if (values != null && values.isNotEmpty) {
      return values.map((e) => e.content).toList();
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  return [];
}

void main() {
  OfflineHttp(anonymous: true);
  test('offline danmaku reloads the new file after changing cid', () async {
    final temp = await Directory.systemTemp.createTemp('pilidesk-dm-fixture-');
    try {
      final a = await Directory('${temp.path}/a').create(),
          b = await Directory('${temp.path}/b').create();
      await File('${a.path}/${PathUtils.danmakuName}')
          .writeAsBytes(reply('old').writeToBuffer());
      await File('${b.path}/${PathUtils.danmakuName}')
          .writeAsBytes(reply('new').writeToBuffer());
      final player = FixturePlayer()..dataSource = fileSource(a.path);
      final controller = PlDanmakuController(1, player, true);
      expect(await waitFor(controller), ['old']);
      player.dataSource = fileSource(b.path);
      controller.reset(2);
      expect(await waitFor(controller), ['new']);
      controller.dispose();
    } finally {
      await temp.delete(recursive: true);
    }
  });
  test(
    'late old online response cannot pollute new cid or closed-state marker',
    () async {
      final player = FixturePlayer();
      final adapter = DanmakuAdapter();
      Request.dio.httpClientAdapter = adapter;
      final controller = PlDanmakuController(1, player, false);
      final old = controller.queryDanmaku(0);
      await adapter.started.future.timeout(const Duration(seconds: 5));
      controller.reset(2);
      await controller.queryDanmaku(0);
      adapter.release.complete();
      await old;
      expect(controller.getCurrentDanmaku(1000)!.map((e) => e.content), [
        'new',
      ]);
      expect(player.dmState.contains(2), isFalse);
      controller.dispose();
    },
  );
  test('disposing while online fetch is pending ignores completion', () async {
    final player = FixturePlayer();
    final adapter = DanmakuAdapter();
    Request.dio.httpClientAdapter = adapter;
    final controller = PlDanmakuController(1, player, false);
    final pending = controller.queryDanmaku(0);
    await adapter.started.future.timeout(const Duration(seconds: 5));
    controller.dispose();
    adapter.release.complete();
    await pending;
    expect(controller.getCurrentDanmaku(1000), isNull);
    expect(player.dmState, isEmpty);
  });
}
