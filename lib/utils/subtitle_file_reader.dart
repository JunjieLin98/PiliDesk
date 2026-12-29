import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/utils/subtitle_utils.dart';
import 'package:flutter/foundation.dart' show compute;

/// Read only the explicitly selected file. Invalid or missing inputs do not
/// create a cache receipt or change the active subtitle track.
Future<({bool isData, String id})?> readSubtitleFile({
  required String path,
  required String fileName,
}) async {
  try {
    final file = File(path);
    if (!SubtitleUtils.isJson(fileName)) {
      final handle = await file.open();
      await handle.close();
      return (isData: false, id: path);
    }
    final json = jsonDecode(await file.readAsString());
    if (json is! Map || json['body'] is! List) return null;
    final body = json['body'] as List;
    final vtt = await compute<List, String>(SubtitleUtils.json2Vtt, body);
    return (isData: true, id: vtt);
  } catch (_) {
    return null;
  }
}
