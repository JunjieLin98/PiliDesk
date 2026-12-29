import 'package:hive_ce/hive.dart';

/// Indicates an import failed, with the original boxes restored if possible.
/// The message intentionally contains no setting values or raw exception data.
class SettingsImportException implements Exception {
  SettingsImportException(this.causeType, List<String> rollbackFailures)
    : rollbackFailures = List.unmodifiable(rollbackFailures);
  final String causeType;
  final List<String> rollbackFailures;
  bool get rollbackFailed => rollbackFailures.isNotEmpty;
  @override
  String toString() => rollbackFailed
      ? 'Settings import failed ($causeType); could not restore: ${rollbackFailures.join(', ')}'
      : 'Settings import failed ($causeType); original settings restored.';
}

/// Hive has no cross-box transaction. Validate before touching either box,
/// serialize imports, then restore both touched boxes on a write failure.
class SettingsImportTransaction {
  Future<void> _tail = Future.value();

  Future<List<void>> apply(
    Box<dynamic> setting,
    Box<dynamic> video,
    Map<String, dynamic> input,
  ) => Future<List<void>>.sync(() {
    // Clone before enqueueing, so callers cannot mutate queued input.
    final settingsData = _section(input, setting.name);
    final videoData = _section(input, video.name);
    final operation = _tail.then((_) async {
      final oldSettings = Map<dynamic, dynamic>.of(setting.toMap());
      final oldVideo = Map<dynamic, dynamic>.of(video.toMap());
      var settingTouched = false;
      var videoTouched = false;
      try {
        settingTouched = true;
        await _replace(setting, settingsData);
        videoTouched = true;
        await _replace(video, videoData);
        return const <void>[null, null];
      } catch (e, stack) {
        final rollbackFailures = <String>[];
        if (settingTouched) {
          try {
            await _replace(setting, oldSettings);
          } catch (_) {
            rollbackFailures.add(setting.name);
          }
        }
        if (videoTouched) {
          try {
            await _replace(video, oldVideo);
          } catch (_) {
            rollbackFailures.add(video.name);
          }
        }
        Error.throwWithStackTrace(
          SettingsImportException(e.runtimeType.toString(), rollbackFailures),
          stack,
        );
      }
    });
    _tail = operation.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return operation;
  });

  // Put replacements first; only remove obsolete keys after the write
  // succeeds. Rollback uses the same ordering to avoid a destructive clear.
  Future<void> _replace(Box<dynamic> box, Map<dynamic, dynamic> entries) async {
    await box.putAll(entries);
    final obsolete = box.keys
        .where((key) => !entries.containsKey(key))
        .toList();
    if (obsolete.isNotEmpty) await box.deleteAll(obsolete);
  }

  Map<String, dynamic> _section(Map<String, dynamic> root, String name) {
    final raw = root[name];
    if (raw is! Map) {
      throw FormatException('Invalid or missing settings section $name.');
    }
    return _jsonMap(raw, 0);
  }

  Map<String, dynamic> _jsonMap(Map raw, int depth) {
    if (depth > 128) {
      throw const FormatException('Settings nesting is too deep.');
    }
    final result = <String, dynamic>{};
    for (final entry in raw.entries) {
      final key = entry.key;
      if (key is! String) {
        throw const FormatException('Settings keys must be strings.');
      }
      result[key] = _jsonValue(entry.value, depth + 1);
    }
    return result;
  }

  Object? _jsonValue(Object? value, int depth) {
    if (depth > 128) {
      throw const FormatException('Settings nesting is too deep.');
    }
    if (value == null || value is String || value is bool) return value;
    if (value is num && value.isFinite) return value;
    if (value is Map) return _jsonMap(value, depth);
    if (value is List) {
      return value.map((v) => _jsonValue(v, depth + 1)).toList();
    }
    throw const FormatException('Unsupported settings value.');
  }
}
