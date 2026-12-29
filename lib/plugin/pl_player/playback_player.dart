import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:media_kit/media_kit.dart';

/// A single entry point for video, audio and animated images. Native mpv can
/// silently ignore unrecognised options, so check the live handle before open.
Future<Player> createPlaybackPlayer({
  Map<String, String> options = const {},
  MPVLogLevel logLevel = MPVLogLevel.error,
}) async {
  final player = await Player.create(
    configuration: PlayerConfiguration(
      options: Platform.isWindows ? WindowsMedia.options(options) : options,
      logLevel: logLevel,
    ),
  );
  if (Platform.isWindows) {
    try {
      WindowsMedia.requireVerifiedTls(player.getProperty);
    } catch (_) {
      await player.dispose();
      rethrow;
    }
  }
  return player;
}

/// mpv volume is cubic. Put additional gain before the limiter, in half-dB
/// steps, keeping mpv's post-filter gain at or below unity.
String? boostFilter(double volume) {
  if (volume <= 1.0) return null;
  final db = (60 * math.log(volume) / math.ln10 * 2).round() / 2;
  final gain = math.pow(10, db / 20).toDouble();
  return 'alimiter=level_in=${gain.toStringAsFixed(3)}:limit=1:level=0';
}

abstract final class WindowsMedia {
  static Map<String, String> options(Map<String, String> input) {
    final volume = double.tryParse(input['volume'] ?? '');
    return {
      ...input,
      if (volume != null)
        'volume': volume.isFinite ? volume.clamp(0.0, 100.0).toString() : '0',
      'tls-verify': 'yes',
    };
  }

  static void requireVerifiedTls(String Function(String) read) {
    if (read('options/tls-verify') != 'yes') {
      throw StateError('播放器无法启用 TLS 证书验证');
    }
  }

  /// The pinned media_kit binding sets af synchronously but discards mpv's
  /// status. Inspect the active filter, including its gain, on every change.
  /// mpv may quote numeric parameters as %length%value.
  static double applyLimiter(
    double volume,
    String Function(String) read,
    void Function(String, String) write,
  ) {
    final value = volume.isFinite ? volume.clamp(0.0, 3.0) : 0.0;
    final boost = boostFilter(value);
    String current() => read('af').replaceAll(RegExp(r'%[0-9]+%'), '');
    var active = current();
    if (boost != null) {
      if (active != boost) {
        write('af', boost);
        active = current();
      }
      if (active == boost) return value;
    }
    if (active.contains('alimiter')) {
      write('af', '');
      if (current().contains('alimiter')) return 0;
    }
    return math.min(value, 1.0);
  }

  static Future<void> setVolume(
    Player player,
    double requested, {
    void Function(double)? applied,
  }) {
    final effective = applyLimiter(
      requested,
      player.getProperty,
      player.setProperty,
    );
    applied?.call(effective);
    return player.setVolume(math.min(100.0, effective * 100));
  }
}
