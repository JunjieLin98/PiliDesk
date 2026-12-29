import 'dart:async';
import 'dart:convert' show jsonDecode, jsonEncode;
import 'dart:io'
    show
        Directory,
        File,
        FileSystemEntity,
        FileSystemEntityType,
        FileSystemException,
        Platform;
import 'dart:typed_data';

import 'package:PiliPlus/grpc/dm.dart';
import 'package:PiliPlus/http/download.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/sponsor_block.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/video/play/url.dart' show Volume;
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/models_new/download/bili_download_media_file_info.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/episode.dart' as pgc;
import 'package:PiliPlus/models_new/pgc/pgc_info_model/result.dart';
import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/models_new/video/video_detail/episode.dart' as ugc;
import 'package:PiliPlus/models_new/video/video_detail/page.dart';
import 'package:PiliPlus/models_new/video/video_play_info/view_point.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/services/download/download_manager.dart';
import 'package:PiliPlus/services/download/download_subtitles.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/cache_manager.dart';
import 'package:PiliPlus/utils/danmaku_utils.dart';
import 'package:PiliPlus/utils/extension/file_ext.dart';
import 'package:PiliPlus/utils/extension/string_ext.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:dio/dio.dart' show CancelToken, Options;
import 'package:flutter/foundation.dart'
    show kDebugMode, debugPrint, VoidCallback;
import 'package:get/get.dart';
import 'package:path/path.dart' as path;
import 'package:synchronized/synchronized.dart';

final class _EntryOwner {
  _EntryOwner(this.entry);
  final BiliDownloadEntryInfo entry;
  bool _valid = true;
  AccountRoleScope? queuedScope;
  AccountRoleScope? transferScope;
  bool get valid => _valid && (transferScope?.current ?? true);
  set valid(bool value) => _valid = value;
  int playInfoRevision = 0;
}

// A retry is a new transfer, even for the same object, CID and path.
final class _Transfer {
  _Transfer(this.owner, this.scope) {
    owner.transferScope = scope;
  }
  final _EntryOwner owner;
  final AccountRoleScope scope;
  BiliDownloadEntryInfo get entry => owner.entry;
  bool get valid => !committed && owner.valid;
  final cancel = CancelToken();
  DownloadManager? video;
  DownloadManager? audio;
  bool committed = false;
  bool receivedHeaders = false;
  bool receivedAudioHeaders = false;
}

// ref https://github.com/10miaomiao/bilimiao2/blob/master/bilimiao-download/src/main/java/cn/a10miaomiao/bilimiao/download/DownloadService.kt

class DownloadService extends GetxService {
  static const _entryFile = 'entry.json';
  static const _indexFile = 'index.json';
  static const _maxDanmakuConcurrency = 4;

  final _downloadLock = Lock();
  final _entryJsonLock = Lock();

  final flagNotifier = SetNotifier();
  final waitDownloadQueue = RxList<BiliDownloadEntryInfo>();
  final downloadList = <BiliDownloadEntryInfo>[];

  final curDownload = Rxn<BiliDownloadEntryInfo>();
  int? get curCid => curDownload.value?.cid;
  bool isCurrent(BiliDownloadEntryInfo entry) =>
      identical(curDownload.value, entry);

  // Lock order is lifecycle -> files. Network preparation never holds either
  // lock. Callbacks capture their transfer instead of looking up the latest CID.
  final _owners = Expando<_EntryOwner>();
  _Transfer? _active;
  bool _closing = false;
  StreamSubscription<AccountType>? _accountChanges;

  void _watchAccountChanges() {
    _accountChanges ??= Accounts.roleChanges.listen((role) {
      if (_closing || role != AccountType.video) return;
      final run = _active;
      if (run != null &&
          !run.committed &&
          !run.scope.current &&
          !run.cancel.isCancelled) {
        // Signal both media streams now, even if a directory scan holds the
        // lifecycle lock. _retire joins these same tasks before saving progress.
        run.cancel.cancel();
        unawaited(run.video?.cancel(isDelete: false));
        unawaited(run.audio?.cancel(isDelete: false));
      }
      unawaited(
        _downloadLock.synchronized(() async {
          if (_closing) return;
          if (_active case final active?
              when !active.committed && !active.scope.current) {
            await _stopActive(deleting: false);
          }
          var changed = false;
          for (final entry in waitDownloadQueue) {
            if (entry.status == .wait &&
                _owner(entry).queuedScope?.current != true) {
              _owner(entry).queuedScope = null;
              entry.status = .pause;
              changed = true;
            }
          }
          if (changed) waitDownloadQueue.refresh();
        }),
      );
    });
  }

  _EntryOwner _owner(BiliDownloadEntryInfo entry) =>
      _owners[entry] ??= _EntryOwner(entry);

  void _revoke(BiliDownloadEntryInfo entry, {bool removed = false}) {
    _owner(entry).valid = false;
    if (!removed) _owners[entry] = null;
  }

  void _status(BiliDownloadEntryInfo entry, DownloadStatus status) {
    entry.status = status;
    if (isCurrent(entry)) curDownload.refresh();
  }

  late Future<void> waitForInitialization;

  var cachePlayInfo = Pref.cachePlayInfo;
  void toggleCachePlayInfo() {
    cachePlayInfo = !cachePlayInfo;
    GStorage.setting.put(SettingBoxKey.cachePlayInfo, cachePlayInfo);
  }

  static DownloadService? _started;
  Future<void>? _shutdown;
  _Transfer? _pendingPause;

  // Do not instantiate the lazy service (or scan the disk) on first exit.
  static Future<void> shutdownIfStarted() async {
    await _started?.shutdown();
  }

  @override
  void onInit() {
    super.onInit();
    _started = this;
    initDownloadList();
  }

  @override
  void onClose() {
    // GetX's synchronous hook cannot be awaited. The Windows close barrier
    // awaits shutdown() itself and surfaces any failure to the user.
    unawaited(shutdown().catchError((Object _) {}));
    super.onClose();
  }

  Future<void> shutdown() {
    _closing = true;
    unawaited(_accountChanges?.cancel());
    _accountChanges = null;
    return _shutdown ??= _downloadLock.synchronized(() async {
      try {
        if (_active case final run?) {
          _pendingPause = run;
          await _retire(run, deleting: false);
        }
        if (_pendingPause case final run?) {
          if (!await _savePaused(run)) {
            throw const FileSystemException('Could not save paused download');
          }
          _pendingPause = null;
        }
        for (final entry in downloadList.followedBy(waitDownloadQueue)) {
          _revoke(entry, removed: true);
        }
        await _entryJsonLock.synchronized(() {});
        flagNotifier.clear();
        curDownload.value = null;
        if (identical(_started, this)) _started = null;
      } catch (_) {
        _shutdown = null;
        rethrow;
      }
    });
  }

