import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'offline_http.dart';

class _Streams {
  final video = StreamController<Uint8List>();
  final audio = StreamController<Uint8List>();
  bool get active => video.hasListener && audio.hasListener;
  Future<void> finish() async {
    video.add(Uint8List.fromList([1, 2, 3, 4]));
    audio.add(Uint8List.fromList([5, 6, 7]));
    await Future.wait([video.close(), audio.close()]);
  }

  Future<void> dispose() async {
    await Future.wait([video.close(), audio.close()])
        .timeout(const Duration(seconds: 1), onTimeout: () => []);
  }
}

class _Gate {
  final entered = Completer<void>();
  final release = Completer<void>();
  void open() {
    if (!release.isCompleted) release.complete();
  }
}

class _Media implements HttpClientAdapter {
  final streams = <int, _Streams>{};
  final gates = <int, _Gate>{};
  final mediaRequests = <int>[];
  _Streams transfer(int cid) => streams.putIfAbsent(cid, _Streams.new);
  _Gate block(int cid) => gates.putIfAbsent(cid, _Gate.new);

  @override
  Future<ResponseBody> fetch(
    RequestOptions req,
    Stream<Uint8List>? input,
    Future<void>? cancel,
  ) async {
    if (req.path.endsWith('/skipSegments')) {
      return ResponseBody.fromString(
        '[]',
        200,
        headers: {
          'content-type': ['application/json'],
        },
      );
    }
    if (req.path.endsWith('.bin')) {
      final cid = int.parse(req.uri.pathSegments.first);
      mediaRequests.add(cid);
      final video = req.path.endsWith('video.bin');
      final stream = transfer(cid);
      return ResponseBody(
        video ? stream.video.stream : stream.audio.stream,
        200,
        headers: {
          'content-length': [video ? '4' : '3'],
          'etag': ['"fixture"'],
        },
      );
    }
    final cid = int.parse('${req.queryParameters['cid']}');
    if (gates[cid] case final gate?) {
      if (!gate.entered.isCompleted) gate.entered.complete();
      if (cancel == null) {
        await gate.release.future;
      } else {
        await Future.any<void>([
          gate.release.future,
          cancel.then<void>(
            (_) => throw DioException.requestCancelled(
              requestOptions: req,
              reason: 'fixture cancel',
            ),
          ),
        ]);
      }
    }
    return ResponseBody.fromString(
      jsonEncode({
        'code': 0,
        'data': {
          'quality': 80,
          'timelength': 60000,
          'accept_quality': [80],
          'support_formats': [
            {
              'quality': 80,
              'codecs': ['avc1.640028'],
            },
          ],
          'dash': {
            'duration': 60,
            'video': [
              {
                'id': 80,
                'codecs': 'avc1.640028',
                'base_url': 'https://fixture.invalid/$cid/video.bin',
                'codecid': 7,
              },
            ],
            'audio': [
              {
                'id': 30280,
                'codecs': 'mp4a.40.2',
                'base_url': 'https://fixture.invalid/$cid/audio.bin',
              },
            ],
          },
        },
      }),
      200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Future<void> _until(bool Function() predicate) async {
  final deadline = Stopwatch()..start();
  while (!predicate()) {
    if (deadline.elapsed > const Duration(seconds: 4)) {
      fail('Media queue did not settle');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  OfflineHttp(anonymous: true);
  late Directory root, page;
  late _Media media;
  late DownloadService service;
  setUp(() async {
    await GStorage.localCache.putAll({
      LocalCacheKey.timeStamp: DateTime.now().millisecondsSinceEpoch,
      LocalCacheKey.mixinKey: 'a' * 32,
    });
    await GStorage.setting.put(SettingBoxKey.enableSponsorBlock, false);
    root = await Directory.systemTemp.createTemp('pili-download-ownership-');
    page = await Directory.fromUri(root.uri.resolve('page/')).create();
    media = _Media();
    Request.dio.httpClientAdapter = media;
    service = DownloadService()..cachePlayInfo = false;
  });
  tearDown(() async {
    for (final gate in media.gates.values) {
      gate.open();
    }
    await service.cancelDownload(isDelete: true, downloadNext: false);
    await service.shutdown();
    for (final stream in media.streams.values) {
      await stream.dispose();
    }
    if (root.existsSync()) await root.delete(recursive: true);
  });

  Future<BiliDownloadEntryInfo> entry(int cid, {bool completed = false}) async {
    final dir = await Directory.fromUri(page.uri.resolve('c_$cid/')).create();
    final value =
        BiliDownloadEntryInfo(
            isCompleted: completed,
            totalBytes: completed ? 4 : 0,
            downloadedBytes: completed ? 4 : 0,
            title: 'fixture $cid',
            cover: '',
            typeTag: '80',
            preferedVideoQuality: 80,
            guessedTotalBytes: 0,
            totalTimeMilli: 60000,
            danmakuCount: 0,
            avid: 42,
            bvid: 'fixture',
            pageData: PageInfo(cid: cid, page: cid, hasAlias: false, tid: 0),
          )
          ..entryDirPath = dir.path
          ..pageDirPath = page.path
          ..status = completed ? DownloadStatus.completed : DownloadStatus.wait;
    for (final name in [PathUtils.coverName, PathUtils.danmakuName]) {
      await File.fromUri(dir.uri.resolve(name)).create();
    }
    await File.fromUri(dir.uri.resolve('entry.json'))
        .writeAsString(jsonEncode(value.toJson()));
    return value;
  }

  test(
    'P0-3 pause while resolving media never resurrects the canceled transfer',
    () async {
      final a = await entry(84);
      service.waitDownloadQueue.add(a);
      final gate = media.block(a.cid);
      final preparing = service.queueDownload(a);
      await gate.entered.future.timeout(const Duration(seconds: 4));
      try {
        await service
            .cancelDownload(isDelete: false, downloadNext: false)
            .timeout(const Duration(seconds: 3));
        expect(a.status, DownloadStatus.pause);
      } finally {
        gate.open();
        await preparing.timeout(const Duration(seconds: 4));
      }
      expect(a.status, DownloadStatus.pause);
      // Preparation was canceled before any media path was authorized.
      expect(Directory('${a.entryDirPath}/80').existsSync(), isFalse);
      expect(media.mediaRequests, isEmpty);
      expect(a.isCompleted, isFalse);
    },
  );

  test(
    'P0-3 deleting while resolving media cannot recreate the deleted entry',
    () async {
      final a = await entry(84);
      service.waitDownloadQueue.add(a);
      final gate = media.block(a.cid);
      final preparing = service.queueDownload(a);
      await gate.entered.future.timeout(const Duration(seconds: 4));
      try {
        await service
            .deleteDownload(entry: a, removeQueue: true, downloadNext: false)
            .timeout(const Duration(seconds: 3));
        expect(Directory(a.entryDirPath).existsSync(), isFalse);
      } finally {
        gate.open();
        await preparing.timeout(const Duration(seconds: 4));
      }
      expect(Directory(a.entryDirPath).existsSync(), isFalse);
      expect(service.waitDownloadQueue, isEmpty);
      expect(media.mediaRequests, isEmpty);
    },
  );

  test(
    'P0-4 deleting completed page preserves active and queued siblings',
    () async {
      final done = await entry(83, completed: true);
      final active = await entry(84);
      final waiting = await entry(85);
      service.downloadList.add(done);
      service.waitDownloadQueue.addAll([active, waiting]);
      await service.queueDownload(active);
      await _until(() => media.transfer(active.cid).active);
      await service.deletePage(pageDirPath: page.path);
      expect(service.downloadList, isNot(contains(done)));
      expect(Directory(done.entryDirPath).existsSync(), isFalse);
      expect(File('${active.entryDirPath}/entry.json').existsSync(), isTrue);
      expect(File('${waiting.entryDirPath}/entry.json').existsSync(), isTrue);
      expect(service.waitDownloadQueue, containsAll([active, waiting]));
      expect(media.transfer(active.cid).active, isTrue);
    },
  );

  test(
    'P0-4 deleting completed entries alone cannot remove a queued sibling',
    () async {
      final done = await entry(83, completed: true);
      final waiting = await entry(85);
      service.downloadList.add(done);
      service.waitDownloadQueue.add(waiting);
      await service.deletePage(pageDirPath: page.path);
      expect(service.downloadList, isNot(contains(done)));
      expect(Directory(done.entryDirPath).existsSync(), isFalse);
      expect(File('${waiting.entryDirPath}/entry.json').existsSync(), isTrue);
      expect(service.waitDownloadQueue, contains(waiting));
    },
  );

  test('P0-3 completion under Windows metadata lock stays coherent when switching entries', () async {
    final a = await entry(84);
    final b = await entry(85);
    service.waitDownloadQueue.addAll([a, b]);
    await service.queueDownload(a);
    await _until(() => media.transfer(a.cid).active);
    expect(await service.updateUgcSegments(a), isTrue);
    final file = File('${a.entryDirPath}/entry.json');
    final handle = await file.open();
    Future<void>? switching;
    try {
      await media.transfer(a.cid).finish();
      // Observe an actual same-volume staging directory while rename is blocked.
      await _until(
        () =>
            Directory(a.entryDirPath)
                .listSync()
                .any((entity) => entity.path.contains('.pilidesk-entry-')),
      );
      switching = service.queueDownload(b);
      // Fixed implementations may serialize the switch behind completion; give
      // the already-requested switch a chance to reach a preparation seam.
      final observation = Stopwatch()..start();
      while (service.curDownload.value?.cid != b.cid &&
          observation.elapsed < const Duration(milliseconds: 250)) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    } finally {
      await handle.close();
    }
    await switching.timeout(const Duration(seconds: 4));
    await _until(() => a.isCompleted);
    expect(
      (await service.readEntryMetadata(a.entryDirPath))?['is_completed'],
      isTrue,
    );
    expect(service.downloadList, contains(a));
    expect(service.waitDownloadQueue, isNot(contains(a)));
    expect(service.curDownload.value, same(b));
  }, skip: !Platform.isWindows);
}
