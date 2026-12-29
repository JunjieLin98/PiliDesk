import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/episode.dart' as pgc;
import 'package:PiliPlus/models_new/pgc/pgc_info_model/result.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/models_new/video/video_detail/page.dart';
import 'package:PiliPlus/models_new/video/video_play_info/subtitle.dart';
import 'package:PiliPlus/pages/download/search/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/subtitle_file_reader.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'offline_http.dart';

ResponseBody _json(Object data) => ResponseBody.fromString(
  jsonEncode({'code': 0, 'data': data}),
  200,
  headers: {
    'content-type': ['application/json'],
  },
);

class _Adapter implements HttpClientAdapter {
  final preparations = <int>[];
  final preparationAccounts = <Account?>[];
  final transfers = <RequestOptions>[];
  final delayed = Completer<void>();
  Future<void> Function()? beforeMedia;
  String query = '';
  String host = 'fixture.invalid';
  String folder = '';
  int codecId = 7;
  String codecName = 'avc1.640028';
  bool truncatedMp4 = false;
  bool blockFirst = false;
  bool segmented = false;
  bool noAudio = false;
  bool badAudio = false;
  bool stallVideo = false;
  bool stallAudio = false;
  final pausedStream = StreamController<Uint8List>();
  Future<ResponseBody> Function(RequestOptions)? playInfo, subtitle;
  @override
  Future<ResponseBody> fetch(
    RequestOptions req,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    if (req.uri.path.endsWith('.sub')) return subtitle!(req);
    if (req.uri.path.endsWith('.bin')) {
      transfers.add(req);
      await beforeMedia?.call();
      final video = req.uri.path.endsWith('video.bin');
      if (truncatedMp4) return ResponseBody.fromBytes([1, 2], 200, headers: {});
      if (video ? stallVideo : stallAudio) {
        return ResponseBody(
          pausedStream.stream,
          200,
          headers: {
            'content-length': ['4'],
            'etag': ['"strong"'],
          },
        );
      }
      if (req.headers['range'] == 'bytes=4-') {
        return ResponseBody.fromBytes(
          [],
          416,
          headers: {
            'content-range': ['bytes */4'],
            'etag': ['"strong"'],
          },
        );
      }
      final resumed = req.headers['range'] == 'bytes=2-';
      return ResponseBody.fromBytes(
        !video && badAudio
            ? [1]
            : resumed
            ? [3, 4]
            : [1, 2, 3, 4],
        resumed ? 206 : 200,
        headers: {
          'content-length': [resumed ? '2' : '4'],
          if (resumed) 'content-range': ['bytes 2-3/4'],
          'etag': ['"strong"'],
        },
      );
    }
    if (!req.queryParameters.containsKey('qn')) return playInfo!(req);
    final cid = int.parse('${req.queryParameters['cid']}');
    preparations.add(cid);
    preparationAccounts.add(req.extra['account'] as Account?);
    final first = preparations.length == 1;
    if (first && blockFirst) await delayed.future;
    final code = first && blockFirst ? 64 : 80;
    return _json({
      'quality': code,
      'timelength': 60000,
      'accept_quality': [code],
      'support_formats': [
        {
          'quality': code,
          'codecs': ['avc1.640028'],
        },
      ],
      if (segmented || truncatedMp4) ...{
        'format': 'mp4',
        'durl': [
          for (final name in ['video', if (segmented) 'next'])
            {
              'url': 'https://fixture.invalid/$cid/$name.bin',
              'length': 30000,
              'size': 4,
            },
        ],
      } else
        'dash': {
          'duration': 60,
          'video': [
            {
              'id': code,
              'codecs': codecName,
              'base_url': 'https://$host/$cid/${folder}video.bin$query',
              'codecid': codecId,
            },
          ],
          if (!noAudio)
            'audio': [
              {
                'id': 30280,
                'codecs': 'mp4a.40.2',
                'base_url': 'https://$host/$cid/audio.bin$query',
              },
            ],
        },
    });
  }

  void release() {
    if (!delayed.isCompleted) delayed.complete();
  }

  @override
  void close({bool force = false}) {}
}