  void initDownloadList() {
    if (_closing) return;
    // Read the published root when our turn begins. A prior switch may still
    // be validating another directory when a refresh is requested.
    waitForInitialization = _downloadLock.synchronized(() async {
      if (!_closing) await _readDownloadList(downloadPath);
    });
  }

  /// A null selection resets the desktop preference to its default.
  Future<bool> switchDownloadPath(String? selected) {
    final result = _downloadLock.synchronized<bool>(() {
      if (_closing) return false;
      final root = selected ?? defDownloadPath;
      if (!path.isAbsolute(root)) return false;
      return _readDownloadList(
        path.normalize(root),
        switching: true,
        reset: selected == null,
      );
    });
    waitForInitialization = result.then<void>((_) {});
    return result;
  }

  static Future<void> _probeDirectory(Directory dir) async {
    // Test the operations we rely on without touching existing media.
    final temp = await dir.createTemp('.pilidesk-check-');
    final probe = File(path.join(temp.path, 'probe'));
    try {
      await probe.writeAsString('PiliDesk', flush: true);
      if (await probe.readAsString() != 'PiliDesk') {
        throw const FileSystemException('Download directory probe failed');
      }
    } finally {
      if (probe.existsSync()) await probe.delete();
      await temp.delete();
    }
  }

  Future<bool> _readDownloadList(
    String root, {
    bool switching = false,
    bool reset = false,
  }) async {
    final completed = <BiliDownloadEntryInfo>[];
    final queued = <BiliDownloadEntryInfo>[];
    final dir = Directory(root);
    try {
      if (!dir.existsSync()) await dir.create(recursive: true);
      if (switching) {
        await _probeDirectory(dir);
        if (path.equals(root, downloadPath)) {
          if (reset) await GStorage.setting.delete(SettingBoxKey.downloadPath);
          return true;
        }
      } else if (_active != null && !await _stopActive(deleting: false)) {
        return false;
      }
      await for (final page in dir.list(followLinks: false)) {
        if (page is! Directory) continue;
        await for (final child in page.list(followLinks: false)) {
          if (child is! Directory) continue;
          try {
            final record = await readEntryMetadata(child.path);
            if (record == null) continue;
            final item = BiliDownloadEntryInfo.fromJson(record, child.path)
              ..pageDirPath = page.path
              ..entryDirPath = child.path;
            if (item.pageData == null && item.source == null) continue;
            if (item.isCompleted && _hasMedia(item)) {
              completed.add(item..status = .completed);
            } else {
              // Leave an incomplete or damaged record available for retry.
              // Scanning a user-selected folder must never rewrite its files.
              item.status = item.isCompleted
                  ? DownloadStatus.failDownload
                  : DownloadStatus.pause;
              queued.add(item..isCompleted = false);
            }
          } catch (e) {
            if (switching && e is FileSystemException) rethrow;
            // A bad record must not hide other downloads.
            if (kDebugMode) {
              debugPrint('Invalid download record: ${e.runtimeType}');
            }
          }
        }
      }
      if (_closing) return false;
      if (switching) {
        // Invalid destinations must not even interrupt the old streams. Once
        // validated, require a durable pause before committing the preference.
        if (_active != null) {
          if (!await _stopActive(deleting: false)) return false;
          // An external drive may disappear while Windows holds the old
          // record open. Never recreate the target during this final check.
          await _probeDirectory(dir);
        }
        if (_closing || !dir.existsSync()) return false;
        if (reset) {
          await GStorage.setting.delete(SettingBoxKey.downloadPath);
        } else {
          await GStorage.setting.put(SettingBoxKey.downloadPath, root);
        }
        downloadPath = root;
      }
    } catch (error) {
      // Hive rolls back failed writes. Keep the previous published snapshot
      // and any paused entry available for retry.
      if (kDebugMode) {
        debugPrint('Cannot load download directory: ${error.runtimeType}');
      }
      return false;
    }
    for (final entry in downloadList.followedBy(waitDownloadQueue)) {
      _revoke(entry, removed: true);
    }
    curDownload.value = null;
    completed.sort((a, b) => b.timeUpdateStamp.compareTo(a.timeUpdateStamp));
    downloadList
      ..clear()
      ..addAll(completed);
    waitDownloadQueue.assignAll(queued);
    flagNotifier.refresh();
    return true;
  }

  bool _hasMedia(BiliDownloadEntryInfo entry) {
    if (!FileSource.isValidTypeTag(entry.typeTag)) return false;
    final source = FileSource.fromEntry(entry);
    final video = File(source.videoSource);
    if (!video.existsSync()) return false;
    final primary = video.lengthSync();
    if (primary == 0) return false;
    var secondary = 0;
    if (source.audioSource case final audio?) {
      final file = File(audio);
      if (!file.existsSync()) return false;
      secondary = file.lengthSync();
      if (secondary == 0 ||
          (entry.audioTotalBytes > 0 && secondary != entry.audioTotalBytes)) {
        return false;
      }
    }
    // Older imports may record either the primary or the combined size.
    if (entry.totalBytes > 0 &&
        entry.totalBytes != primary &&
        (entry.audioTotalBytes > 0 ||
            entry.totalBytes != primary + secondary)) {
      return false;
    }
    entry
      ..totalBytes = primary
      ..downloadedBytes = primary
      ..audioTotalBytes = secondary
      ..audioDownloadedBytes = secondary;
    return true;
  }

