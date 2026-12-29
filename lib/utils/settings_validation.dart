import 'dart:math' as math;

abstract final class SettingsValidation {
  static const defaultSpring = [1.0, 438.64908449286037, 41.88790204786391];
  static const defaultSpeedList = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0];

  static List<int> indices(Object? raw, int length) {
    if (raw is! List) return [];
    return raw
        .whereType<int>()
        .where((index) => index >= 0 && index < length)
        .toSet()
        .toList();
  }

  static double? speed(Object? raw) {
    if (raw is! num || !raw.isFinite || raw < .1 || raw > 16.0) return null;
    return raw.toDouble();
  }

  static List<double> speeds(Object? raw) {
    if (raw is! List) return defaultSpeedList.toList();
    final result = raw.map(speed).whereType<double>().toSet().toList()..sort();
    return result.isEmpty ? defaultSpeedList.toList() : result;
  }

  static List<double>? _physical(Object? raw) {
    if (raw is! List || raw.length != 3) return null;
    final result = <double>[];
    for (final value in raw) {
      if (value is! num || !value.isFinite || value <= 0) return null;
      result.add(value.toDouble());
    }
    return result;
  }

  static ({double duration, double bounce})? springTiming(Object? raw) {
    final physical = _physical(raw);
    if (physical == null) return null;
    final omega = math.sqrt(physical[1] / physical[0]);
    final duration = 2 * math.pi / omega;
    final ratio = physical[2] / (2 * physical[0] * omega);
    final bounce = ratio < 1 ? 1 - ratio : 1 / ratio - 1;
    if (!duration.isFinite ||
        duration <= 0 ||
        !ratio.isFinite ||
        ratio <= 0 ||
        !bounce.isFinite ||
        bounce <= -1 ||
        bounce >= 1) {
      return null;
    }
    return (duration: duration, bounce: bounce);
  }

  static List<double>? springPhysical(Object? raw) =>
      springTiming(raw) == null ? null : _physical(raw);

  static List<double>? springFromTiming(double? duration, double? bounce) {
    if (duration == null ||
        !duration.isFinite ||
        duration <= 0 ||
        bounce == null ||
        !bounce.isFinite ||
        bounce <= -1 ||
        bounce >= 1) {
      return null;
    }
    final omega = 2 * math.pi / duration;
    final ratio = bounce > 0 ? 1 - bounce : 1 / (bounce + 1);
    return springPhysical([1.0, omega * omega, 2 * omega * ratio]);
  }

  static String regexPattern(Object? raw) {
    if (raw is! String) return '';
    try {
      RegExp(raw);
      return raw;
    } on FormatException {
      return '';
    }
  }

  static RegExp appendLiteral(
    RegExp current,
    String literal, {
    required bool enabled,
  }) {
    if (literal.isEmpty) return current;
    final escaped = RegExp.escape(literal);
    final previous = enabled ? current.pattern : '';
    return RegExp(
      previous.isEmpty ? escaped : '$previous|$escaped',
      caseSensitive: current.isCaseSensitive,
      multiLine: current.isMultiLine,
      unicode: current.isUnicode,
      dotAll: current.isDotAll,
    );
  }
}
