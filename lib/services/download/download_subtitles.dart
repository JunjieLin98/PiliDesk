import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/models_new/video/video_play_info/subtitle.dart';
import 'package:PiliPlus/utils/extension/file_ext.dart';
import 'package:PiliPlus/utils/extension/string_ext.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/subtitle_utils.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:path/path.dart' as path;

/// Sidecars are immutable. A reader sees an entire generation by following
/// entry.json; a failed metadata rename must not corrupt the prior captions.
final class DownloadSubtitles {
  DownloadSubtitles._();

  final local = <LocalSubtitle>[];
  final _data = <Uint8List>[];
  final _created = <File>[];

  static final _language = RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]*$');
  static final _invalidLabel = RegExp(r'[\x00-\x1f\x7f/\\]');

  static Future<DownloadSubtitles?> fetch(
    List<Subtitle> tracks,
    String directory,
    bool Function() current, {
    CancelToken? cancelToken,
  }) async {
    final ids = <int>{};
    for (final sub in tracks) {
      final id = sub.id;
      final url = Uri.tryParse(sub.subtitleUrl.http2https);
      if (id == null ||
          id <= 0 ||
          !ids.add(id) ||
          !_language.hasMatch(sub.lan) ||
          _invalidLabel.hasMatch(sub.lanDoc ?? '') ||
          url == null ||
          url.scheme != 'https' ||
          url.host.isEmpty ||
          url.userInfo.isNotEmpty) {
        return null;
      }
    }
    final batch = DownloadSubtitles._();
    // Avoid launching every language in parallel for every selected item.
    for (final sub in tracks) {
      if (!current()) return null;
      final bytes = await SubtitleUtils.getSubtitle(
        sub.subtitleUrl!,
        cancelToken: cancelToken,
      );
      if (bytes == null || !current() || !_readable(bytes)) return null;
      batch.local.add(
        sub.toLocal(directory, generation: sha256.convert(bytes).toString()),
      );
      batch._data.add(bytes);
    }
    return batch;
  }

  static bool _readable(Uint8List bytes) {
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map || data['body'] is! List) return false;
    for (final cue in data['body'] as List) {
      if (cue is! Map || cue['content'] is! String) return false;
      final start = cue['from'], end = cue['to'];
      if (start is! num ||
          end is! num ||
          !start.isFinite ||
          !end.isFinite ||
          start < 0 ||
          end < start) {
        return false;
      }
    }
    return true;
  }

  /// Called under the entry lock, on the same volume as entry.json. Only
  /// rename complete, flushed files; never follow a linked subtitle folder.
  Future<void> install(Directory staging) async {
    final root = Directory(
      path.join(staging.parent.path, PathUtils.subtitleDir),
    );
    if (FileSystemEntity.typeSync(root.path, followLinks: false) ==
        FileSystemEntityType.notFound) {
      await root.create();
    }
    if (FileSystemEntity.typeSync(root.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw const FileSystemException('Invalid subtitle directory');
    }
    for (var i = 0; i < local.length; i++) {
      final track = local[i];
      final target = File(track.path);
      final type = FileSystemEntity.typeSync(target.path, followLinks: false);
      if (type != FileSystemEntityType.notFound) {
        // Identical refreshes reuse a verified immutable file. A corrupt or
        // unrelated collision grants no permission to delete or overwrite it.
        if (type != FileSystemEntityType.file ||
            await target.length() != _data[i].length ||
            (await sha256.bind(target.openRead()).first).toString() !=
                track.generation) {
          throw const FileSystemException('Conflicting subtitle file');
        }
        continue;
      }
      final temp = File(path.join(staging.path, 'track-$i'));
      await temp.writeAsBytes(_data[i], flush: true);
      if (FileSystemEntity.typeSync(root.path, followLinks: false) !=
              FileSystemEntityType.directory ||
          FileSystemEntity.typeSync(target.path, followLinks: false) !=
              FileSystemEntityType.notFound) {
        throw const FileSystemException('Subtitle target changed');
      }
      await temp.rename(target.path);
      _created.add(target);
    }
  }

  Future<void> discard() async {
    for (final file in _created) {
      if (FileSystemEntity.typeSync(file.parent.path, followLinks: false) ==
              FileSystemEntityType.directory &&
          FileSystemEntity.typeSync(file.path, followLinks: false) ==
              FileSystemEntityType.file) {
        await file.tryDel();
      }
    }
  }
}