  Future<bool> downloadVideo({
    required Part page,
    VideoDetailData? videoDetail,
    ugc.EpisodeItem? videoArc,
    required VideoQuality videoQuality,
    required AudioQuality audioQuality,
    SeasonInfo? seasonInfo,
    required bool audioOnly,
  }) async {
    final cid = page.cid!;
    if (downloadList.indexWhere((e) => e.cid == cid) != -1) {
      return false;
    }
    if (waitDownloadQueue.indexWhere((e) => e.cid == cid) != -1) {
      return false;
    }
    final pageData = PageInfo(
      cid: cid,
      page: page.page!,
      from: page.from,
      part: page.part,
      vid: page.vid,
      hasAlias: false,
      tid: 0,
      width: 0,
      height: 0,
      rotate: 0,
      downloadTitle: '视频已缓存完成',
      downloadSubtitle: videoDetail?.title ?? videoArc!.title,
    );
    final currentTime = DateTime.now().millisecondsSinceEpoch;
    final entry = BiliDownloadEntryInfo(
      mediaType: 2,
      hasDashAudio: false,
      audioOnly: audioOnly,
      isCompleted: false,
      totalBytes: 0,
      downloadedBytes: 0,
      title: videoDetail?.title ?? videoArc!.title!,
      typeTag: videoQuality.code.toString(),
      cover: (videoDetail?.pic ?? videoArc!.cover!).http2https,
      preferedVideoQuality: videoQuality.code,
      preferedAudioQuality: audioQuality.code,
      qualityPithyDescription: videoQuality.desc,
      audioQualityPithyDescription: audioQuality.desc,
      guessedTotalBytes: 0,
      totalTimeMilli: (page.duration ?? 0) * 1000,
      danmakuCount:
          videoDetail?.stat?.danmaku ?? videoArc?.arc?.stat?.danmaku ?? 0,
      timeUpdateStamp: currentTime,
      timeCreateStamp: currentTime,
      canPlayInAdvance: true,
      interruptTransformTempFile: false,
      avid: videoDetail?.aid ?? videoArc!.aid!,
      spid: 0,
      seasonId: null,
      ep: null,
      source: null,
      bvid: videoDetail?.bvid ?? videoArc!.bvid!,
      ownerId: videoDetail?.owner?.mid ?? videoArc?.arc?.author?.mid,
      ownerName: videoDetail?.owner?.name ?? videoArc?.arc?.author?.name,
      pageData: pageData,
      seasonInfo: seasonInfo,
    );
    return _createDownload(entry);
  }

  Future<bool> downloadBangumi({
    required int index,
    required PgcInfoModel pgcItem,
    required pgc.EpisodeItem episode,
    required VideoQuality quality,
    required AudioQuality audioQuality,
    required bool audioOnly,
  }) async {
    final cid = episode.cid!;
    if (downloadList.indexWhere((e) => e.cid == cid) != -1) {
      return false;
    }
    if (waitDownloadQueue.indexWhere((e) => e.cid == cid) != -1) {
      return false;
    }
    final currentTime = DateTime.now().millisecondsSinceEpoch;
    final source = SourceInfo(
      avId: episode.aid!,
      cid: cid,
    );
    final ep = EpInfo(
      avId: source.avId,
      page: index,
      danmaku: source.cid,
      cover: episode.cover!,
      episodeId: episode.id!,
      index: episode.title!,
      indexTitle: episode.longTitle ?? '',
      showTitle: episode.showTitle,
      from: episode.from ?? 'bangumi',
      seasonType: pgcItem.type ?? (episode.from == 'pugv' ? -1 : 0),
      width: 0,
      height: 0,
      rotate: 0,
      link: episode.link ?? '',
      bvid: episode.bvid ?? IdUtils.av2bv(source.avId),
      sortIndex: index,
    );
    final entry = BiliDownloadEntryInfo(
      mediaType: 2,
      hasDashAudio: false,
      audioOnly: audioOnly,
      isCompleted: false,
      totalBytes: 0,
      downloadedBytes: 0,
      title: pgcItem.seasonTitle ?? pgcItem.title ?? '',
      typeTag: quality.code.toString(),
      cover: episode.cover!,
      preferedVideoQuality: quality.code,
      preferedAudioQuality: audioQuality.code,
      qualityPithyDescription: quality.desc,
      audioQualityPithyDescription: audioQuality.desc,
      guessedTotalBytes: 0,
      totalTimeMilli:
          (episode.duration ?? 0) *
          (episode.from == 'pugv' ? 1000 : 1), // pgc millisec,, pugv sec
      danmakuCount: pgcItem.stat?.danmaku ?? 0,
      timeUpdateStamp: currentTime,
      timeCreateStamp: currentTime,
      canPlayInAdvance: true,
      interruptTransformTempFile: false,
      spid: 0,
      seasonId: pgcItem.seasonId!.toString(),
      bvid: episode.bvid ?? IdUtils.av2bv(source.avId),
      avid: source.avId,
      ep: ep,
      source: source,
      ownerId: pgcItem.upInfo?.mid,
      ownerName: pgcItem.upInfo?.uname,
      pageData: null,
    );
    return _createDownload(entry);
  }

  Future<bool> _createDownload(BiliDownloadEntryInfo entry) async {
    if (_closing) return false;
    final root = downloadPath;
    final scope = AccountRoleScope(AccountType.video);
    _watchAccountChanges();
    try {
      return await _downloadLock.synchronized(() async {
        // The public request may have raced another click or a directory scan.
        if (_closing ||
            !path.equals(root, downloadPath) ||
            downloadList
                .followedBy(waitDownloadQueue)
                .any((e) => e.cid == entry.cid)) {
          return false;
        }
        final entryDir = await _getDownloadEntryDir(entry);
        final file = File(path.join(entryDir.path, _entryFile));
        if (file.existsSync()) return false;
        entry
          ..pageDirPath = entryDir.parent.path
          ..entryDirPath = entryDir.path;
        await _updateBiliDownloadEntryJson(entry, creating: true);
        if (_closing) return false;
        if (scope.current) {
          _owner(entry).queuedScope = scope;
        } else {
          entry.status = .pause;
        }
        waitDownloadQueue.add(entry);
        if (_active == null) nextDownload();
        return true;
      });
    } on FileSystemException catch (error) {
      if (kDebugMode) {
        debugPrint('Cannot create download: ${error.osError?.errorCode}');
      }
      return false;
    }
  }

  Future<Directory> _getDownloadEntryDir(BiliDownloadEntryInfo entry) async {
    late final String dirName;
    late final String pageDirName;
    if (entry.ep case final ep?) {
      dirName = 's_${entry.seasonId}';
      pageDirName = ep.episodeId.toString();
    } else if (entry.pageData case final page?) {
      dirName = entry.avid.toString();
      pageDirName = 'c_${page.cid}';
    }
    final pageDir = Directory(
      path.join(await _getDownloadPath(), dirName, pageDirName),
    );
    if (!pageDir.existsSync()) {
      await pageDir.create(recursive: true);
    }
    return pageDir;
  }

  static Future<String> _getDownloadPath() async {
    final dir = Directory(downloadPath);
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return dir.path;
  }

  Future<void> queueDownload(BiliDownloadEntryInfo entry) => _queue(entry);

