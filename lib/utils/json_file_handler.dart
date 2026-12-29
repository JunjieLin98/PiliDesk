import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:PiliPlus/services/logger.dart';
import 'package:catcher_2/catcher_2.dart';

class JsonFileHandler extends ReportHandler {
  final bool enableDeviceParameters;
  final bool enableApplicationParameters;
  final bool enableStackTrace;
  final bool enableCustomParameters;
  final bool printLogs;
  final bool handleWhenRejected;

  static const maxLogBytes = 2 * 1024 * 1024;
  static const _maxRecordBytes = 32 * 1024;
  static const _maxVisibleRecords = 200;
  static Future<void> _tail = Future.value();

  JsonFileHandler._({
    this.enableDeviceParameters = true,
    this.enableApplicationParameters = true,
    this.enableStackTrace = true,
    this.enableCustomParameters = true,
    this.printLogs = false,
    this.handleWhenRejected = false,
  });

  static Future<T> _serialized<T>(Future<T> Function() operation) {
    final result = _tail.then((_) => operation());
    // Report failure to its caller, but never poison the next operation.
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  static Future<JsonFileHandler?> init({
    bool enableDeviceParameters = true,
    bool enableApplicationParameters = true,
    bool enableStackTrace = true,
    bool enableCustomParameters = true,
    bool printLogs = false,
    bool handleWhenRejected = false,
  }) async {
    try {
      await add((raf) async => raf);
      return JsonFileHandler._(
        enableDeviceParameters: enableDeviceParameters,
        enableApplicationParameters: enableApplicationParameters,
        enableStackTrace: enableStackTrace,
        enableCustomParameters: enableCustomParameters,
        printLogs: printLogs,
        handleWhenRejected: handleWhenRejected,
      );
    } catch (_) {
      logger.w('Unable to initialize diagnostic log');
      return null;
    }
  }

  static Future<void> add(
    Future<RandomAccessFile> Function(RandomAccessFile) onValue,
  ) => _serialized(() async {
    final file = await LoggerUtils.getLogsPath();
    final raf = await file.open(mode: FileMode.writeOnlyAppend);
    try {
      await onValue(raf);
      await raf.flush();
    } finally {
      await raf.close();
    }
  });

  static Future<void> clear() => add((raf) async {
    await raf.truncate(0);
    return raf.setPosition(0);
  });

  // Bound both disk reads and rendered/copied history. The first line of a
  // tail read may be partial and is deliberately discarded.
  static Future<List<Report>> readReports() => _serialized(() async {
    final file = await LoggerUtils.getLogsPath();
    final raf = await file.open();
    try {
      final length = await raf.length();
      final start = math.max(0, length - maxLogBytes);
      await raf.setPosition(start);
      final bytes = await raf.read(math.min(length, maxLogBytes));
      final lines = const LineSplitter().convert(
        utf8.decode(bytes, allowMalformed: true),
      );
      return lines
          .skip(start == 0 ? 0 : 1)
          .where((line) => line.isNotEmpty)
          .toList()
          .reversed
          .take(_maxVisibleRecords)
          .map(_readReport)
          .toList();
    } finally {
      await raf.close();
    }
  });

  static Report _readReport(String line) {
    if (line.length <= _maxRecordBytes) {
      try {
        final value = jsonDecode(line);
        if (value is Map<String, dynamic>) {
          final error = value['error'];
          final dateTime = value['dateTime'];
          return Report(
            value['privacyVersion'] == 1 &&
                    error is String &&
                    _safeType.hasMatch(error)
                ? error
                : 'Legacy diagnostic (message omitted)',
            _safeStack(value['stackTrace']),
            dateTime is String
                ? DateTime.tryParse(dateTime) ?? DateTime(1970)
                : DateTime(1970),
            safeDeviceParameters(value['deviceParameters']),
            safeApplicationParameters(value['applicationParameters']),
            safeCustomParameters(value['customParameters']),
            null,
          );
        }
      } catch (_) {
        // Do not include the parse error, source line, or raw exception.
      }
    }
    return Report(
      'Unreadable diagnostic entry omitted',
      null,
      DateTime(1970),
      const {},
      const {},
      const {},
      null,
    );
  }

  static final _safeType = RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]{0,95}$');
  static final _safeFrame = RegExp(
    r'^#\d{1,5}\s+[A-Za-z0-9_.$<> ()=-]{1,150}\s+\('
    r'(?:package:[A-Za-z0-9_./-]+\.dart|dart:[A-Za-z0-9_./-]+)'
    r':\d{1,9}(?::\d{1,9})?\)$',
  );

