import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:path/path.dart' as path;

sealed class DataSource {
  final String videoSource;
  final String? audioSource;

  DataSource({
    required this.videoSource,
    required this.audioSource,
  });
}

class NetworkSource extends DataSource {
  NetworkSource({
    required super.videoSource,
    required super.audioSource,
  });
}

class FileSource extends DataSource {
  final String dir;
  final bool isMp4;

  static final _invalidTag = RegExp(r'[<>:"/\\|?*\x00-\x1F\x7F]');
  static final _deviceTag = RegExp(
    r'^(con|prn|aux|nul|com[1-9¹²³]|lpt[1-9¹²³])$',
    caseSensitive: false,
  );

  /// A portable single directory name, including legacy internal dots.
  static bool isValidTypeTag(String? tag) {
    if (tag == null ||
        tag.isEmpty ||
        tag == '.' ||
        tag == '..' ||
        tag.endsWith('.') ||
        tag.endsWith(' ') ||
        _invalidTag.hasMatch(tag)) {
      return false;
    }
    final baseName = tag.split('.').first.trimRight();
    return !_deviceTag.hasMatch(baseName) &&
        path.basename(tag) == tag &&
        !path.isAbsolute(tag);
  }

  static FileSource fromEntry(BiliDownloadEntryInfo entry) {
    final dir = entry.entryDirPath;
    final typeTag = entry.typeTag;
    if (!isValidTypeTag(typeTag)) {
      throw const FormatException('Invalid download media path segment');
    }
    final isMp4 = entry.mediaType == 1;
    final videoSource = path.join(
      dir,
      typeTag!,
      isMp4 ? PathUtils.videoNameType1 : PathUtils.videoNameType2,
    );
    final audioSource = entry.audioOnly || isMp4 || !entry.hasDashAudio
        ? null
        : path.join(dir, typeTag, PathUtils.audioNameType2);
    final root = path.normalize(path.absolute(dir));
    if (!path.isWithin(root, path.normalize(path.absolute(videoSource))) ||
        (audioSource != null &&
            !path.isWithin(root, path.normalize(path.absolute(audioSource))))) {
      throw const FormatException(
        'Download media path escapes entry directory',
      );
    }
    return ._(
      dir: dir,
      isMp4: isMp4,
      videoSource: videoSource,
      audioSource: audioSource,
    );
  }

  FileSource._({
    required this.dir,
    required this.isMp4,
    required super.videoSource,
    required super.audioSource,
  });
}