  Future<void> _queue(
    BiliDownloadEntryInfo entry, {
    bool automatic = false,
  }) async {
    if (_closing) return;
    _watchAccountChanges();
    final scope = automatic
        ? _owner(entry).queuedScope
        : AccountRoleScope(AccountType.video);
    final run = await _downloadLock.synchronized(() async {
      if (_closing ||
          entry.isCompleted ||
          !_owner(entry).valid ||
          identical(_active?.entry, entry)) {
        return null;
      }
      if (automatic &&
          (_active != null ||
              entry.status != .wait ||
              !waitDownloadQueue.any((e) => identical(e, entry)))) {
        return null;
      }
      if (downloadList
          .followedBy(waitDownloadQueue)
          .any(
            (other) =>
                !identical(other, entry) &&
                path.equals(other.entryDirPath, entry.entryDirPath),
          )) {
        return null;
      }

      if (scope == null || !scope.current) {
        _owner(entry).queuedScope = null;
        _status(entry, DownloadStatus.pause);
        waitDownloadQueue.refresh();
        if (automatic) nextDownload();
        return null;
      }
      if (_active != null) await _stopActive(deleting: false);
      if (_closing) return null;
      if (!scope.current) {
        _owner(entry).queuedScope = null;
        _status(entry, DownloadStatus.pause);
        waitDownloadQueue.refresh();
        if (automatic) nextDownload();
        return null;
      }
      _revoke(entry);
      final next = _Transfer(_owner(entry), scope);
      _active = next;
      // Rx compares entries by CID. Replacing an object must also notify
      // when two distinct local records happen to have the same CID.
      if (!isCurrent(entry)) curDownload.value = null;
      entry.status = .getPlayUrl;
      curDownload.value = entry;
      curDownload.refresh();
      waitDownloadQueue.refresh();
      return next;
    });
    if (run != null && run.valid) {
      // Some auxiliary providers cannot cancel their response. A retired run
      // never owns another write, even if such a request finishes much later.
      await Future.any<void>([
        _startDownload(run),
        run.cancel.whenCancel.then<void>((_) {}),
      ]);
    }
  }

  Future<bool> downloadDanmaku({
    required BiliDownloadEntryInfo entry,
    bool isUpdate = false,
  }) async {
    final owner = _owner(entry);
    if (!owner.valid) return false;
    final cid = entry.pageData?.cid ?? entry.source?.cid;
    if (cid == null) return false;
    final danmakuFile = File(
      path.join(entry.entryDirPath, PathUtils.danmakuName),
    );
    if (isUpdate || !danmakuFile.existsSync()) {
      final scope = AccountRoleScope(AccountType.main);
      bool current() => owner.valid && scope.current;
      final cancel = CancelToken();
      final changes = Accounts.roleChanges.listen((_) {
        if (!current() && !cancel.isCancelled) cancel.cancel();
      });
      try {
        if (!current()) return false;
        if (!isUpdate) {
          _status(entry, DownloadStatus.getDanmaku);
        }
        final seg = (entry.totalTimeMilli / DmUtils.segLength).ceil();
        if (seg <= 0) {
          throw StateError('Invalid danmaku segment count: $seg');
        }

        final danmaku = (await DmGrpc.dmSegMobile(
          cid: cid,
          segmentIndex: 1,
          accountScope: scope,
          cancelToken: cancel,
        )).data;
        for (var start = 2; start <= seg; start += _maxDanmakuConcurrency) {
          if (!current()) return false;
          final end = start + _maxDanmakuConcurrency - 1;
          final responses = await Future.wait([
            for (var index = start; index <= seg && index <= end; index++)
              DmGrpc.dmSegMobile(
                cid: cid,
                segmentIndex: index,
                accountScope: scope,
                cancelToken: cancel,
              ),
          ]);
          for (final response in responses) {
            danmaku.elems.addAll(response.data.elems);
          }
          responses.clear();
        }
        if (!current()) return false;
        return await _saveAuxiliary(
          owner,
          danmakuFile,
          danmaku.writeToBuffer(),
          current: current,
        );
      } catch (e) {
        if (current() && kDebugMode) {
          debugPrint('Danmaku unavailable: ${e.runtimeType}');
        }
        return false;
      } finally {
        await changes.cancel();
      }
    }
    return true;
  }

  Future<bool> _downloadCover(_Transfer run) async {
    final entry = run.entry;
    final target = File(path.join(entry.entryDirPath, PathUtils.coverName));
    if (target.existsSync()) return true;
    try {
      final cached = (await CacheManager.manager.getFileFromCache(entry.cover))
          ?.file;
      if (!run.valid) return false;
      final bytes = cached != null
          ? await cached.readAsBytes()
          : (await Request.dio.get<Uint8List>(
              entry.cover,
              cancelToken: run.cancel,
              options: Options(
                responseType: .bytes,
                extra: {'account': const NoAccount()},
              ),
            )).data;
      return bytes != null &&
          await _saveAuxiliary(
            run.owner,
            target,
            bytes,
            current: () => run.valid,
          );
    } catch (_) {
      return false;
    }
  }

  // Commit only locally produced bytes under the file lock. Never let a late
  // network callback create a missing entry directory or write into its retry.
  Future<bool> _saveAuxiliary(
    _EntryOwner owner,
    File target,
    List<int> bytes, {
    bool Function()? current,
  }) {
    return _entryJsonLock.synchronized(() async {
      bool valid() => owner.valid && (current?.call() ?? true);
      if (!valid()) return false;
      await _checkRecord(owner.entry);
      if (!valid()) return false;
      if (!target.parent.existsSync()) await target.parent.create();
      if (!valid()) return false;
      final staging = await target.parent.createTemp('.pilidesk-auxiliary-');
      try {
        final pending = File(path.join(staging.path, 'data'));
        await pending.writeAsBytes(bytes, flush: true);
        await _checkRecord(owner.entry);
        if (!valid()) return false;
        pending.renameSync(target.path);
        return true;
      } finally {
        await staging.tryDel(recursive: true);
      }
    });
  }

  // Do not publish refreshed data until the record has been replaced.
  // Each writer merges its own fields with the latest committed entry.
  Future<bool> _saveMetadata(
    _EntryOwner owner, {
    List<SegmentItemModel>? segments,
    Volume? volume,
    DownloadSubtitles? captions,
    bool Function()? current,
    List<ViewPoint>? viewPoints,
    SeasonInfo? seasonInfo,
  }) async {
    if (!owner.valid) return false;
    final updates = <String, dynamic>{
      'segments': ?segments,
      'volume': ?volume,
      'subtitles': ?captions?.local,
      'view_points': ?viewPoints,
      'season_info': ?seasonInfo,
    };
    if (updates.isEmpty) return owner.valid && (current?.call() ?? true);
    final entry = owner.entry;
    var committed = false;
    try {
      await _updateBiliDownloadEntryJson(
        entry,
        updates: updates,
        captions: captions,
        current: current,
        onCommit: () {
          committed = true;
          if (segments != null) entry.segments = segments;
          if (volume != null) entry.volume = volume;
          if (captions != null) entry.subtitles = captions.local;
          if (viewPoints != null) entry.viewPoints = viewPoints;
          if (seasonInfo != null) entry.seasonInfo = seasonInfo;
        },
      );
      return committed;
    } on FileSystemException {
      return false;
    }
  }

