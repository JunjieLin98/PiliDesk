import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

/// Image export names are single path components, including on Windows.
abstract final class ImageExport {
  static final _invalid = RegExp(r'[<>:"/\\|?*\x00-\x1f]');
  static final _trailing = RegExp(r'[. ]+$');
  static final _device = RegExp(
    r'^(CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|COM[1-9¹²³]|LPT[1-9¹²³])$',
    caseSensitive: false,
  );

  static String _truncate(String value, int maxBytes) {
    var bytes = 0;
    final result = StringBuffer();
    for (final rune in value.runes) {
      final unit = String.fromCharCode(rune);
      final length = utf8.encode(unit).length;
      if (bytes + length > maxBytes) break;
      result.write(unit);
      bytes += length;
    }
    return result.toString();
  }

  static String safeName(String raw) {
    var name = raw
        .trim()
        .split(RegExp(r'[/\\]'))
        .last
        .replaceAll(_invalid, '_')
        .replaceAll(_trailing, '')
        .trimLeft();
    if (name.isEmpty || name == '.' || name == '..') name = 'image';
    if (_device.hasMatch(name.split('.').first.trimRight())) name = '_$name';
    final ext = _truncate(path.extension(name), 32);
    final stem = _truncate(
      path.basenameWithoutExtension(name),
      180 - utf8.encode(ext).length,
    ).replaceAll(_trailing, '');
    return '${stem.isEmpty ? 'image' : stem}$ext';
  }

  /// Batch exports never move/delete shared originals or overwrite unrelated
  /// outputs. Reserve an unused filename before writing to it.
  static Future<List<File>> copyBatch(
    List<(File, String)> items,
    Directory target,
  ) async {
    final used = <String>{
      await for (final entry in target.list(followLinks: false))
        path.basename(entry.path).toLowerCase(),
    };
    final saved = <File>[];
    for (final (source, rawName) in items) {
      final name = safeName(rawName);
      final stem = path.basenameWithoutExtension(name);
      final ext = path.extension(name);
      for (var index = 0; ; index++) {
        final candidate = index == 0 ? name : '$stem ($index)$ext';
        final key = candidate.toLowerCase();
        if (used.contains(key)) continue;
        final file = File(path.join(target.path, candidate));
        try {
          await file.create(exclusive: true);
        } on PathExistsException {
          used.add(key);
          continue;
        }
        used.add(key);
        try {
          await source.copy(file.path);
          saved.add(file);
        } catch (_) {
          // Remove only the new destination reserved by this operation.
          try {
            await file.delete();
          } catch (_) {}
          rethrow;
        }
        break;
      }
    }
    return saved;
  }
}