  // Only package/Dart source frames are useful for shared diagnostics.
  // Never retain absolute filesystem paths, arbitrary stack messages or URLs.
  static String? _safeStack(Object? value) {
    if (value == null) return null;
    final raw = value.toString();
    final bounded = raw.substring(0, math.min(raw.length, 64 * 1024));
    final safe = const LineSplitter()
        .convert(bounded)
        .where((line) => line.length <= 256 && _safeFrame.hasMatch(line))
        .take(80)
        .join('\n');
    return safe.isEmpty ? null : safe;
  }

  static Map<String, dynamic> safeDeviceParameters(Object? value) {
    if (value is! Map) return {};
    return {
      for (final key in [
        'numberOfCores',
        'systemMemoryInMegabytes',
        'buildNumber',
      ])
        if (value[key] is int) key: value[key],
      if (value['displayVersion'] is String &&
          RegExp(r'^\d{2}H[12]$').hasMatch(value['displayVersion'] as String))
        'displayVersion': value['displayVersion'],
    };
  }

  static Map<String, dynamic> safeApplicationParameters(Object? value) {
    if (value is! Map) return {};
    return {
      for (final key in ['version', 'buildNumber'])
        if (value[key] is String &&
            RegExp(r'^\d{1,10}(?:\.\d{1,10}){0,3}$')
                .hasMatch(value[key] as String))
          key: value[key],
    };
  }

  static Map<String, dynamic> safeCustomParameters(Object? value) {
    if (value is! Map) return {};
    final patterns = {
      'Build Time': RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$'),
      'Commit Hash': RegExp(r'^[a-fA-F0-9]{7,64}$'),
      'MPV Api Version': RegExp(r'^\d{1,10}\.\d{1,10}$'),
    };
    return {
      for (final entry in patterns.entries)
        if (value[entry.key] is String &&
            entry.value.hasMatch(value[entry.key] as String))
          entry.key: value[entry.key],
    };
  }

  @override
  Future<bool> handle(Report report) async {
    try {
      if (printLogs) logger.d('Writing privacy-filtered diagnostic report');
      final type = report.error.runtimeType.toString();
      final stack = enableStackTrace ? _safeStack(report.stackTrace) : null;
      final json = {
        'privacyVersion': 1,
        'error': _safeType.hasMatch(type) ? type : 'Error',
        'dateTime': report.dateTime.toIso8601String(),
        'stackTrace': ?stack,
        if (enableDeviceParameters)
          'deviceParameters': safeDeviceParameters(report.deviceParameters),
        if (enableApplicationParameters)
          'applicationParameters': safeApplicationParameters(
            report.applicationParameters,
          ),
        if (enableCustomParameters)
          'customParameters': safeCustomParameters(report.customParameters),
      };
      final bytes = utf8.encode('${jsonEncode(json)}\n');
      if (bytes.length > _maxRecordBytes) return false;
      await add((raf) async {
        if (await raf.length() + bytes.length > maxLogBytes) {
          // One bounded log; discard old entries at rotation instead of
          // preserving unfiltered legacy data in a separate backup file.
          await raf.truncate(0);
          await raf.setPosition(0);
        }
        return raf.writeFrom(bytes);
      });
      return true;
    } catch (_) {
      logger.w('Unable to write diagnostic log');
      return false;
    }
  }
}