  Future<bool> updateSegments(BiliDownloadEntryInfo entry) {
    if (entry.pageData != null) {
      return updateUgcSegments(entry);
    } else {
      return updatePgcSegmentsAndVolume(entry);
    }
  }

  Future<bool> updateUgcSegments(BiliDownloadEntryInfo entry) async {
    final owner = _owner(entry);
    if (!owner.valid) return false;
    final res = await SponsorBlock.getSkipSegments(
      bvid: entry.bvid,
      cid: entry.pageData!.cid,
    );
    if (!owner.valid) return false;
    if (res case Success(:final response)) {
      return response.isEmpty || await _saveMetadata(owner, segments: response);
    }
    return false;
  }

  Future<bool> updatePgcSegmentsAndVolume(BiliDownloadEntryInfo entry) async {
    final owner = _owner(entry);
    final scope = AccountRoleScope(AccountType.video);
    bool current() => owner.valid && scope.current;
    if (!current()) return false;
    final ep = entry.ep;
    if (ep == null) return false;
    final res = await VideoHttp.videoUrl(
      avid: entry.avid,
      bvid: entry.bvid,
      cid: entry.cid,
      seasonId: entry.seasonId,
      epid: ep.episodeId,
      qn: entry.preferedVideoQuality,
      tryLook: false,
      videoType: switch (ep.from) {
        'pugv' => .pugv,
        _ => .pgc,
      },
      voiceBalance: true,
      accountScope: scope,
    );
    if (!current()) return false;
    if (res case Success(:final response)) {
      final clips = response.clipInfoList;
      return _saveMetadata(
        owner,
        segments: clips?.isNotEmpty == true ? clips : null,
        volume: response.volume,
        current: current,
      );
    }
    return false;
  }

  Future<bool> updatePlayInfo(BiliDownloadEntryInfo entry) async {
    if (_closing) return false;
    final owner = _owner(entry);
    if (!owner.valid) return false;
    final revision = ++owner.playInfoRevision;
    final scope = AccountRoleScope(AccountType.main);
    bool current() =>
        !_closing &&
        owner.valid &&
        scope.current &&
        revision == owner.playInfoRevision;
    final cancel = CancelToken();
    final changes = Accounts.roleChanges.listen((_) {
      if (!current() && !cancel.isCancelled) cancel.cancel();
    });
    try {
      final pageData = entry.pageData;
      if (pageData == null) return true;
      final res = await VideoHttp.playInfo(
        bvid: entry.bvid,
        cid: pageData.cid,
        accountScope: scope,
        cancelToken: cancel,
      );
      if (!current()) return false;
      if (res case Success(:final response)) {
        final subtitles =
            response.subtitle?.subtitles ??
            (!scope.account.isLogin
                ? DmGrpc.dmViewToSubtitle(
                    (await DmGrpc.dmView(
                      entry.avid,
                      pageData.cid,
                      accountScope: scope,
                      cancelToken: cancel,
                    )).dataOrNull,
                  )
                : null);
        if (!current()) return false;
        DownloadSubtitles? captions;
        if (subtitles != null && subtitles.isNotEmpty) {
          captions = await DownloadSubtitles.fetch(
            subtitles,
            entry.entryDirPath,
            current,
            cancelToken: cancel,
          );
          if (captions == null || !current()) return false;
        }
        final points = response.viewPoints;
        return await _saveMetadata(
          owner,
          captions: captions,
          current: current,
          viewPoints: points?.isNotEmpty == true ? points : null,
        );
      }
      return false;
    } catch (error) {
      if (current() && kDebugMode) {
        debugPrint('Play info unavailable: ${error.runtimeType}');
      }
      return false;
    } finally {
      await changes.cancel();
    }
  }

  Future<bool> updateVolume(BiliDownloadEntryInfo entry) {
    if (entry.pageData != null) {
      return updateUgcVolume(entry);
    } else {
      return updatePgcSegmentsAndVolume(entry);
    }
  }

  Future<bool> updateUgcVolume(BiliDownloadEntryInfo entry) async {
    final owner = _owner(entry);
    final scope = AccountRoleScope(AccountType.video);
    bool current() => owner.valid && scope.current;
    if (!current()) return false;
    assert(entry.ep == null);
    final res = await VideoHttp.videoUrl(
      avid: entry.avid,
      bvid: entry.bvid,
      cid: entry.cid,
      qn: entry.preferedVideoQuality,
      tryLook: false,
      videoType: .ugc,
      voiceBalance: true,
      accountScope: scope,
    );
    if (!current()) return false;
    if (res case Success(:final response)) {
      return _saveMetadata(owner, volume: response.volume, current: current);
    }
    return false;
  }

  Future<bool> updateSeasonInfo(
    BiliDownloadEntryInfo entry, {
    bool refresh = false,
  }) {
    if (entry.pageData != null) {
      return updateUgcSeasonInfo(entry, refresh: refresh);
    } else {
      return Future.syncValue(true);
    }
  }

  void refreshIfUpdated(bool isSuccess) {
    if (isSuccess) flagNotifier.refresh();
  }

  Future<bool> updateUgcSeasonInfo(
    BiliDownloadEntryInfo entry, {
    bool refresh = false,
  }) async {
    assert(entry.ep == null);
    final owner = _owner(entry);
    final scope = AccountRoleScope(AccountType.heartbeat);
    bool current() => owner.valid && scope.current;
    if (!current()) return false;
    try {
      final bvid = entry.bvid;
      final res = await VideoHttp.videoIntro(bvid: bvid, accountScope: scope);
      if (!current()) return false;
      if (res case Success(:final response)) {
        if (response.hasSeason) {
          int indexInSeason = 0;
          for (final section in response.ugcSeason!.sections!) {
            for (final episode in section.episodes!) {
              if (episode.bvid == bvid) {
                final saved = await _saveMetadata(
                  owner,
                  seasonInfo: response.seasonInfo(indexInSeason),
                  current: current,
                );
                if (saved && refresh) flagNotifier.refresh();
                return saved;
              }
              indexInSeason++;
            }
          }
        }
        return true;
      }
    } catch (_) {
      if (kDebugMode) rethrow;
    }
    return false;
  }

