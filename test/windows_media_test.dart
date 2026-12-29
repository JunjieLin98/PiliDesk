import 'package:PiliPlus/plugin/pl_player/playback_player.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Windows always verifies TLS, even for conflicting caller options', () {
    final options = WindowsMedia.options({
      'tls-verify': 'no',
      'video-sync': 'audio',
      'volume': '200',
    });
    expect(options['tls-verify'], 'yes');
    expect(options['video-sync'], 'audio');
    expect(options['volume'], '100.0');
    for (final value in ['no', '', 'false']) {
      expect(
        () => WindowsMedia.requireVerifiedTls((_) => value),
        throwsStateError,
      );
    }
    WindowsMedia.requireVerifiedTls(
      (key) => key == 'options/tls-verify' ? 'yes' : 'no',
    );
  });
  test('read back the exact limiter before exposing boost, skip redundant writes and clear on mute', () {
    var af = '';
    final writes = <String>[];
    double adjust(double v) =>
        WindowsMedia.applyLimiter(v, (_) => af, (key, value) {
          expect(key, 'af');
          writes.add(value);
          af = value.replaceFirst('level_in=', 'level_in=%5%');
        });
    expect(adjust(1.5), 1.5);
    expect(writes.single, 'alimiter=level_in=3.350:limit=1:level=0');
    expect(adjust(1.5), 1.5);
    expect(writes, hasLength(1));
    expect(adjust(0), 0);
    expect(writes.last, isEmpty);
    expect(adjust(.76), .76);
    expect(writes, hasLength(2));
  });
  test('rejection, stale filter and unsafe gain fail closed', () {
    var af = '';
    double adjust(double v) =>
        WindowsMedia.applyLimiter(v, (_) => af, (_, _) {});
    expect(adjust(1.5), 1);
    af = 'alimiter=level_in=8.000:limit=1:level=0';
    expect(adjust(1.5), 0);
    expect(adjust(.6), 0);
    af = '';
    expect(adjust(double.nan), 0);
    expect(adjust(-1), 0);
    expect(adjust(1), 1);
  });
}
