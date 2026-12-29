import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/pages/common/multi_select/base.dart';
import 'package:PiliPlus/pages/download/detail/widgets/item.dart';
import 'package:material_ui/material_ui.dart'
    show Column, LinearProgressIndicator, ThemeData;
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'offline_http.dart';

class _Selection extends Fake
    implements MultiSelectBase<BiliDownloadEntryInfo> {}

class _Media implements HttpClientAdapter {
  bool unknownAudioLength = false;
  final video = StreamController<Uint8List>();
  final audio = StreamController<Uint8List>();
  final requests = <RequestOptions>[];
  int segmentRequests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions req,
    Stream<Uint8List>? input,
    Future<void>? cancel,
  ) {
    requests.add(req);
    if (req.path.endsWith('/skipSegments')) {
      final call = segmentRequests++;
      return Future.value(
        ResponseBody.fromString(
          jsonEncode(
            List.generate(
              call.isEven ? 1800 : 1,
              (index) => {
                'category': 'sponsor',
                'segment': [1, 2],
                'UUID': 'fixture-$call-$index',
              },
            ),
          ),
          200,
          headers: {
            'content-type': ['application/json'],
          },
        ),
      );
    }
    if (req.path.endsWith('.bin')) {
      final first = req.path.contains('video.bin');
      return Future.value(
        ResponseBody(
          first ? video.stream : audio.stream,
          200,
          headers: {
            if (first || !unknownAudioLength)
              'content-length': [first ? '4' : '3'],
            'etag': ['"fixture"'],
          },
        ),
      );
    }
    return Future.value(
      ResponseBody.fromString(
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
                  'base_url': 'https://fixture.invalid/video.bin',
                  'codecid': 7,
                },
              ],
              'audio': [
                {
                  'id': 30280,
                  'codecs': 'mp4a.40.2',
                  'base_url': 'https://fixture.invalid/audio.bin',
                },
              ],
            },
          },
        }),
        200,
        headers: {
          'content-type': ['application/json'],
        },
      ),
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
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  OfflineHttp(anonymous: true);
  late Directory dir;
  late _Media media;
  late DownloadService service;
  late BiliDownloadEntryInfo entry;
  setUp(() async {
    await GStorage.localCache.putAll({
      LocalCacheKey.timeStamp: DateTime.now().millisecondsSinceEpoch,
      LocalCacheKey.mixinKey: 'a' * 32,
    });
    dir = await Directory.systemTemp.createTemp('pilidesk-dual-');
    for (final name in [PathUtils.coverName, PathUtils.danmakuName]) {
      await File.fromUri(dir.uri.resolve(name)).create();
    }
    entry = BiliDownloadEntryInfo(
      isCompleted: false,
      totalBytes: 0,
      downloadedBytes: 0,
      title: '音视频分流',
      cover: '',
      typeTag: '80',
      preferedVideoQuality: 80,
      guessedTotalBytes: 0,
      totalTimeMilli: 60000,
      danmakuCount: 0,
      avid: 42,
      bvid: 'fixture',
      pageData: PageInfo(cid: 84, page: 1, hasAlias: false, tid: 0),
    )..entryDirPath = dir.path;
    // Production creates entry.json before queuing the download.
    await File.fromUri(dir.uri.resolve('entry.json')).writeAsString(
      jsonEncode(entry.toJson()),
    );
    media = _Media();
    Request.dio.httpClientAdapter = media;
    service = DownloadService()..cachePlayInfo = false;
    await service.queueDownload(entry);
    expect(entry.status, isNot(DownloadStatus.failPlayUrl));
    await _until(() => media.audio.hasListener && media.video.hasListener);
  });
  tearDown(() async {
    await media.video.close().timeout(
      const Duration(seconds: 1),
      onTimeout: () {},
    );
    await media.audio.close().timeout(
      const Duration(seconds: 1),
      onTimeout: () {},
    );
    await service.cancelDownload(isDelete: true, downloadNext: false);
    await service.shutdown();
    await dir.delete(recursive: true);
  });
  Future<void> finish(StreamController<Uint8List> stream, List<int> data) {
    stream.add(Uint8List.fromList(data));
    return stream.close();
  }

  for (final audioFirst in [false, true]) {
    test('DASH waits for both streams, audioFirst=$audioFirst', () async {
      final v = [1, 2, 3, 4], a = [5, 6, 7];
      if (audioFirst) {
        await finish(media.audio, a);
        expect(service.downloadList, isEmpty);
        await finish(media.video, v);
      } else {
        await finish(media.video, v);
        await _until(() => entry.status == DownloadStatus.audioDownloading);
        expect(service.downloadList, isEmpty);
        await finish(media.audio, a);
      }
      await _until(() => service.downloadList.isNotEmpty);
      expect(service.downloadList.single, same(entry));
      expect(entry.isCompleted, isTrue);
      expect(entry.totalBytes, 4);
      expect(entry.downloadedBytes, 4);
      expect(entry.hasDashAudio, isTrue);
      expect(service.curDownload.value, isNull);
      final target = dir.uri.resolve('80/');
      expect(
        await File.fromUri(target.resolve(PathUtils.videoNameType2))
            .readAsBytes(),
        v,
      );
      expect(
        await File.fromUri(target.resolve(PathUtils.audioNameType2))
            .readAsBytes(),
        a,
      );
      final json = jsonDecode(
        await File.fromUri(dir.uri.resolve('entry.json')).readAsString(),
      );
      expect(json['is_completed'], isTrue);
      expect(
        await dir
            .list(recursive: true)
            .any((f) => f.path.endsWith('.pilidesk-range.json')),
        isFalse,
      );
    });
  }
  test(
    'overlapping entry metadata updates keep a coherent JSON record',
    () async {
      final file = File.fromUri(dir.uri.resolve('entry.json'));
      final invalidReads = <String>[];
      var done = false;
      var reads = 0;
      final reader = () async {
        while (!done) {
          try {
            final record = await service.readEntryMetadata(entry.entryDirPath);
            if (record == null || record['avid'] != 42) {
              invalidReads.add('unexpected entry record');
            }
          } catch (error) {
            invalidReads.add(error.runtimeType.toString());
          }
          reads++;
          await Future<void>.delayed(Duration.zero);
        }
      }();
      try {
        final results = await Future.wait(
          List.generate(
            12,
            (_) => service.updateUgcSegments(entry),
          ),
        );
        expect(results, everyElement(isTrue));
      } finally {
        done = true;
        await reader;
      }
      expect(reads, greaterThan(0));
      expect(
        invalidReads,
        isEmpty,
        reason: 'entry.json readers must see a complete snapshot',
      );
      final saved = jsonDecode(await file.readAsString());
      expect(saved['segments'], entry.toJson()['segments']);
    },
  );
  test(
    'brief external file lock allows a coherent metadata update after release',
    () async {
      final file = File.fromUri(dir.uri.resolve('entry.json'));
      expect(await service.updateUgcSegments(entry), isTrue);
      final before = await file.readAsString();
      final handle = await file.open();
      final update = service.updateUgcSegments(entry);
      try {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(await file.readAsString(), before);
      } finally {
        await handle.close();
      }
      expect(await update, isTrue);
      final after = await service.readEntryMetadata(entry.entryDirPath);
      expect(after?['segments'], entry.toJson()['segments']);
    },
    skip: !Platform.isWindows,
  );
  test(
    'a persistently locked entry record cannot report a completed download',
    () async {
      final file = File.fromUri(dir.uri.resolve('entry.json'));
      // Both initial writes have settled once this explicit update returns.
      expect(await service.updateUgcSegments(entry), isTrue);
      final before = await file.readAsString();
      final handle = await file.open();
      try {
        await finish(media.audio, [5, 6, 7]);
        await finish(media.video, [1, 2, 3, 4]);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(
          entry.isCompleted,
          isFalse,
          reason: 'completion must wait for the persisted snapshot',
        );
        expect(service.downloadList, isEmpty);
        await _until(() => entry.status == DownloadStatus.failDownload);
        expect(entry.isCompleted, isFalse);
        expect(service.downloadList, isEmpty);
        expect(await file.readAsString(), before);
      } finally {
        await handle.close();
      }
    },
    skip: !Platform.isWindows,
  );
  test('truncated audio cannot certify a complete video', () async {
    await finish(media.video, [1, 2, 3, 4]);
    await finish(media.audio, [5, 6]);
    await _until(() => entry.status == DownloadStatus.failDownloadAudio);
    expect(entry.isCompleted, isFalse);
    expect(service.downloadList, isEmpty);
  });
  test(
    'pause with a persistently locked record stops both streams and reports failure',
    () async {
      final file = File.fromUri(dir.uri.resolve('entry.json'));
      expect(await service.updateUgcSegments(entry), isTrue);
      media.video.add(Uint8List.fromList([1, 2]));
      media.audio.add(Uint8List.fromList([5]));
      await _until(() => entry.downloadedBytes == 2);
      final before = await file.readAsString();
      final handle = await file.open();
      try {
        service.waitDownloadQueue.add(entry);
        final requests = media.requests.length;
        await service.cancelDownload(isDelete: false, downloadNext: true);
        expect(entry.status, DownloadStatus.failDownload);
        expect(entry.isCompleted, isFalse);
        expect(service.curDownload.value, same(entry));
        expect(service.waitDownloadQueue.single, same(entry));
        expect(service.downloadList, isEmpty);
        expect(media.video.hasListener, isFalse);
        expect(media.audio.hasListener, isFalse);
        expect(media.requests.length, requests);
        expect(await file.readAsString(), before);
      } finally {
        await handle.close();
      }
      await media.video.close();
      await media.audio.close();
      media = _Media();
      Request.dio.httpClientAdapter = media;
      await service.queueDownload(entry);
      await _until(() => media.audio.hasListener && media.video.hasListener);
      await finish(media.video, [1, 2, 3, 4]);
      await finish(media.audio, [5, 6, 7]);
      await _until(() => service.downloadList.isNotEmpty);
      expect(service.downloadList.single, same(entry));
      expect(entry.isCompleted, isTrue);
      expect(service.waitDownloadQueue, isEmpty);
      expect(
        (await service.readEntryMetadata(entry.entryDirPath))?['is_completed'],
        isTrue,
      );
    },
    skip: !Platform.isWindows,
  );
  test('pause cancels both transfers without fabricating completion', () async {
    media.video.add(Uint8List.fromList([1, 2]));
    media.audio.add(Uint8List.fromList([5]));
    await _until(() => entry.downloadedBytes == 2);
    await service
        .cancelDownload(isDelete: false, downloadNext: false)
        .timeout(const Duration(seconds: 3));
    expect(entry.status, DownloadStatus.pause);
    expect(entry.isCompleted, isFalse);
    expect(service.downloadList, isEmpty);
    expect(media.video.hasListener, isFalse);
    expect(media.audio.hasListener, isFalse);
  });

  test('a blocked metadata refresh reports failure and retains the last committed segments', () async {
    expect(await service.updateUgcSegments(entry), isTrue);
    final file = File.fromUri(dir.uri.resolve('entry.json'));
    final before = await file.readAsString();
    final segments = entry.segments;
    final handle = await file.open();
    try {
      expect(await service.updateUgcSegments(entry), isFalse);
      expect(entry.segments, same(segments));
      expect(await file.readAsString(), before);
    } finally {
      await handle.close();
    }
    expect(await service.updateUgcSegments(entry), isTrue);
    expect(
      (await service.readEntryMetadata(entry.entryDirPath))?['segments'],
      entry.toJson()['segments'],
    );
  }, skip: !Platform.isWindows);

  test(
    'a truncated video cannot be certified when audio finishes later',
    () async {
      await finish(media.video, [1, 2, 3, 4]);
      await _until(() => entry.status == DownloadStatus.audioDownloading);
      final file = File.fromUri(
        dir.uri.resolve('80/${PathUtils.videoNameType2}'),
      );
      await file.writeAsBytes([1]);
      await finish(media.audio, [5, 6, 7]);
      await _until(() => !entry.status.isDownloading);
      expect(entry.isCompleted, isFalse);
      expect(service.downloadList, isEmpty);
      expect(
        (await service.readEntryMetadata(entry.entryDirPath))?['is_completed'],
        isFalse,
      );
      expect(await file.readAsBytes(), [1]);
    },
  );

  double? indicator() {
    final item = DetailItem(
      entry: entry,
      downloadService: service,
      showTitle: true,
      isCurr: true,
      controller: _Selection(),
    );
    final column = item.entryProgress(ThemeData.light()) as Column;
    return (column.children.last as LinearProgressIndicator).value;
  }

  test(
    'combined progress follows audio after video and persists both counts',
    () async {
      await finish(media.video, [1, 2, 3, 4]);
      // The transport may subscribe before the audio headers and resume
      // receipt have been validated by the manager. Until then, an
      // indeterminate indicator is intentional, even after video EOF.
      await _until(
        () =>
            entry.status == DownloadStatus.audioDownloading &&
            entry.audioTotalBytes == 3,
      );
      expect(indicator(), closeTo(4 / 7, .0001));
      media.audio.add(Uint8List.fromList([5, 6]));
      await _until(() => entry.toJson()['audio_downloaded_bytes'] == 2);
      expect(entry.status, DownloadStatus.audioDownloading);
      expect(indicator(), closeTo(6 / 7, .0001));
      await service.cancelDownload(isDelete: false, downloadNext: false);
      final saved = await service.readEntryMetadata(dir.path);
      expect(saved?['downloaded_bytes'], 4);
      expect(saved?['total_bytes'], 4);
      expect(saved?['audio_downloaded_bytes'], 2);
      expect(saved?['audio_total_bytes'], 3);
      final restored = BiliDownloadEntryInfo.fromJson(saved!, dir.path);
      expect(restored.toJson()['audio_downloaded_bytes'], 2);
      expect(indicator(), closeTo(6 / 7, .0001));
      expect(entry.status, DownloadStatus.pause);
    },
  );

  test('combined progress counts audio-first and never completes after truncated video', () async {
    await finish(media.audio, [5, 6, 7]);
    media.video.add(Uint8List.fromList([1]));
    // Closing the fixture stream does not await the peer manager's validated
    // headers or progress callback. Until both transfers report their known
    // lengths, the correct progress bar is indeterminate.
    await _until(
      () =>
          entry.downloadedBytes == 1 &&
          entry.totalBytes == 4 &&
          entry.audioDownloadedBytes == 3 &&
          entry.audioTotalBytes == 3,
    );
    expect(indicator(), closeTo(4 / 7, .0001));
    await media.video.close();
    await _until(() => entry.status == DownloadStatus.failDownload);
    expect(indicator(), isNot(1.0));
    expect(entry.isCompleted, isFalse);
  });

  test('combined progress remains indeterminate for unknown audio length until EOF', () async {
    await service.cancelDownload(isDelete: false, downloadNext: false);
    await media.video.close();
    await media.audio.close();
    media = _Media()..unknownAudioLength = true;
    Request.dio.httpClientAdapter = media;
    await service.queueDownload(entry);
    await _until(() => media.audio.hasListener && media.video.hasListener);
    await finish(media.video, [1, 2, 3, 4]);
    await _until(() => entry.status == DownloadStatus.audioDownloading);
    expect(indicator(), isNull);
    await finish(media.audio, [5, 6, 7]);
    await _until(() => entry.isCompleted);
    expect(indicator(), 1.0);
    expect(entry.toJson()['audio_total_bytes'], 3);
  });

  test(
    'combined progress cannot show 100 percent before the metadata commit',
    () async {
      final handle = await File.fromUri(dir.uri.resolve('entry.json')).open();
      try {
        await finish(media.video, [1, 2, 3, 4]);
        await finish(media.audio, [5, 6, 7]);
        await _until(
          () => dir.listSync().any((e) => e.path.contains('.pilidesk-entry-')),
        );
        expect(entry.isCompleted, isFalse);
        expect(indicator(), isNot(1.0));
      } finally {
        await handle.close();
      }
      await _until(() => entry.isCompleted);
      expect(indicator(), 1.0);
    },
    skip: !Platform.isWindows,
  );
}