  // The local index is descriptive only. A retry always obtains fresh signed
  // URLs. Keeping them out of index.json also keeps transport credentials local
  // to the request that needs them.
  static Map<String, dynamic> _offlineIndex(BiliDownloadMediaInfo media) {
    final index = media.toJson();
    for (final key in ['video', 'audio', 'segment_list']) {
      if (index[key] case final List streams) {
        for (final stream in streams.cast<Map<String, dynamic>>()) {
          if (stream.containsKey('base_url')) stream['base_url'] = '';
          if (stream.containsKey('url')) stream['url'] = '';
          stream.remove('backup_url');
        }
      }
    }
    return index;
  }

  // Equal CIDs or quality labels alone are insufficient. Bind each receipt
  // to the logical track and its selected encoding as well as the resource.
  static String _trackKey(
    BiliDownloadEntryInfo entry,
    BiliDownloadMediaInfo media, {
    required bool secondary,
  }) {
    final Object format;
    switch (media) {
      case Type2():
        final file = secondary ? media.audio!.first : media.video.first;
        format = file.toJson()
          ..remove('base_url')
          ..remove('backup_url');
      case Type1():
        final segment = media.segmentList.single;
        format = [media.format, media.quality, segment.order, segment.bytes];
      case None():
        throw DownloadStatus.failPlayUrl;
    }
    return jsonEncode([
      entry.avid,
      entry.bvid,
      entry.cid,
      entry.mediaType,
      entry.audioOnly || secondary ? 'audio' : 'video',
      format,
    ]);
  }

  Future<void> _startDownload(_Transfer run) async {
    final entry = run.entry;
    try {
      if (!entry.audioOnly && !await downloadDanmaku(entry: entry)) {
        if (run.valid) await _fail(run, DownloadStatus.failDanmaku);
        return;
      }
      if (!run.valid) return;
      if (entry.pageData != null && Pref.enableSponsorBlock) {
        unawaited(_refreshSegments(entry));
      }
      _status(entry, DownloadStatus.getPlayUrl);
      final qaBefore = entry.preferedVideoQuality;
      final media = await DownloadHttp.getVideoUrl(
        entry: entry,
        ep: entry.ep,
        source: entry.source,
        pageData: entry.pageData,
        cancelToken: run.cancel,
        accountScope: run.scope,
      );
      if (!run.valid) return;
      if (qaBefore != entry.preferedVideoQuality) waitDownloadQueue.refresh();
      if (!FileSource.isValidTypeTag(entry.typeTag)) {
        throw const FormatException('Invalid download media path segment');
      }
      final dir = Directory(path.join(entry.entryDirPath, entry.typeTag));
      await _entryJsonLock.synchronized(() async {
        if (!run.valid) return;
        await _checkRecord(entry);
        if (!run.valid) return;
        if (!dir.existsSync()) await dir.create();
        if (!run.valid) return;
        final index = File(path.join(dir.path, _indexFile));
        await index.writeAsString(
          jsonEncode(_offlineIndex(media)),
          flush: true,
        );
      });
      if (!run.valid) return;
      await Future.wait([
        _downloadCover(run),
        if (cachePlayInfo) updatePlayInfo(entry),
      ]);
      if (!run.valid) return;

      final String url;
      final String name;
      String? audio;
      switch (media) {
        case None():
          throw DownloadStatus.failPlayUrl;
        case Type1():
          url = media.segmentList.single.url;
          name = PathUtils.videoNameType1;
        case Type2():
          final first = media.video.first;
          url = first.baseUrl;
          name = PathUtils.videoNameType2;
          audio = media.audio?.firstOrNull?.baseUrl;
          entry.pageData
            ?..width = first.width
            ..height = first.height;
          entry.ep
            ?..width = first.width
            ..height = first.height;
      }
      // Losing the record during cover or subtitle IO also loses permission
      // to write media. A failed preparation must not start either stream.
      await _updateBiliDownloadEntryJson(entry, current: () => run.valid);
      if (!run.valid) return;
      _status(entry, DownloadStatus.downloading);
      if (!run.valid) return;
      Future<void> checkTarget() => _entryJsonLock.synchronized(() async {
        if (!run.valid) throw DownloadStatus.pause;
        await _checkRecord(entry);
      });

      run.video = DownloadManager(
        beforeWrite: checkTarget,
        trackKey: _trackKey(entry, media, secondary: false),
        expectedLength: media is Type1 && media.segmentList.single.bytes > 0
            ? media.segmentList.single.bytes
            : null,
        url: url,
        path: path.join(dir.path, name),
        onReceiveProgress: (received, total) =>
            _onReceive(run, received, total),
        onDone: ([error]) => _onDone(run, error, audio: false),
      );
      if (audio != null) {
        run.audio = DownloadManager(
          beforeWrite: checkTarget,
          trackKey: _trackKey(entry, media, secondary: true),
          url: audio,
          path: path.join(dir.path, PathUtils.audioNameType2),
          onReceiveProgress: (received, total) =>
              _onReceive(run, received, total, audio: true),
          onDone: ([error]) => _onDone(run, error, audio: true),
        );
      }
    } catch (error) {
      if (!run.valid) return;
      await _fail(
        run,
        switch (error) {
          DownloadStatus() => error,
          FileSystemException() => DownloadStatus.failDownload,
          _ => DownloadStatus.failPlayUrl,
        },
      );
      if (kDebugMode) {
        debugPrint('Download preparation failed: ${error.runtimeType}');
      }
    }
  }

  Future<void> _refreshSegments(BiliDownloadEntryInfo entry) async {
    try {
      await updateUgcSegments(entry);
    } catch (error) {
      if (kDebugMode) {
        debugPrint('Download segments unavailable: ${error.runtimeType}');
      }
    }
  }

  /// Read a coherent persisted entry, sharing the writer lock in this service.
  Future<Map<String, dynamic>?> readEntryMetadata(String entryDirPath) {
    final file = File(path.join(entryDirPath, _entryFile));
    return _entryJsonLock.synchronized(() async {
      if (!file.existsSync()) return null;
      return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    });
  }

