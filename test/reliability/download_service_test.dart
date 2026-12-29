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

class _Media implements HttpClientAdapter {
  final video = StreamController<Uint8List>();
  final audio = StreamController<Uint8List>();
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions req,
    Stream<Uint8List>? input,
    Future<void>? cancel,
  ) {
    requests.add(req);
    if (req.path.endsWith('.bin')) {
      final first = req.path.contains('video.bin');
      return Future.value(
        ResponseBody(
          first ? video.stream : audio.stream,
          200,
          headers: {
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
  test('truncated audio cannot certify a complete video', () async {
    await finish(media.video, [1, 2, 3, 4]);
    await finish(media.audio, [5, 6]);
    await _until(() => entry.status == DownloadStatus.failDownloadAudio);
    expect(entry.isCompleted, isFalse);
    expect(service.downloadList, isEmpty);
  });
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
}