Future<void> _until(bool Function() check) async {
  final clock = Stopwatch()..start();
  while (!check()) {
    if (clock.elapsed > const Duration(seconds: 4)) {
      fail('download did not settle');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  OfflineHttp(anonymous: true);
  late Directory root;
  late DownloadService service;
  late _Adapter adapter;
  setUp(() async {
    await GStorage.localCache.putAll({
      LocalCacheKey.timeStamp: DateTime.now().millisecondsSinceEpoch,
      LocalCacheKey.mixinKey: 'b' * 32,
    });
    await GStorage.setting.put(SettingBoxKey.enableSponsorBlock, false);
    root = await Directory.systemTemp.createTemp('pilidesk-recovery-');
    downloadPath = root.path;
    service = DownloadService()..cachePlayInfo = false;
    adapter = _Adapter();
    Request.dio.httpClientAdapter = adapter;
  });
  tearDown(() async {
    adapter.release();
    await service.cancelDownload(isDelete: true, downloadNext: false);
    await service.shutdown();
    unawaited(adapter.pausedStream.close());
    if (root.existsSync()) await root.delete(recursive: true);
  });
  Future<BiliDownloadEntryInfo> add(
    int cid, {
    int aid = 42,
    bool done = false,
    bool queue = true,
  }) async {
    final dir = await Directory.fromUri(root.uri.resolve('$aid/c_$cid/'))
        .create(recursive: true);
    final item =
        BiliDownloadEntryInfo(
            isCompleted: done,
            totalBytes: done ? 4 : 0,
            downloadedBytes: done ? 4 : 0,
            title: 'same title',
            cover: '',
            typeTag: '80',
            preferedVideoQuality: 80,
            guessedTotalBytes: 0,
            totalTimeMilli: 60000,
            danmakuCount: 0,
            avid: aid,
            bvid: 'fixture',
            pageData: PageInfo(cid: cid, page: 1, hasAlias: false, tid: 0),
          )
          ..entryDirPath = dir.path
          ..pageDirPath = dir.parent.path
          ..status = done ? DownloadStatus.completed : DownloadStatus.wait;
    for (final name in [PathUtils.coverName, PathUtils.danmakuName]) {
      await File.fromUri(dir.uri.resolve(name)).create();
    }
    await File.fromUri(dir.uri.resolve('entry.json'))
        .writeAsString(jsonEncode(item.toJson()));
    if (done) {
      service.downloadList.add(item);
    } else if (queue) {
      service.waitDownloadQueue.add(item);
    }
    return item;
  }

  LoginAccount accountFixture(int mid) => LoginAccount(
    cookieJar: BiliCookieJar.fromJson({
      'DedeUserID': '$mid',
      'SESSDATA': 'synthetic-session-$mid',
      'bili_jct': 'synthetic-csrf-$mid',
    }),
    buvid: 'fixture',
  );

  for (final replacementMid in [222, 111]) {
    test(
      'account scope retires pending preparation on replacement $replacementMid',
      () async {
        final saved = Accounts.video;
        final a = await add(10);
        Accounts.accountMode[AccountType.video.index] = accountFixture(111);
        adapter.blockFirst = true;
        final preparing = service.queueDownload(a);
        try {
          await _until(() => adapter.preparations.isNotEmpty);
          Accounts.accountMode[AccountType.video.index] = accountFixture(
            replacementMid,
          );
          adapter.release();
          await preparing;
          await _until(() => a.isCompleted || a.status == DownloadStatus.pause);
          expect(a.status, DownloadStatus.pause);
          expect(a.isCompleted, isFalse);
          expect(a.typeTag, '80');
          expect(adapter.transfers, isEmpty);
          expect(File('${a.entryDirPath}/entry.json').existsSync(), isTrue);
        } finally {
          adapter.release();
          await preparing;
          Accounts.accountMode[AccountType.video.index] = saved;
        }
      },
    );
  }

  test('account scope does not automatically start a queued item under a different video account', () async {
    final saved = Accounts.video;
    Accounts.accountMode[AccountType.video.index] = accountFixture(111);
    final first = await add(10);
    adapter.blockFirst = true;
    final active = service.queueDownload(first);
    try {
      await _until(() => adapter.preparations.isNotEmpty);
      expect(
        await service.downloadVideo(
          page: Part(cid: 11, page: 1, duration: 60),
          videoDetail: VideoDetailData(
            aid: 42,
            bvid: 'fixture',
            pic: '',
            title: 'queued',
          ),
          videoQuality: VideoQuality.fromCode(80),
          audioQuality: AudioQuality.k192,
          audioOnly: true,
        ),
        isTrue,
      );
      final queued = service.waitDownloadQueue.singleWhere((e) => e.cid == 11);
      for (final name in [PathUtils.coverName, PathUtils.danmakuName]) {
        await File('${queued.entryDirPath}/$name').create();
      }
      await service.cancelDownload(isDelete: false, downloadNext: false);
      Accounts.accountMode[AccountType.video.index] = accountFixture(222);
      adapter.release();
      await active;
      service.nextDownload();
      await _until(
        () => queued.isCompleted || queued.status == DownloadStatus.pause,
      );
      expect(queued.status, DownloadStatus.pause);
      expect(queued.isCompleted, isFalse);
      expect(adapter.preparations, [10]);
      expect(adapter.transfers, isEmpty);
      expect(File('${queued.entryDirPath}/entry.json').existsSync(), isTrue);
    } finally {
      adapter.release();
      await active;
      Accounts.accountMode[AccountType.video.index] = saved;
    }
  });

  test(
    'account scope rejects ABA video role changes during preparation',
    () async {
      final saved = Accounts.video;
      final owner = accountFixture(111);
      final a = await add(10);
      Accounts.accountMode[AccountType.video.index] = owner;
      adapter.blockFirst = true;
      final preparing = service.queueDownload(a);
      try {
        await _until(() => adapter.preparations.isNotEmpty);
        Accounts.accountMode[AccountType.video.index] = accountFixture(222);
        Accounts.accountMode[AccountType.video.index] = owner;
        adapter.release();
        await preparing;
        await _until(() => a.isCompleted || a.status == DownloadStatus.pause);
        expect(a.status, DownloadStatus.pause);
        expect(adapter.transfers, isEmpty);
        expect(a.typeTag, '80');
      } finally {
        adapter.release();
        await preparing;
        Accounts.accountMode[AccountType.video.index] = saved;
      }
    },
  );

  test('account scope prevents completed publication after account changes during CDN transfer', () async {
    final saved = Accounts.video;
    final a = await add(10);
    Accounts.accountMode[AccountType.video.index] = accountFixture(111);
    adapter.beforeMedia = () => adapter.delayed.future;
    final preparing = service.queueDownload(a);
    try {
      await _until(() => adapter.transfers.isNotEmpty);
      Accounts.accountMode[AccountType.video.index] = accountFixture(222);
      adapter.release();
      await preparing;
      await _until(() => a.isCompleted || a.status == DownloadStatus.pause);
      expect(a.status, DownloadStatus.pause);
      expect(a.isCompleted, isFalse);
      expect(service.downloadList, isEmpty);
      final body = jsonDecode(
        await File('${a.entryDirPath}/entry.json').readAsString(),
      );
      expect(body['is_completed'], false);
    } finally {
      adapter.release();
      await preparing;
      Accounts.accountMode[AccountType.video.index] = saved;
    }
  });

  test('account scope immediately pauses even when old preparation has not returned', () async {
    final saved = Accounts.video;
    final a = await add(10);
    Accounts.accountMode[AccountType.video.index] = accountFixture(111);
    adapter.blockFirst = true;
    final preparing = service.queueDownload(a);
    try {
      await _until(() => adapter.preparations.isNotEmpty);
      Accounts.accountMode[AccountType.video.index] = accountFixture(222);
      await preparing.timeout(const Duration(seconds: 2));
      expect(adapter.delayed.isCompleted, isFalse);
      await _until(() => a.status == DownloadStatus.pause);
      expect(adapter.transfers, isEmpty);
    } finally {
      adapter.release();
      await preparing;
      Accounts.accountMode[AccountType.video.index] = saved;
    }
  });

  test(
    'account scope unrelated recommendation role change does not pause media',
    () async {
      final saved = Accounts.get(AccountType.recommend);
      final savedVideo = Accounts.video;
      final a = await add(10);
      Accounts.accountMode[AccountType.video.index] = accountFixture(111);
      adapter.blockFirst = true;
      final preparing = service.queueDownload(a);
      try {
        await _until(() => adapter.preparations.isNotEmpty);
        Accounts.accountMode[AccountType.recommend.index] = accountFixture(222);
        adapter.release();
        await preparing;
        await _until(() => a.isCompleted || a.status == DownloadStatus.pause);
        expect(a.status, DownloadStatus.completed);
        expect(a.isCompleted, isTrue);
      } finally {
        adapter.release();
        await preparing;
        Accounts.accountMode[AccountType.recommend.index] = saved;
        Accounts.accountMode[AccountType.video.index] = savedVideo;
      }
    },
  );

  test('account scope explicit resume binds the current identity and preserves local entry', () async {
    final saved = Accounts.video;
    final first = accountFixture(111), second = accountFixture(222);
    Accounts.accountMode[AccountType.video.index] = first;
    final a = await add(10);
    adapter.blockFirst = true;
    final pending = service.queueDownload(a);
    try {
      await _until(() => adapter.preparations.isNotEmpty);
      Accounts.accountMode[AccountType.video.index] = second;
      await pending.timeout(const Duration(seconds: 2));
      await _until(() => a.status == DownloadStatus.pause);
      adapter.release();
      await service.queueDownload(a);
      await _until(() => a.isCompleted);
      expect(adapter.preparationAccounts, [same(first), same(second)]);
      final record = await File('${a.entryDirPath}/entry.json').readAsString();
      expect(record, isNot(contains('synthetic-session')));
      expect(record, isNot(contains('synthetic-csrf')));
      expect(service.downloadList.single, same(a));
    } finally {
      adapter.release();
      await pending;
      Accounts.accountMode[AccountType.video.index] = saved;
    }
  });

  test(
    'account scope recovered offline entry requires explicit resume',
    () async {
      await add(10);
      service.initDownloadList();
      await service.waitForInitialization;
      final restored = service.waitDownloadQueue.single;
      expect(restored.status, DownloadStatus.pause);
      service.nextDownload();
      expect(adapter.preparations, isEmpty);
      await service.queueDownload(restored);
      await _until(() => restored.isCompleted);
      expect(adapter.preparations, [10]);
    },
  );

  test(
    'a manual switch does not wait for A or let its late quality replace B',
    () async {
      final a = await add(10), b = await add(11);
      adapter.blockFirst = true;
      final preparing = service.queueDownload(a);
      await _until(() => adapter.preparations.isNotEmpty);
      try {
        await service.queueDownload(b).timeout(const Duration(seconds: 2));
        await _until(() => b.isCompleted);
      } finally {
        adapter.release();
        await preparing;
      }
      expect(a.status, DownloadStatus.pause);
      expect(a.typeTag, '80');
      expect(Directory('${a.entryDirPath}/64').existsSync(), isFalse);
      expect(adapter.preparations, [10, 11]);
      expect(service.waitDownloadQueue.single, same(a));
      expect(service.downloadList.single, same(b));
    },
  );

  test('late response on a paused and restarted entry cannot write the old quality', () async {
    final a = await add(10);
    adapter.blockFirst = true;
    final preparing = service.queueDownload(a);
    await _until(() => adapter.preparations.isNotEmpty);
    await service.cancelDownload(isDelete: false, downloadNext: false);
    final restarted = service.queueDownload(a);
    adapter.release();
    await Future.wait([preparing, restarted]);
    await _until(() => a.isCompleted);
    expect(Directory('${a.entryDirPath}/64').existsSync(), isFalse);
    expect(adapter.transfers, hasLength(2));
    expect(a.typeTag, '80');
    expect(service.downloadList.single, same(a));
  });

  test(
    'an old delete cannot remove a replacement with the same CID and path',
    () async {
      final old = await add(12);
      await service.deleteDownload(
        entry: old,
        removeQueue: true,
        downloadNext: false,
      );
      final current = await add(12);
      await service.deleteDownload(
        entry: old,
        removeQueue: true,
        downloadNext: false,
      );
      expect(service.waitDownloadQueue.single, same(current));
      expect(File('${current.entryDirPath}/entry.json').existsSync(), isTrue);
      await service.queueDownload(old);
      expect(adapter.preparations, isEmpty);
    },
  );

  test(
    'resumed 206 sets total and both playing and stored media paths agree',
    () async {
      final a = await add(10);
      final file = File('${a.entryDirPath}/80/${PathUtils.videoNameType2}');
      await file.create(recursive: true);
      await file.writeAsBytes([1, 2]);
      await File('${file.path}.pilidesk-range.json').writeAsString(
        jsonEncode({
          'uriDigest': sha256
              .convert(utf8.encode('https://fixture.invalid/10/video.bin'))
              .toString(),
          'etag': '"strong"',
          'total': 4,
        }),
      );
      await service.queueDownload(a);
      await _until(() => a.isCompleted);
      expect(
        adapter.transfers.any((e) => e.headers['range'] == 'bytes=2-'),
        isTrue,
      );
      expect(await file.readAsBytes(), [1, 2, 3, 4]);
      expect(a.downloadedBytes, 4);
      expect(a.totalBytes, 4);
      final disk = await service.readEntryMetadata(a.entryDirPath);
      expect(disk?['downloaded_bytes'], 4);
      expect(disk?['total_bytes'], 4);
      final play = FileSource.fromEntry(a);
      expect(await File(play.videoSource).readAsBytes(), [1, 2, 3, 4]);
      expect(await File(play.audioSource!).readAsBytes(), [1, 2, 3, 4]);
    },
  );

  test(
    'DASH retry without audio clears stale audio and MP4 references',
    () async {
      final a = await add(10)
        ..hasDashAudio = true;
      adapter.noAudio = true;
      await service.queueDownload(a);
      await _until(() => a.isCompleted);
      expect(a.hasDashAudio, isFalse);
      final play = FileSource.fromEntry(a);
      expect(play.audioSource, isNull);
      expect(await File(play.videoSource).readAsBytes(), [1, 2, 3, 4]);
    },
  );
  test('multipart legacy media cannot certify only the first part', () async {
    final a = await add(10);
    adapter.segmented = true;
    await service.queueDownload(a);
    await _until(() => !a.status.isDownloading);
    expect(a.status, DownloadStatus.failPlayUrl);
    expect(a.isCompleted, isFalse);
    expect(service.downloadList, isEmpty);
  });

  test(
    'reloading twice replaces the queue and isolates a changed download root',
    () async {
      final a = await add(10, queue: false);
      for (var i = 0; i < 2; i++) {
        service.initDownloadList();
        await service.waitForInitialization;
        expect(service.waitDownloadQueue.single.cid, a.cid);
      }
      final old = service.waitDownloadQueue.single;
      downloadPath = '${root.path}/new';
      service.initDownloadList();
      await service.waitForInitialization;
      expect(service.waitDownloadQueue, isEmpty);
      await service.queueDownload(old);
      expect(adapter.preparations, isEmpty);
      expect(File('${a.entryDirPath}/entry.json').existsSync(), isTrue);
    },
  );

  test('recovery does not advertise media missing on disk or abandon good siblings', () async {
    final missing = await add(12, done: true), good = await add(13, done: true);
    await File(FileSource.fromEntry(good).videoSource)
        .create(recursive: true)
        .then((file) => file.writeAsBytes([1, 2, 3, 4]));
    await File('${root.path}/42/bad/entry.json')
        .create(recursive: true)
        .then((file) => file.writeAsString('{'));
    service.initDownloadList();
    await service.waitForInitialization;
    expect(service.downloadList.single.cid, good.cid);
    expect(service.downloadList.single.status, DownloadStatus.completed);
    expect(service.waitDownloadQueue.single.cid, missing.cid);
    expect(service.waitDownloadQueue.single.isCompleted, isFalse);
  });

  test('rapid duplicate public requests cannot initialize the same directory twice', () async {
    final folder = await Directory.fromUri(root.uri.resolve('42/c_16/'))
        .create(recursive: true);
    await File.fromUri(folder.uri.resolve(PathUtils.coverName)).create();
    final created = await Future.wait([
      for (var i = 0; i < 2; i++)
        service.downloadVideo(
          page: Part(cid: 16, page: 1, duration: 60),
          videoDetail: VideoDetailData(
            aid: 42,
            bvid: 'fixture',
            pic: '',
            title: 'repeat',
          ),
          videoQuality: VideoQuality.fromCode(80),
          audioQuality: AudioQuality.k192,
          audioOnly: true,
        ),
    ]);
    expect(created, [true, false]);
    expect(File('${folder.path}/entry.json').existsSync(), isTrue);
    await _until(() => service.downloadList.isNotEmpty);
    await service.readEntryMetadata(folder.path);
    expect(adapter.preparations, [16]);
    expect(service.waitDownloadQueue, isEmpty);
    expect(service.downloadList, hasLength(1));
    expect(service.downloadList.single.audioOnly, isTrue);
  });

  test('retired pause from A cannot cancel B while A drains', () async {
    final a = await add(20), b = await add(21);
    adapter.stallVideo = true;
    await service.queueDownload(a);
    await _until(() => adapter.pausedStream.hasListener);
    final first = adapter;
    adapter = _Adapter()..blockFirst = true;
    Request.dio.httpClientAdapter = adapter;
    final switching = service.queueDownload(b);
    final pause = service.cancelDownload(isDelete: false, downloadNext: false);
    await pause;
    adapter.release();
    await switching;
    await _until(() => b.isCompleted || b.status == DownloadStatus.pause);
    expect(first.pausedStream.hasListener, isFalse);
    expect(a.status, DownloadStatus.pause);
    expect(b.isCompleted, isTrue);
    expect(service.downloadList.single, same(b));
  });

  test(
    'failed audio cancels a stalled video and exposes one retryable entry',
    () async {
      final a = await add(20);
      adapter
        ..stallVideo = true
        ..badAudio = true;
      await service.queueDownload(a);
      await _until(() => a.status == DownloadStatus.failDownloadAudio);
      expect(adapter.pausedStream.hasListener, isFalse);
      expect(service.waitDownloadQueue.single, same(a));
      expect(
        (await service.readEntryMetadata(a.entryDirPath))?['is_completed'],
        isFalse,
      );
      expect(service.downloadList, isEmpty);
    },
  );

  test(
    'a sibling with the same title and CID cannot cancel another task',
    () async {
      final a = await add(22), other = await add(22, aid: 50);
      adapter.stallVideo = true;
      await service.queueDownload(a);
      await _until(() => adapter.pausedStream.hasListener);
      await service.deleteDownload(entry: other, removeQueue: true);
      expect(service.curDownload.value, same(a));
      expect(service.waitDownloadQueue.single, same(a));
      expect(adapter.pausedStream.hasListener, isTrue);
      expect(File('${a.entryDirPath}/entry.json').existsSync(), isTrue);
      expect(Directory(other.entryDirPath).existsSync(), isFalse);
    },
  );

  test(
    'a late subtitle cannot write into a replacement with the same path',
    () async {
      final old = await add(23, done: true);
      final started = Completer<void>();
      adapter.playInfo = (_) async => _json({
        'subtitle': {
          'subtitles': [
            {
              'id': 22,
              'lan': 'zh',
              'lan_doc': '中文',
              'subtitle_url': 'https://fixture.invalid/test.sub',
            },
          ],
        },
      });
      adapter.subtitle = (_) async {
        started.complete();
        await adapter.delayed.future;
        return ResponseBody.fromString('{"body":[]}', 200);
      };
      final saving = service.updatePlayInfo(old);
      await started.future.timeout(const Duration(seconds: 3));
      await service.deletePage(pageDirPath: old.pageDirPath);
      final current = await add(23);
      adapter.release();
      expect(await saving, isFalse);
      expect(
        Directory('${current.entryDirPath}/${PathUtils.subtitleDir}')
            .existsSync(),
        isFalse,
      );
      expect(
        (await service.readEntryMetadata(current.entryDirPath))?['subtitles'],
        isNull,
      );
    },
  );

  test(
    'an externally replaced record cannot be deleted or lose its resume point',
    () async {
      final old = await add(24, done: true);
      await GStorage.watchProgress.put('24', 7000);
      final file = File('${old.entryDirPath}/entry.json');
      final replacement = jsonEncode(old.toJson()..['time_create_stamp'] = 77);
      await file.writeAsString(replacement);
      await service.deletePage(pageDirPath: old.pageDirPath);
      expect(file.existsSync(), isTrue);
      expect(await file.readAsString(), replacement);
      expect(GStorage.watchProgress.get('24'), 7000);
      expect(service.downloadList.single, same(old));
    },
  );

  test(
    'completed deletion removes its own progress only after success',
    () async {
      final old = await add(25, done: true), sibling = await add(26);
      await GStorage.watchProgress.putAll({'25': 7500, '26': 3400});
      await service.deletePage(pageDirPath: old.pageDirPath);
      expect(GStorage.watchProgress.get('25'), isNull);
      expect(GStorage.watchProgress.get('26'), 3400);
      expect(File('${sibling.entryDirPath}/entry.json').existsSync(), isTrue);
    },
  );

  test('a held Windows record never leaves a missing directory advertised as complete', () async {
    final a = await add(27, done: true);
    final file = File('${a.entryDirPath}/entry.json');
    final handle = await file.open();
    try {
      await service.deleteDownload(entry: a, removeList: true);
      expect(service.downloadList.isNotEmpty, file.existsSync());
      expect(
        Directory(a.pageDirPath).existsSync() &&
            Directory(a.pageDirPath)
                .listSync()
                .any((e) => e.path.contains('.pilidesk-delete-')),
        isFalse,
      );
    } finally {
      await handle.close();
    }
    if (file.existsSync()) {
      await service.deleteDownload(entry: a, removeList: true);
    }
    expect(service.downloadList, isEmpty);
    expect(file.existsSync(), isFalse);
  }, skip: !Platform.isWindows);

  test(
    'a truncated primary file cannot be offered as a full offline source',
    () async {
      final a = await add(28, done: true);
      final file = File(FileSource.fromEntry(a).videoSource);
      await file.create(recursive: true);
      await file.writeAsBytes([1, 2]);
      service.initDownloadList();
      await service.waitForInitialization;
      expect(service.downloadList, isEmpty);
      expect(service.waitDownloadQueue.single.isCompleted, isFalse);
      expect(await file.readAsBytes(), [1, 2]);
    },
  );

  test('a subscriber can detach during completion without losing the remaining notifications', () async {
    final a = await add(29);
    var calls = 0;
    void first() {
      service.flagNotifier.remove(first);
    }

    service.flagNotifier
      ..add(first)
      ..add(() {
        calls++;
      });
    await service.queueDownload(a);
    await _until(() => a.isCompleted);
    expect(calls, 1);
    expect(service.downloadList.single, same(a));
  });
  test('Windows search retains a locked result and its progress, then deletes the same row after unlock', () async {
    final old = await add(31, done: true);
    final file = File(FileSource.fromEntry(old).videoSource);
    await file.create(recursive: true);
    await file.writeAsBytes([1, 2, 3, 4]);
    await GStorage.watchProgress.put('31', 7000);
    Get.put(service);
    addTearDown(Get.reset);
    await service.waitForInitialization;
    final row = service.downloadList.single;
    final search = DownloadSearchController()..editController.text = 'same';
    addTearDown(search.onClose);
    await search.queryData();
    expect(search.list.single, same(row));
    final handle = await File('${old.entryDirPath}/entry.json').open();
    try {
      search.onRemoveSingle(0, row);
      // The lifecycle lock provides a barrier after the delete attempt.
      await service.cancelDownload(isDelete: true, downloadNext: false);
      expect(search.list.single, same(row));
      expect(service.downloadList.single, same(row));
      expect(GStorage.watchProgress.get('31'), 7000);
    } finally {
      await handle.close();
    }
    search.onRemoveSingle(0, row);
    await service.cancelDownload(isDelete: true, downloadNext: false);
    await Future<void>.delayed(Duration.zero);
    expect(search.list, isEmpty);
    expect(service.downloadList, isEmpty);
    expect(GStorage.watchProgress.get('31'), isNull);
  }, skip: !Platform.isWindows);

  test(
    'pause saves bytes that arrived inside the throttled UI interval',
    () async {
      final a = await add(32);
      adapter.stallVideo = true;
      await service.queueDownload(a);
      await _until(() => adapter.pausedStream.hasListener);
      final file = File('${a.entryDirPath}/80/${PathUtils.videoNameType2}');
      adapter.pausedStream
        ..add(Uint8List.fromList([1]))
        ..add(Uint8List.fromList([2, 3]));
      await _until(() => file.existsSync() && file.lengthSync() == 3);
      await service.cancelDownload(isDelete: false, downloadNext: false);
      expect(a.status, DownloadStatus.pause);
      expect(a.downloadedBytes, 3);
      expect(
        (await service.readEntryMetadata(a.entryDirPath))?['downloaded_bytes'],
        3,
      );
      expect(await file.readAsBytes(), [1, 2, 3]);
    },
  );

  test('closing the service retires preparation before any media IO', () async {
    final a = await add(33);
    adapter.blockFirst = true;
    final started = service.queueDownload(a);
    await _until(() => adapter.preparations.isNotEmpty);
    service.onClose();
    adapter.release();
    await started;
    await service.cancelDownload(isDelete: true, downloadNext: false);
    expect(adapter.transfers, isEmpty);
    expect(Directory('${a.entryDirPath}/64').existsSync(), isFalse);
    expect(a.isCompleted, isFalse);
  });

  test('completion waits for the previous terminal callback when a new download is enqueued', () async {
    final a = await add(34), c = await add(36);
    adapter.blockFirst = true;
    final started = service.queueDownload(a);
    await _until(() => adapter.preparations.isNotEmpty);
    // B is really enqueued by the public API, not injected as a recovered
    // unowned row. Its original ownership survives normal automatic dispatch.
    final dir = await Directory.fromUri(root.uri.resolve('42/c_35/'))
        .create(recursive: true);
    for (final name in [PathUtils.coverName, PathUtils.danmakuName]) {
      await File.fromUri(dir.uri.resolve(name)).create();
    }
    expect(
      await service.downloadVideo(
        page: Part(cid: 35, page: 1, duration: 60),
        videoDetail: VideoDetailData(
          aid: 42,
          bvid: 'fixture',
          pic: '',
          title: 'queued',
        ),
        videoQuality: VideoQuality.fromCode(80),
        audioQuality: AudioQuality.k192,
        audioOnly: false,
      ),
      isTrue,
    );
    final b = service.waitDownloadQueue.singleWhere((e) => e.cid == 35);
    var completions = 0;
    service.flagNotifier.add(() {
      completions++;
      if (completions == 1) unawaited(service.queueDownload(c));
    });
    adapter.release();
    await started;
    await _until(() => service.downloadList.length == 3);
    expect(adapter.preparations, [34, 36, 35]);
    expect(service.downloadList, [b, c, a]);
    expect(completions, 3);
    expect(service.waitDownloadQueue, isEmpty);
    expect(service.curDownload.value, isNull);
  });

  test('deleting a page leaves an unknown sibling directory intact', () async {
    final a = await add(37, done: true);
    final other = File('${a.pageDirPath}/notes/entry.json');
    await other.create(recursive: true);
    await other.writeAsString('unrelated');
    await service.deletePage(pageDirPath: a.pageDirPath);
    expect(await other.readAsString(), 'unrelated');
    expect(Directory(a.entryDirPath).existsSync(), isFalse);
  });

  test('a completed transfer cannot be overwritten when its record changes on disk', () async {
    final a = await add(38);
    adapter.stallVideo = true;
    await service.queueDownload(a);
    await _until(() => adapter.pausedStream.hasListener);
    await service.readEntryMetadata(a.entryDirPath);
    final file = File('${a.entryDirPath}/entry.json');
    final replacement = jsonEncode(a.toJson()..['time_create_stamp'] = 99);
    await file.writeAsString(replacement);
    adapter.pausedStream.add(Uint8List.fromList([1, 2, 3, 4]));
    await adapter.pausedStream.close();
    await _until(() => !a.status.isDownloading);
    expect(a.status, DownloadStatus.failDownload);
    expect(service.downloadList, isEmpty);
    expect(await file.readAsString(), replacement);
  });

  for (final waitForHeaders in [false, true]) {
    test(
      'a replaced record cannot receive old media (headers=$waitForHeaders)',
      () async {
        final a = await add(39);
        final started = Completer<void>();
        service.cachePlayInfo = !waitForHeaders;
        adapter.noAudio = true;
        if (waitForHeaders) {
          adapter.beforeMedia = () async {
            started.complete();
            await adapter.delayed.future;
          };
        } else {
          adapter.playInfo = (_) async => _json({
            'subtitle': {
              'subtitles': [
                {
                  'id': 22,
                  'lan': 'zh',
                  'lan_doc': '中文',
                  'subtitle_url': 'https://fixture.invalid/test.sub',
                },
              ],
            },
          });
          adapter.subtitle = (_) async {
            started.complete();
            await adapter.delayed.future;
            return ResponseBody.fromString('{"body":[]}', 200);
          };
        }
        final running = service.queueDownload(a);
        await started.future.timeout(const Duration(seconds: 3));
        final file = File('${a.entryDirPath}/entry.json');
        final replacement = jsonEncode(a.toJson()..['time_create_stamp'] = 123);
        await file.writeAsString(replacement);
        final original = File(FileSource.fromEntry(a).videoSource);
        await original.writeAsBytes([91, 92]);
        adapter.release();
        await running;
        await _until(() => !a.status.isDownloading);
        expect(await original.readAsBytes(), [91, 92]);
        expect(await file.readAsString(), replacement);
        expect(a.isCompleted, isFalse);
        expect(service.waitDownloadQueue.single, same(a));
        if (!waitForHeaders) expect(adapter.transfers, isEmpty);
      },
    );
  }

  test(
    'unwritable selection leaves the current streams and setting intact',
    () async {
      final a = await add(40);
      await GStorage.setting.put(SettingBoxKey.downloadPath, root.path);
      adapter.stallVideo = true;
      await service.queueDownload(a);
      await _until(() => adapter.pausedStream.hasListener);
      final invalid = File.fromUri(root.uri.resolve('not-a-folder'));
      await invalid.writeAsString('untouched');
      expect(await service.switchDownloadPath(invalid.path), isFalse);
      expect(await service.switchDownloadPath('relative'), isFalse);
      await service.waitForInitialization;
      expect(await invalid.readAsString(), 'untouched');
      expect(downloadPath, root.path);
      expect(GStorage.setting.get(SettingBoxKey.downloadPath), root.path);
      expect(service.curDownload.value, same(a));
      expect(service.waitDownloadQueue.single, same(a));
      expect(adapter.pausedStream.hasListener, isTrue);
    },
  );

  test(
    'a Windows lock blocking pause aborts switching and permits retry',
    () async {
      final a = await add(41);
      await GStorage.setting.put(SettingBoxKey.downloadPath, root.path);
      final destination = await root.createTemp('other-');
      adapter.stallVideo = true;
      await service.queueDownload(a);
      await _until(() => adapter.pausedStream.hasListener);
      final record = File.fromUri(
        Directory(a.entryDirPath).uri.resolve('entry.json'),
      );
      final prior = await record.readAsString();
      final handle = await record.open();
      try {
        expect(await service.switchDownloadPath(destination.path), isFalse);
        expect(await record.readAsString(), prior);
        expect(downloadPath, root.path);
        expect(GStorage.setting.get(SettingBoxKey.downloadPath), root.path);
        expect(service.waitDownloadQueue.single, same(a));
        expect(service.curDownload.value, same(a));
        expect(a.status, DownloadStatus.failDownload);
      } finally {
        await handle.close();
      }
      expect(await service.switchDownloadPath(destination.path), isTrue);
      expect(downloadPath, destination.path);
      expect(
        GStorage.setting.get(SettingBoxKey.downloadPath),
        destination.path,
      );
      expect(service.curDownload.value, isNull);
      expect(service.waitDownloadQueue, isEmpty);
      expect(record.existsSync(), isTrue);
      expect(destination.listSync(), isEmpty);
    },
    skip: !Platform.isWindows,
  );

  test(
    'queued switches, failure and rescan publish only matching snapshots',
    () async {
      final a = await add(42);
      final source = root;
      final other = await root.createTemp('other-');
      final invalid = File.fromUri(root.uri.resolve('file'));
      await invalid.create();
      root = other;
      final b = await add(43, queue: false);
      final c = await add(44, queue: false);
      root = source;
      final media = File(FileSource.fromEntry(c).videoSource);
      await media.create(recursive: true);
      await media.writeAsBytes([7, 8, 9, 10]);
      final record = File.fromUri(
        Directory(c.entryDirPath).uri.resolve('entry.json'),
      );
      await record.writeAsString(
        jsonEncode(c.toJson()..['is_completed'] = true),
      );
      final snapshots = <String>[];
      service.flagNotifier.add(() {
        expect(GStorage.setting.get(SettingBoxKey.downloadPath), downloadPath);
        snapshots.add(downloadPath);
      });
      final first = service.switchDownloadPath(other.path);
      final second = service.switchDownloadPath(invalid.path);
      service.initDownloadList();
      await service.waitForInitialization;
      expect(await first, isTrue);
      expect(await second, isFalse);
      expect(snapshots, [other.path, other.path]);
      expect(service.waitDownloadQueue.single.cid, b.cid);
      expect(service.downloadList.single.cid, c.cid);
      await service.queueDownload(a);
      expect(adapter.preparations, isEmpty);
      expect(await service.switchDownloadPath(source.path), isTrue);
      expect(service.waitDownloadQueue.single.cid, a.cid);
      expect(service.downloadList, isEmpty);
      expect(await media.readAsBytes(), [7, 8, 9, 10]);
      expect(
        other.listSync().map(
          (f) => f.uri.pathSegments.where((e) => e.isNotEmpty).last,
        ),
        ['42'],
      );
    },
  );

  test(
    'losing a destination while Windows drains the old entry aborts publication',
    () async {
      final a = await add(45);
      await GStorage.setting.put(SettingBoxKey.downloadPath, root.path);
      final destination = await root.createTemp('removable-');
      adapter.stallVideo = true;
      await service.queueDownload(a);
      await _until(() => adapter.pausedStream.hasListener);
      final dir = Directory(a.entryDirPath);
      final record = File.fromUri(dir.uri.resolve('entry.json'));
      final handle = await record.open();
      final pending = service.switchDownloadPath(destination.path);
      try {
        await _until(
          () => dir.listSync().any(
            (e) => e.path.contains('.pilidesk-entry-'),
          ),
        );
        await destination.delete();
      } finally {
        await handle.close();
      }
      expect(await pending, isFalse);
      expect(downloadPath, root.path);
      expect(GStorage.setting.get(SettingBoxKey.downloadPath), root.path);
      expect(service.waitDownloadQueue.single, same(a));
      expect(service.curDownload.value, same(a));
      expect(a.status, DownloadStatus.pause);
      expect(record.existsSync(), isTrue);
    },
    skip: !Platform.isWindows,
  );

  for (final variant in [
    'signature',
    'codec-profile',
    'selector',
    'origin',
    'codec',
    'path',
    'unknown',
  ]) {
    test(
      'resumption binds signed media to the same representation: $variant',
      () async {
        final a = await add(51);
        adapter
          ..stallVideo = true
          ..noAudio = true
          ..query = '?deadline=1&upsig=oldsecret&format=hdr';
        await service.queueDownload(a);
        await _until(() => adapter.pausedStream.hasListener);
        final file = File(FileSource.fromEntry(a).videoSource);
        final receipt = File('${file.path}.pilidesk-range.json');
        adapter.pausedStream.add(Uint8List.fromList([1, 2]));
        await _until(() => file.existsSync() && file.lengthSync() == 2);
        await service.cancelDownload(isDelete: false, downloadNext: false);
        expect(receipt.existsSync(), isTrue);
        expect(await receipt.readAsString(), isNot(contains('oldsecret')));
        final indexBefore = await File('${file.parent.path}/index.json')
            .readAsString();
        final old = adapter;
        adapter = _Adapter()
          ..noAudio = true
          ..query = '?deadline=2&upsig=newsecret&format=hdr';
        switch (variant) {
          case 'origin':
            adapter.host = 'other.invalid';
          case 'selector':
            adapter.query = '?deadline=2&upsig=newsecret&format=sdr';
          case 'codec':
            adapter
              ..query = old.query
              ..codecId = 12;
          case 'codec-profile':
            adapter.codecName = 'avc1.640032';
          case 'path':
            adapter.folder = 'new-file';
          case 'unknown':
            adapter.query += '&part=7';
        }
        Request.dio.httpClientAdapter = adapter;
        await service.queueDownload(a);
        await _until(() => !a.status.isDownloading);
        expect(a.isCompleted, isTrue);
        final request = adapter.transfers.single;
        final same = variant == 'signature';
        expect(request.headers['if-range'], same ? '"strong"' : isNull);
        expect(request.headers['range'], same ? 'bytes=2-' : isNull);
        expect(request.uri.toString(), endsWith(adapter.query));
        expect(indexBefore, isNot(contains('oldsecret')));
        expect(await file.readAsBytes(), [1, 2, 3, 4]);
        expect(receipt.existsSync(), isFalse);
        unawaited(old.pausedStream.close());
      },
    );
  }

  test('DASH receipts survive a blocked metadata commit until both 416 proofs are durable', () async {
    final a = await add(52);
    adapter
      ..query = '?deadline=1&upsig=first'
      ..stallVideo = true;
    await service.queueDownload(a);
    await _until(() => adapter.pausedStream.hasListener);
    final dir = Directory(a.entryDirPath);
    final record = File.fromUri(dir.uri.resolve('entry.json'));
    final handle = await record.open();
    try {
      adapter.pausedStream.add(Uint8List.fromList([1, 2, 3, 4]));
      await adapter.pausedStream.close();
      await _until(() => a.status == DownloadStatus.failDownload);
    } finally {
      await handle.close();
    }
    final source = FileSource.fromEntry(a);
    final receipts = [
      source.videoSource,
      source.audioSource!,
    ].map((e) => File('$e.pilidesk-range.json'));
    expect(receipts.every((f) => f.existsSync()), isTrue);
    expect(
      (await service.readEntryMetadata(a.entryDirPath))?['is_completed'],
      isFalse,
    );
    adapter = _Adapter()..query = '?deadline=2&upsig=second';
    Request.dio.httpClientAdapter = adapter;
    await service.queueDownload(a);
    await _until(() => !a.status.isDownloading);
    expect(a.isCompleted, isTrue);
    expect(adapter.transfers, hasLength(2));
    for (final req in adapter.transfers) {
      expect(req.headers['range'], 'bytes=4-');
      expect(req.headers['if-range'], '"strong"');
    }
    expect(receipts.any((f) => f.existsSync()), isFalse);
    expect(await File(source.videoSource).readAsBytes(), [1, 2, 3, 4]);
    expect(await File(source.audioSource!).readAsBytes(), [1, 2, 3, 4]);
  }, skip: !Platform.isWindows);

  test(
    'a locked stale receipt preserves both the old prefix and receipt',
    () async {
      final a = await add(53);
      adapter.noAudio = true;
      a.mediaType = 2;
      final file = File(FileSource.fromEntry(a).videoSource);
      await file.create(recursive: true);
      await file.writeAsBytes([88, 89]);
      final receipt = File('${file.path}.pilidesk-range.json');
      await receipt.writeAsString('{}');
      final handle = await receipt.open();
      try {
        await service.queueDownload(a);
        await _until(() => a.status == DownloadStatus.failDownload);
        expect(await file.readAsBytes(), [88, 89]);
        expect(await receipt.readAsString(), '{}');
        expect(
          file.parent.listSync().where(
            (e) => e.path.contains('.pilidesk-range-'),
          ),
          isEmpty,
        );
      } finally {
        await handle.close();
      }
      await service.queueDownload(a);
      await _until(() => a.isCompleted);
      expect(await file.readAsBytes(), [1, 2, 3, 4]);
      expect(receipt.existsSync(), isFalse);
    },
    skip: !Platform.isWindows,
  );

  test(
    'known MP4 track size rejects truncated EOF with no Content-Length',
    () async {
      final a = await add(54);
      adapter.truncatedMp4 = true;
      await service.queueDownload(a);
      await _until(() => !a.status.isDownloading);
      expect(adapter.transfers, hasLength(1));
      expect(a.status, DownloadStatus.failDownload);
      expect(a.isCompleted, isFalse);
    },
  );

  test('Windows shutdown drains both files and retries locked pause before storage close', () async {
    final a = await add(55);
    adapter.stallVideo = true;
    await service.queueDownload(a);
    await _until(() => adapter.pausedStream.hasListener);
    final video = File(FileSource.fromEntry(a).videoSource);
    final record = File('${a.entryDirPath}/entry.json');
    adapter.pausedStream.add(Uint8List.fromList([1, 2]));
    await _until(
      () =>
          video.existsSync() &&
          video.lengthSync() == 2 &&
          a.audioDownloadedBytes == 4,
    );
    final previous = await record.readAsString();
    final held = await record.open();
    try {
      final one = service.shutdown();
      expect(service.shutdown(), same(one));
      await expectLater(one, throwsA(isA<FileSystemException>()));
      expect(await record.readAsString(), previous);
      expect(adapter.pausedStream.hasListener, isFalse);
      expect(a.isCompleted, isFalse);
    } finally {
      await held.close();
    }
    await service.shutdown();
    final body =
        jsonDecode(await record.readAsString()) as Map<String, dynamic>;
    expect(body['downloaded_bytes'], 2);
    expect(body['audio_downloaded_bytes'], 4);
    expect(service.curDownload.value, isNull);
    expect(video.lengthSync(), 2);
    final count = adapter.preparations.length;
    await service.queueDownload(a);
    expect(adapter.preparations, hasLength(count));
    expect(await service.deleteDownload(entry: a), isFalse);
    expect(record.existsSync(), isTrue);
  }, skip: !Platform.isWindows);

  Map<String, dynamic> track(
    int? id, {
    String lan = 'zh-CN',
    String? name = '中文简体',
  }) => {
    'id': id,
    'lan': lan,
    'lan_doc': name,
    'subtitle_url': 'https://fixture.invalid/$id.sub?auth=opaque',
  };
  ResponseBody cues(String text) => ResponseBody.fromString(
    jsonEncode({
      'body': [
        {'from': 0.25, 'to': 1.5, 'content': text},
      ],
    }),
    200,
  );
  void tracks(List<Map<String, dynamic>> list, String text) {
    adapter
      ..playInfo = ((_) async => _json({
        'subtitle': {'subtitles': list},
      }))
      ..subtitle = (_) async => cues(text);
  }

  LocalSubtitle local(BiliDownloadEntryInfo entry) =>
      entry.subtitles!.single as LocalSubtitle;

  test('account scope prevents private subtitle publication after main account replacement', () async {
    final saved = Accounts.main;
    final a = await add(61, done: true);
    Accounts.accountMode[AccountType.main.index] = accountFixture(111);
    tracks([track(12)], 'prior');
    expect(await service.updatePlayInfo(a), isTrue);
    final prior = local(a);
    final before = await File(prior.path).readAsString();
    final entry = File('${a.entryDirPath}/entry.json');
    final priorJson = await entry.readAsString();
    final seen = Completer<void>();
    tracks([track(12)], 'stale');
    adapter.subtitle = (_) async {
      seen.complete();
      await adapter.delayed.future;
      return cues('stale');
    };
    final pending = service.updatePlayInfo(a);
    try {
      await seen.future.timeout(const Duration(seconds: 3));
      Accounts.accountMode[AccountType.main.index] = accountFixture(222);
      adapter.release();
      expect(await pending, isFalse);
      expect(await entry.readAsString(), priorJson);
      expect(local(a), same(prior));
      expect(await File(prior.path).readAsString(), before);
    } finally {
      adapter.release();
      await pending;
      Accounts.accountMode[AccountType.main.index] = saved;
    }
  });

  test('subtitle refresh preserves the last readable version through a locked metadata commit', () async {
    final a = await add(61, done: true);
    tracks([track(12)], 'prior');
    expect(await service.updatePlayInfo(a), isTrue);
    final prior = local(a);
    final file = File(prior.path);
    final saved = await file.readAsString();
    final record = File('${a.entryDirPath}/entry.json');
    final metadata = await record.readAsString();
    final held = await record.open();
    try {
      tracks([track(12)], 'replacement');
      expect(await service.updatePlayInfo(a), isFalse);
      expect(await record.readAsString(), metadata);
      expect(local(a), same(prior));
      expect(await file.readAsString(), saved);
      expect(
        await Directory('${a.entryDirPath}/subtitles')
            .list(recursive: true)
            .where((f) => f is File)
            .length,
        1,
      );
    } finally {
      await held.close();
    }
    expect(await service.updatePlayInfo(a), isTrue);
    final encoded = await record.readAsString();
    expect(encoded, isNot(contains('opaque')));
    final reloaded = BiliDownloadEntryInfo.fromJson(
      jsonDecode(encoded),
      a.entryDirPath,
    );
    final parsed = await readSubtitleFile(
      path: local(reloaded).path,
      fileName: PathUtils.subtitleExt,
    );
    expect(parsed?.id, contains('replacement'));
  }, skip: !Platform.isWindows);

  test('subtitle batch rejects invalid json or a missing companion without changing prior tracks', () async {
    final a = await add(62, done: true);
    tracks([track(14)], 'prior');
    expect(await service.updatePlayInfo(a), isTrue);
    final prior = File(local(a).path);
    final before = await prior.readAsString();
    tracks([track(14), track(15, lan: 'en')], 'replacement');
    for (final invalid in [
      '<html>not a caption</html>',
      '{"body":[{"from":"oops","to":2}]}',
      '{"code":-1}',
    ]) {
      adapter.subtitle = (req) async => req.path.contains('15.sub')
          ? ResponseBody.fromString(invalid, 200)
          : cues('replacement');
      expect(await service.updatePlayInfo(a), isFalse);
      expect(await prior.readAsString(), before);
      expect(local(a).path, prior.path);
    }
    adapter.subtitle = (req) async => req.path.contains('15.sub')
        ? ResponseBody.fromString('missing', 404)
        : cues('replacement');
    expect(await service.updatePlayInfo(a), isFalse);
    expect(await prior.readAsString(), before);
    tracks([track(14), track(15, lan: 'en')], 'fixed');
    expect(await service.updatePlayInfo(a), isTrue);
    expect(a.subtitles, hasLength(2));
  });

  test('subtitle identity and language must be unambiguous before requesting any sidecar', () async {
    final a = await add(63, done: true);
    var requests = 0;
    for (final rows in [
      [track(null)],
      [track(0)],
      [track(-7)],
      [track(8), track(8, lan: 'en')],
      [track(8, lan: '../en')],
      [track(8, name: 'bad\nname')],
    ]) {
      tracks(rows, 'invalid');
      adapter.subtitle = (_) async {
        requests++;
        return cues('invalid');
      };
      expect(await service.updatePlayInfo(a), isFalse);
    }
    expect(requests, 0);
    expect(a.subtitles, isNull);
    expect(Directory('${a.entryDirPath}/subtitles').existsSync(), isFalse);
  });

  test(
    'a newer play-info refresh owns the published captions on the same entry',
    () async {
      final a = await add(64, done: true);
      final seen = Completer<void>();
      tracks([track(1)], 'old');
      adapter.subtitle = (_) async {
        seen.complete();
        await adapter.delayed.future;
        return cues('old');
      };
      final old = service.updatePlayInfo(a);
      await seen.future.timeout(const Duration(seconds: 3));
      tracks([track(1)], 'newest');
      expect(await service.updatePlayInfo(a), isTrue);
      adapter.release();
      expect(await old, isFalse);
      expect(await File(local(a).path).readAsString(), contains('newest'));
    },
  );

  test('legacy numeric sidecars still resolve but untrusted generation names cannot select a path', () async {
    final a = await add(65, done: true);
    final legacy = LocalSubtitle.fromCache([track(51)], a.entryDirPath)!.single;
    expect(legacy.path, endsWith('51.subtitle'));
    for (final key in [
      '../outside',
      'c:/data',
      r'..\..\abc',
      'pd-123456/other',
      'pd-a:b',
      'pd-123456\n',
    ]) {
      expect(
        LocalSubtitle.fromCache([
          {...track(51), 'cache_generation': key},
        ], a.entryDirPath),
        isNull,
      );
    }
  });

  test('subtitle retries preserve unknown files and reuse verified bytes on identical updates', () async {
    final a = await add(66, done: true);
    tracks([track(7)], 'hello');
    final blocker = File('${a.entryDirPath}/subtitles');
    await blocker.writeAsString('not ours');
    expect(await service.updatePlayInfo(a), isFalse);
    expect(await blocker.readAsString(), 'not ours');
    expect(a.subtitles, isNull);
    await blocker.delete();
    expect(await service.updatePlayInfo(a), isTrue);
    final first = File(local(a).path);
    final known = await first.readAsBytes();
    expect(await service.updatePlayInfo(a), isTrue);
    expect(local(a).path, first.path);
    expect(await first.parent.list().length, 1);
    await first.writeAsString('unrecognized');
    expect(await service.updatePlayInfo(a), isFalse);
    expect(await first.readAsString(), 'unrecognized');
    await first.delete();
    expect(await service.updatePlayInfo(a), isTrue);
    expect(await first.readAsBytes(), known);
  });

  test('PGC creation acknowledges one durable record and never adopts a conflicting entry', () async {
    final a = await add(78);
    adapter.blockFirst = true;
    final started = service.queueDownload(a);
    await _until(() => adapter.preparations.isNotEmpty);
    Future<bool> submit() => service.downloadBangumi(
      index: 1,
      pgcItem: PgcInfoModel(seasonId: 321, seasonTitle: 'fixture'),
      episode: pgc.EpisodeItem(
        id: 91,
        aid: 543,
        cid: 79,
        bvid: 'fixture',
        cover: '',
        title: '1',
      ),
      quality: VideoQuality.fromCode(80),
      audioQuality: AudioQuality.k192,
      audioOnly: false,
    );
    final folder = await Directory.fromUri(root.uri.resolve('s_321/91/'))
        .create(recursive: true);
    final file = File.fromUri(folder.uri.resolve('entry.json'));
    await file.writeAsString('not ours');
    expect(await submit(), isFalse);
    expect(await file.readAsString(), 'not ours');
    expect(service.waitDownloadQueue.map((e) => e.cid), [78]);
    await file.delete();
    expect(await Future.wait([submit(), submit()]), [true, false]);
    expect(
      (await service.readEntryMetadata(folder.path))?['source']['cid'],
      79,
    );
    expect(service.waitDownloadQueue.map((e) => e.cid), [78, 79]);
    await service.shutdown();
    adapter.release();
    await started;
    expect(adapter.preparations, [78]);
  });
  test('rescan isolates corrupt JSON and demotes unsafe or missing completed media without rewriting records', () async {
    final valid = await add(81, done: true);
    final unsafe = await add(82, done: true);
    final missing = await add(83, done: true);
    final corrupt = await add(84, queue: false);
    final media = File(FileSource.fromEntry(valid).videoSource);
    await media.create(recursive: true);
    await media.writeAsBytes([1, 2, 3, 4]);
    File record(BiliDownloadEntryInfo item) =>
        File.fromUri(Directory(item.entryDirPath).uri.resolve('entry.json'));
    await record(unsafe)
        .writeAsString(jsonEncode(unsafe.toJson()..['type_tag'] = 'C:'));
    await record(corrupt).writeAsString('{malformed');
    final before = {
      for (final item in [valid, unsafe, missing, corrupt])
        item.cid: await record(item).readAsBytes(),
    };
    service.initDownloadList();
    await service.waitForInitialization;
    expect(service.downloadList.map((item) => item.cid), [81]);
    expect(
      service.waitDownloadQueue.map((item) => item.cid),
      unorderedEquals([82, 83]),
    );
    for (final item in service.waitDownloadQueue) {
      expect(item.isCompleted, isFalse);
      expect(item.status, DownloadStatus.failDownload);
    }
    for (final item in [valid, unsafe, missing, corrupt]) {
      expect(await record(item).readAsBytes(), before[item.cid]);
    }
    expect(media.readAsBytesSync(), [1, 2, 3, 4]);
  });

  for (final replacementMid in [222, 111]) {
    test(
      'committed local deletion survives video role replacement $replacementMid',
      () async {
        final saved = Accounts.video;
        Accounts.accountMode[AccountType.video.index] = accountFixture(111);
        try {
          final a = await add(104);
          await service.queueDownload(a);
          await _until(() => service.downloadList.isNotEmpty);
          expect(a.isCompleted, isTrue);
          expect(service.downloadList.single, same(a));
          Accounts.accountMode[AccountType.video.index] = accountFixture(
            replacementMid,
          );
          expect(
            await service.deleteDownload(entry: a, removeList: true),
            isTrue,
          );
          expect(Directory(a.entryDirPath).existsSync(), isFalse);
          expect(service.downloadList, isEmpty);
        } finally {
          Accounts.accountMode[AccountType.video.index] = saved;
        }
      },
    );
  }

  test('committed local item accepts a new explicit metadata request after a video ABA', () async {
    final saved = Accounts.video;
    final owner = accountFixture(111);
    Accounts.accountMode[AccountType.video.index] = owner;
    try {
      final a = await add(105);
      await service.queueDownload(a);
      await _until(() => service.downloadList.isNotEmpty);
      Accounts.accountMode[AccountType.video.index] = accountFixture(222);
      Accounts.accountMode[AccountType.video.index] = owner;
      tracks([track(7)], 'fresh');
      expect(await service.updatePlayInfo(a), isTrue);
      expect(await File(local(a).path).readAsString(), contains('fresh'));
    } finally {
      Accounts.accountMode[AccountType.video.index] = saved;
    }
  });

  test('account scope still fences a Windows completion waiting to rename before ABA', () async {
    final saved = Accounts.video;
    final owner = accountFixture(111);
    Accounts.accountMode[AccountType.video.index] = owner;
    try {
      final entry = await add(106);
      adapter.stallVideo = true;
      await service.queueDownload(entry);
      await _until(() => adapter.pausedStream.hasListener);
      final dir = Directory(entry.entryDirPath);
      final record = File.fromUri(dir.uri.resolve('entry.json'));
      final locked = await record.open();
      try {
        adapter.pausedStream.add(Uint8List.fromList([1, 2, 3, 4]));
        await adapter.pausedStream.close();
        await _until(
          () => dir.listSync().any((f) => f.path.contains('.pilidesk-entry-')),
        );
        Accounts.accountMode[AccountType.video.index] = accountFixture(222);
        Accounts.accountMode[AccountType.video.index] = owner;
      } finally {
        await locked.close();
      }
      await _until(() => entry.status == DownloadStatus.pause);
      expect(entry.isCompleted, isFalse);
      expect(service.downloadList, isEmpty);
      expect(service.waitDownloadQueue.single, same(entry));
      expect(
        (await service.readEntryMetadata(dir.path))?['is_completed'],
        isFalse,
      );
    } finally {
      Accounts.accountMode[AccountType.video.index] = saved;
    }
  }, skip: !Platform.isWindows);

  for (final audio in [false, true]) {
    test(
      'account scope stops the actual sink before a path scan unlocks audio=$audio',
      () async {
        final saved = Accounts.video;
        Accounts.accountMode[AccountType.video.index] = accountFixture(111);
        final scan = _BlockedScan()..cachePlayInfo = false;
        service = scan;
        final a = await add(107);
        final destination = await root.createTemp('slow-scan-');
        await Directory.fromUri(destination.uri.resolve('page/part/'))
            .create(recursive: true);
        adapter
          ..stallVideo = !audio
          ..stallAudio = audio;
        await service.queueDownload(a);
        await _until(() => adapter.pausedStream.hasListener);
        final source = FileSource.fromEntry(a);
        final media = File(audio ? source.audioSource! : source.videoSource);
        final switching = service.switchDownloadPath(destination.path);
        try {
          await scan.scanning.future.timeout(const Duration(seconds: 4));
          Accounts.accountMode[AccountType.video.index] = accountFixture(222);
          adapter.pausedStream.add(Uint8List.fromList([1, 2]));
          await _until(
            () => !adapter.pausedStream.hasListener || media.lengthSync() > 0,
          );
          expect(media.lengthSync(), 0);
          expect(adapter.pausedStream.hasListener, isFalse);
        } finally {
          scan.release.complete();
          await switching;
          Accounts.accountMode[AccountType.video.index] = saved;
        }
        await _until(() => a.status == DownloadStatus.pause);
        expect(a.isCompleted, isFalse);
        expect(service.downloadList, isEmpty);
      },
    );
  }
}

class _BlockedScan extends DownloadService {
  final scanning = Completer<void>();
  final release = Completer<void>();

  @override
  Future<Map<String, dynamic>?> readEntryMetadata(String entryDirPath) async {
    scanning.complete();
    await release.future;
    throw const FileSystemException('offline destination unavailable');
  }
}