  // Validate identity as well as path. A stale row must never replace a
  // different entry when the download directory is reused outside the app.
  Future<void> _checkRecord(BiliDownloadEntryInfo entry) async {
    final directory = entry.entryDirPath;
    final target = path.join(directory, _entryFile);
    if (FileSystemEntity.typeSync(directory, followLinks: false) ==
            FileSystemEntityType.directory &&
        FileSystemEntity.typeSync(target, followLinks: false) ==
            FileSystemEntityType.file) {
      try {
        final data = jsonDecode(await File(target).readAsString());
        if (data is Map &&
            data['avid'] == entry.avid &&
            data['bvid'] == entry.bvid &&
            data['time_create_stamp'] == entry.timeCreateStamp &&
            (data['source'] ?? data['page_data']) is Map &&
            (data['source'] ?? data['page_data'])['cid'] == entry.cid) {
          return;
        }
      } on FormatException {
        // Invalid records are never replaced implicitly or recursively deleted.
      }
    }
    throw const FileSystemException('The download record changed');
  }

  // Only local IO holds this lock. Callers changing lifecycle state already
  // hold _downloadLock; background work never acquires those locks in reverse.
  Future<void> _updateBiliDownloadEntryJson(
    BiliDownloadEntryInfo entry, {
    bool creating = false,
    Map<String, dynamic>? updates,
    DownloadSubtitles? captions,
    bool Function()? current,
    VoidCallback? beforeCommit,
    FutureOr<void> Function()? onCommit,
  }) {
    final owner = _owner(entry);
    final target = File(path.join(entry.entryDirPath, _entryFile));
    return _entryJsonLock.synchronized(() async {
      bool valid() => owner.valid && (current?.call() ?? true);
      if (!valid()) return;
      if (captions != null) await _checkRecord(entry);
      if (!valid()) return;
      final staging = await target.parent.createTemp('.pilidesk-entry-');
      var committed = false;
      try {
        if (captions != null) await captions.install(staging);
        final pending = File(path.join(staging.path, _entryFile));
        final snapshot = entry.toJson();
        if (updates != null) snapshot.addAll(updates);
        await pending.writeAsString(jsonEncode(snapshot), flush: true);
        // Windows readers can temporarily prevent replacement. Preserve the
        // last complete snapshot and never delete it to get around a lock.
        final deadline = Stopwatch()..start();
        var delayMillis = 10;
        while (valid()) {
          try {
            if (creating) {
              if (target.existsSync()) {
                throw const FileSystemException('Download already exists');
              }
            } else {
              await _checkRecord(entry);
            }
            if (!valid()) return;
            beforeCommit?.call();
            // Synchronous atomic rename is the publication boundary; no
            // account-role event can interleave between validation and rename.
            pending.renameSync(target.path);
            committed = true;
            break;
          } on FileSystemException catch (error) {
            final code = error.osError?.errorCode;
            if (!Platform.isWindows ||
                (code != 5 && code != 32 && code != 33) ||
                deadline.elapsed >= const Duration(seconds: 1)) {
              rethrow;
            }
            await Future<void>.delayed(Duration(milliseconds: delayMillis));
            if (delayMillis < 80) delayMillis *= 2;
          }
        }
        if (committed && onCommit != null) await onCommit();
      } finally {
        if (!committed && captions != null) await captions.discard();
        await staging.tryDel(recursive: true);
      }
      // Publication occurred at the rename boundary, before yielding to
      // staging cleanup, so a later account change cannot undo the commit.
    });
  }

  void _onReceive(
    _Transfer run,
    int progress,
    int total, {
    bool audio = false,
  }) {
    if (!identical(_active, run) || !run.valid) return;
    final entry = run.entry;
    if (!run.receivedHeaders && !run.receivedAudioHeaders) {
      // The retry may use a new representation. Wait for each manager's
      // validated starting point before inheriting any previous byte counts.
      entry
        ..totalBytes = 0
        ..downloadedBytes = 0
        ..audioTotalBytes = 0
        ..audioDownloadedBytes = 0;
    }
    if (audio) {
      run.receivedAudioHeaders = true;
      entry
        ..audioTotalBytes = total
        ..audioDownloadedBytes = progress;
    } else {
      run.receivedHeaders = true;
      entry
        ..totalBytes = total
        ..downloadedBytes = progress;
    }
    _status(
      entry,
      run.video?.status == DownloadStatus.completed
          ? DownloadStatus.audioDownloading
          : DownloadStatus.downloading,
    );
  }

  void _onDone(_Transfer run, Object? error, {required bool audio}) {
    if (!identical(_active, run) || !run.valid) return;
    if (error != null) {
      unawaited(
        _fail(
          run,
          audio
              ? DownloadStatus.failDownloadAudio
              : DownloadStatus.failDownload,
        ),
      );
      return;
    }
    if (run.video?.status != DownloadStatus.completed) return;
    if (run.audio != null && run.audio!.status != DownloadStatus.completed) {
      _status(run.entry, DownloadStatus.audioDownloading);
      return;
    }
    unawaited(_completeDownload(run));
  }

  Future<void> _fail(_Transfer run, DownloadStatus status) =>
      _downloadLock.synchronized(() async {
        if (!identical(_active, run)) return;
        if (!run.scope.current) {
          await _stopActive(deleting: false);
          return;
        }
        await _retire(run, deleting: false);
        _status(run.entry, status);
      });

  Future<void> _completeDownload(_Transfer run) =>
      _downloadLock.synchronized(() async {
        if (!identical(_active, run)) return;
        if (!run.scope.current) {
          await _stopActive(deleting: false);
          return;
        }
        final entry = run.entry;
        try {
          // A switch cannot interleave the atomic rename and publication. No
          // manager callback waits on this lock while a cancellation drains it.
          await _updateBiliDownloadEntryJson(
            entry,
            updates: const {'is_completed': true},
            current: () => run.valid,
            beforeCommit: () {
              // One sink may have closed long before its peer or a Windows
              // reader released the record. Verify both at the rename boundary.
              run.video!.verifyCompletedFile();
              run.audio?.verifyCompletedFile();
            },
            onCommit: () async {
              // Authorization was current at the synchronous durable rename.
              // A later role change cannot revoke a committed local file.
              run.committed = true;
              // The transfer is retired, but the local entry is still owned.
              // Future explicit requests acquire their own role scopes.
              run.owner.transferScope = null;
              await Future.wait([
                run.video!.releaseReceipt(),
                if (run.audio != null) run.audio!.releaseReceipt(),
              ]);
              _active = null;
              run.video = run.audio = null;
              entry
                ..isCompleted = true
                ..status = DownloadStatus.completed;
              downloadList.insert(0, entry);
              curDownload.value = null;
              waitDownloadQueue.removeWhere((e) => identical(e, entry));
              flagNotifier.refresh();
            },
          );
          if (identical(_active, run) && !run.scope.current) {
            await _stopActive(deleting: false);
            return;
          }
        } on FileSystemException catch (error) {
          if (!run.scope.current) {
            await _stopActive(deleting: false);
            return;
          }
          await _retire(run, deleting: false);
          _status(entry, DownloadStatus.failDownload);
          if (kDebugMode) {
            debugPrint('Completion not saved: ${error.osError?.errorCode}');
          }
          return;
        }
        nextDownload();
      });

