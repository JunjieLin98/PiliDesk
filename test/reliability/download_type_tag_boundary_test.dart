import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

BiliDownloadEntryInfo entry(String? tag) =>
    BiliDownloadEntryInfo(
        isCompleted: true,
        totalBytes: 4,
        downloadedBytes: 4,
        title: 'fixture',
        cover: '',
        typeTag: tag,
        preferedVideoQuality: 80,
        guessedTotalBytes: 4,
        totalTimeMilli: 60000,
        danmakuCount: 0,
        avid: 42,
        bvid: 'fixture',
        pageData: PageInfo(cid: 1, page: 1, hasAlias: false, tid: 0),
      )
      ..entryDirPath = 'fixture/local-entry'
      ..pageDirPath = 'fixture'
      ..mediaType = 2
      ..hasDashAudio = true
      ..status = .completed;

void main() {
  for (final invalid in [
    '../outside',
    '..\\outside',
    'C:escape',
    'D:\\escape',
    '/absolute',
    'name.',
    'name ',
    'bad:name',
    'NUL',
    'com1',
    'LPT9',
    'CON.txt',
    null,
    '',
    '.',
    '..',
  ]) {
    test('untrusted typeTag fixture: ${invalid ?? "null"}', () {
      expect(() => FileSource.fromEntry(entry(invalid)), throwsFormatException);
    });
  }

  test('ordinary quality and legacy alphanumeric tags keep their paths', () {
    for (final tag in [
      '80',
      'audio_192',
      'legacy-quality',
      'lua.flv720.bili2api.64',
    ]) {
      final source = FileSource.fromEntry(entry(tag));
      expect(
        source.videoSource,
        path.join('fixture/local-entry', tag, 'video.m4s'),
      );
      expect(
        source.audioSource,
        path.join('fixture/local-entry', tag, 'audio.m4s'),
      );
    }
  });
}
