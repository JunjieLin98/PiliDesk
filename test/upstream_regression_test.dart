import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/tcp/live.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List header({int total = 32, int size = 16}) {
  final b = ByteData(16)
    ..setUint32(0, total, Endian.big)
    ..setUint16(4, size, Endian.big)
    ..setUint16(6, 1, Endian.big)
    ..setUint32(8, 5, Endian.big)
    ..setUint32(12, 9, Endian.big);
  return b.buffer.asUint8List();
}

void main() {
  test('valid live header remains parseable', () {
    final parsed = PackageHeaderRes.fromBytesData(header());
    expect(parsed?.seq, 9);
    expect(parsed?.headerSize, 16);
  });
  for (final length in [0, 9, 10, 11, 12, 13, 14, 15]) {
    test('live header length $length is rejected without RangeError', () {
      expect(PackageHeaderRes.fromBytesData(Uint8List(length)), isNull);
    });
  }
  test('invalid live header bounds rejected', () {
    expect(PackageHeaderRes.fromBytesData(header(size: 15)), isNull);
    expect(PackageHeaderRes.fromBytesData(header(size: 17)), isNull);
    expect(PackageHeaderRes.fromBytesData(header(total: 15)), isNull);
  });
  test('live data validates every payload before slicing or inflating', () {
    final received = <dynamic>[];
    final stream = LiveMessageStream(
      streamToken: '',
      roomId: 0,
      uid: 0,
      servers: const [],
    )..addEventListener(received.add);
    final packet = [...header(total: 18), ...utf8.encode('{}')];
    final compressed = zlib.encode([...packet, ...packet]);
    final frame = Uint8List.fromList([
      ...header(total: 16 + compressed.length),
      ...compressed,
    ])..[7] = 2;
    stream
      ..onData('unsupported')
      ..onData(Uint8List.fromList([...header(total: 19), 123, 125]))
      ..onData(Uint8List.sublistView(frame, 0, frame.length - 1));
    expect(received, isEmpty);
    stream
      ..onData(frame)
      ..onData(
        Uint8List.fromList([...packet, ...packet, ...header(total: 99)]),
      );
    expect(received, hasLength(4));
  });
  const signed =
      '/upgcxcode/01/video.m4s?os=cosovbv&upsig=fake%2Bsig%2fabc&trid=x%252Fz&trid=a+b&empty=';
  for (final port in ['', ':443', ':4483']) {
    test('backup CDN preserves API-provided host and signed query $port', () {
      final input = 'https://upos-sz-mirrorcosov.bilivideo.com$port$signed';
      final actual = VideoUtils.getCdnUrl([
        input,
      ], defaultCDNService: CDNService.backupUrl);
      expect(actual, input);
    });
  }
  test(
    'base and Akamai URLs preserve repeated, case-sensitive query bytes',
    () {
      const first = 'https://upos-sz-mirrorhw.bilivideo.com:4483$signed';
      const ak = 'https://upos-hz-mirrorakam.akamaized.net:443$signed';
      expect(
        VideoUtils.getCdnUrl([
          first,
          ak,
        ], defaultCDNService: CDNService.baseUrl),
        first,
      );
      expect(
        VideoUtils.getCdnUrl([first, ak], defaultCDNService: CDNService.akamai),
        ak,
      );
      expect(
        VideoUtils.getCdnUrl([first], defaultCDNService: CDNService.akamai),
        first,
      );
    },
  );
  test('audio opt-out and download mirror selection keep the original URL', () {
    VideoUtils.disableAudioCDN = true;
    addTearDown(() => VideoUtils.disableAudioCDN = false);
    for (final host in [
      'upos-sz-mirrorhw.bilivideo.com',
      'upos-tf-all-tx.bilivideo.com',
      'proxy-tf-all-ws.bilivideo.com',
    ]) {
      final input = 'https://$host:8080$signed';
      expect(
        VideoUtils.getCdnUrl(
          [input],
          defaultCDNService: CDNService.ali,
          isAudio: true,
        ),
        input,
      );
      expect(
        VideoUtils.getCdnUrl([input], defaultCDNService: CDNService.backupUrl),
        input,
      );
    }
  });
  test('configured replacement keeps its original endpoint policy', () {
    final chosen = Uri.parse(
      VideoUtils.getCdnUrl([
        'https://upos-sz-mirrorhw.bilivideo.com:4483$signed',
      ], defaultCDNService: CDNService.ali),
    );
    expect(chosen.host, CDNService.ali.host);
    expect(chosen.port, 443);
    expect(chosen.queryParametersAll['trid'], ['x%2Fz', 'a b']);
  });
}