  void nextDownload() {
    if (_closing) return;
    final next = waitDownloadQueue
        .where((e) => e.status == DownloadStatus.wait)
        .firstOrNull;
    if (next != null) unawaited(_queue(next, automatic: true));
  }

  Future<void> _retire(_Transfer run, {required bool deleting}) async {
    _active = null;
    _revoke(run.entry);
    if (!run.cancel.isCancelled) run.cancel.cancel();
    await Future.wait([
      if (run.video != null) run.video!.cancel(isDelete: deleting),
      if (run.audio != null) run.audio!.cancel(isDelete: deleting),
    ]);
    // Issued local writes finish before another owner receives this path.
    await _entryJsonLock.synchronized(() {});
  }

  Future<bool> _stopActive({required bool deleting}) async {
    final run = _active;
    if (run == null) return false;
    await _retire(run, deleting: deleting);
    if (!deleting) return _savePaused(run);
    _status(run.entry, DownloadStatus.pause);
    return true;
  }

  Future<bool> _savePaused(_Transfer run) async {
    final entry = run.entry;
    try {
      // UI progress is throttled. Both file sinks have now drained, so
      // store the actual byte counts, not the last displayed tick.
      if (run.receivedHeaders && run.video != null) {
        final bytes = await File(run.video!.path).length();
        if (entry.totalBytes > 0 && bytes > entry.totalBytes) {
          throw const FileSystemException('Invalid local download length');
        }
        entry.downloadedBytes = bytes;
      }
      if (run.receivedAudioHeaders && run.audio != null) {
        final bytes = await File(run.audio!.path).length();
        if (entry.audioTotalBytes > 0 && bytes > entry.audioTotalBytes) {
          throw const FileSystemException('Invalid local audio length');
        }
        entry.audioDownloadedBytes = bytes;
      }
      await _updateBiliDownloadEntryJson(entry);
    } on FileSystemException catch (error) {
      // Keep both the previous complete file and the retryable queue item.
      _status(entry, DownloadStatus.failDownload);
      if (kDebugMode) {
        debugPrint('Pause not saved: ${error.osError?.errorCode}');
      }
      return false;
    }
    _status(entry, DownloadStatus.pause);
    return true;
  }

  Future<void> cancelDownload({
    required bool isDelete,
    bool downloadNext = true,
  }) {
    final target = _active;
    final selected = curDownload.value;
    return _downloadLock.synchronized(() async {
      if (!identical(_active, target) ||
          !identical(curDownload.value, selected)) {
        return;
      }
      final stopped = await _stopActive(deleting: isDelete);
      if (isDelete) {
        await _entryJsonLock.synchronized(() {});
        curDownload.value = null;
      }
      if (stopped && downloadNext) nextDownload();
    });
  }

  Future<bool> deleteDownload({
    required BiliDownloadEntryInfo entry,
    bool removeList = false,
    bool removeQueue = false,
    bool refresh = true,
    bool downloadNext = true,
  }) => _downloadLock.synchronized(() async {
    final current = isCurrent(entry);
    if (removeList && !entry.isCompleted) return false;
    if (removeQueue &&
        !current &&
        !waitDownloadQueue.any((e) => identical(e, entry))) {
      return false;
    }
    final removed = await _deleteEntry(entry);
    if (removed && refresh) flagNotifier.refresh();
    if (removed && current && downloadNext) nextDownload();
    return removed;
  });

  Future<bool> deletePage({
    required String pageDirPath,
    bool refresh = true,
  }) {
    // Snapshot the completed selection now. A queued sibling may finish
    // before this operation gets the lock, and was not selected for deletion.
    final selected = downloadList
        .where((e) => e.isCompleted && path.equals(e.pageDirPath, pageDirPath))
        .toList();
    return _downloadLock.synchronized(() async {
      var success = true;
      for (final entry in selected) {
        if (!await _deleteEntry(entry)) success = false;
      }
      if (refresh) flagNotifier.refresh();
      return success;
    });
  }

  Future<bool> _deleteEntry(BiliDownloadEntryInfo entry) async {
    if (_closing) return false;
    final known =
        isCurrent(entry) ||
        downloadList
            .followedBy(waitDownloadQueue)
            .any((e) => identical(e, entry));
    if (!known || !_owner(entry).valid) return false;
    final dir = Directory(path.normalize(entry.entryDirPath));
    final page = Directory(path.normalize(entry.pageDirPath));
    if (!path.equals(dir.parent.path, page.path) ||
        path.equals(dir.path, page.path) ||
        downloadList
            .followedBy(waitDownloadQueue)
            .any(
              (e) =>
                  !identical(e, entry) && path.equals(e.entryDirPath, dir.path),
            )) {
      return false;
    }
    if (isCurrent(entry)) await _stopActive(deleting: true);
    _revoke(entry, removed: true);
    try {
      await _entryJsonLock.synchronized(() async {
        if (!dir.existsSync()) return;
        await _checkRecord(entry);
        // Never infer ownership of the parent from its child count. Move
        // just this entry out of the scan namespace before cleaning it up.
        final staging = await page.createTemp('.pilidesk-delete-');
        try {
          await dir.rename(path.join(staging.path, 'item'));
        } finally {
          await staging.tryDel(recursive: true);
        }
        // Non-recursive: an unknown file or a new sibling prevents removal.
        await page.tryDel();
      });
    } on FileSystemException catch (error) {
      _owners[entry] = null;
      if (!entry.isCompleted) _status(entry, DownloadStatus.failDownload);
      if (kDebugMode) {
        debugPrint('Entry still in use: ${error.osError?.errorCode}');
      }
      return false;
    }
    if (isCurrent(entry)) curDownload.value = null;
    downloadList.removeWhere((e) => identical(e, entry));
    waitDownloadQueue.removeWhere((e) => identical(e, entry));
    // Progress is keyed by CID. Keep it if another local record still uses
    // that key, or if the OS refused the deletion above.
    if (entry.isCompleted &&
        !downloadList
            .followedBy(waitDownloadQueue)
            .any((e) => e.cid == entry.cid)) {
      await GStorage.watchProgress.delete(entry.cid.toString());
    }
    return true;
  }
}

typedef SetNotifier = Set<VoidCallback>;

extension SetNotifierExt on SetNotifier {
  void refresh() {
    for (final i in toList()) {
      i();
    }
  }
}
