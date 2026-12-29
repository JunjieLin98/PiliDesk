import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter_test/flutter_test.dart';

VideoItem stream(int id, String? codec) => VideoItem(
  id: id,
  quality: VideoQuality.fromCode(id),
  codecs: codec,
  baseUrl: 'https://fixture.invalid/video-$id',
);
FormatItem format(int id, List<String>? codecs) =>
    FormatItem(quality: id, codecs: codecs, displayDesc: 'quality-$id');

void main() {
  test('advertised but missing quality cannot select an empty DASH group', () {
    final result = VideoUtils.findTargetVideo(
      [stream(120, 'av01'), stream(80, 'avc1')],
      112,
      [120, 112, 80],
      [
        format(120, ['av01']),
        format(112, ['av01']),
        format(80, ['avc1']),
      ],
      [.AV1, .AVC],
    );
    expect(result.$1, 80);
    expect(result.$2.quality, 80);
    expect(result.$3, VideoDecodeFormatType.AVC);
    expect(result.$4.id, 80);
  });
  test('unordered DASH chooses actual highest eligible quality', () {
    final result = VideoUtils.findTargetVideo(
      [stream(32, 'avc1'), stream(80, 'avc1')],
      80,
      [80, 32],
      [
        format(80, ['avc1']),
        format(32, ['avc1']),
      ],
      [.AVC],
    );
    expect(result.$1, 80);
  });
  test(
    'codec selection and label agree with actual stream, not advertisement',
    () {
      final result = VideoUtils.findTargetVideo(
        [stream(80, 'avc1')],
        80,
        [80],
        [
          format(80, ['av01', 'avc1']),
        ],
        [.AV1, .AVC],
      );
      expect(result.$3, VideoDecodeFormatType.AVC);
      expect(result.$4.codecs, 'avc1');
      expect(result.$2.codecs, ['avc1']);
    },
  );
  test('missing support metadata synthesizes correct actual format', () {
    final result = VideoUtils.findTargetVideo(
      [stream(80, 'hvc1')],
      80,
      [80],
      [],
      [.HEVC],
    );
    expect(result.$1, 80);
    expect(result.$2.quality, 80);
    expect(result.$2.codecs, ['hvc1']);
    expect(result.$3, VideoDecodeFormatType.HEVC);
  });
  test('unknown or null codec cannot displace a known playable stream', () {
    final result = VideoUtils.findTargetVideo(
      [stream(120, 'unknown-codec'), stream(80, null), stream(80, 'avc1')],
      120,
      [120, 80],
      [
        format(120, ['av01']),
        format(80, ['av01', 'avc1']),
      ],
      [.AV1, .AVC],
    );
    expect(result.$1, 80);
    expect(result.$3, VideoDecodeFormatType.AVC);
    expect(result.$4.codecs, 'avc1');
  });
  test('actual preferred codec within selected quality still works', () {
    final result = VideoUtils.findTargetVideo(
      [stream(80, 'avc1'), stream(80, 'av01')],
      80,
      [80],
      [
        format(80, ['avc1', 'av01']),
      ],
      [.AV1, .AVC],
    );
    expect(result.$3, VideoDecodeFormatType.AV1);
    expect(result.$4.codecs, 'av01');
  });
  test('all unknown or empty representations fail explicitly without a false codec', () {
    expect(
      () => VideoUtils.findTargetVideo(
        [stream(80, null), stream(64, 'unknown')],
        80,
        [80],
        null,
        [.AV1],
      ),
      throwsStateError,
    );
    expect(
      () => VideoUtils.findTargetVideo([], 80, null, null, [.AV1]),
      throwsStateError,
    );
  });
}
