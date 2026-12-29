import 'dart:async';

import 'package:PiliPlus/common/widgets/custom_toast.dart' show LoadingWidget;
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/models_new/download/download_info.dart';
import 'package:PiliPlus/pages/common/multi_select/base.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

const kUpdateConcurrency = 10;

const kMaxUpdateCount = 1000;
bool checkUpdateCount(int count) {
  switch (count) {
    case 0:
      return true;
    case > kMaxUpdateCount:
      SmartDialog.showToast('数量超过$kMaxUpdateCount');
      return true;
  }
  return false;
}

int _nextUpdateDialog = 0;

mixin CommonDownloadActionMixin<T extends StatefulWidget>
    on BaseDownloadActionMixin<T, BiliDownloadEntryInfo> {
  @override
  Future<bool> onUpdate(
    Future<bool> Function(BiliDownloadEntryInfo e) toElement,
  ) => updateEntries(
    multiSelectCtr.allChecked,
    toElement,
    endSelection: multiSelectCtr.handleSelect,
  );
}

mixin BaseDownloadActionMixin<
  T extends StatefulWidget,
  E extends MultiSelectData
>
    on State<T> {
  late ColorScheme colorScheme;
  DownloadService get downloadService;
  BaseMultiSelectMixin<E> get multiSelectCtr;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    colorScheme = ColorScheme.of(context);
  }

  Future<void> updatePageDm(DownloadPageInfo pageInfo) => updatePage(
    pageInfo,
    (e) => downloadService.downloadDanmaku(entry: e, isUpdate: true),
  );

  Future<void> updatePageSeg(DownloadPageInfo pageInfo) =>
      updatePage(pageInfo, downloadService.updateSegments);

  Future<void> updatePageVolume(DownloadPageInfo pageInfo) =>
      updatePage(pageInfo, downloadService.updateVolume);

  Future<void> updatePagePlayInfo(DownloadPageInfo pageInfo) =>
      updatePage(pageInfo, downloadService.updatePlayInfo);

  Future<void> updatePageSeasonInfo(DownloadPageInfo pageInfo) => updatePage(
    pageInfo,
    downloadService.updateSeasonInfo,
  ).then(downloadService.refreshIfUpdated);

  Future<bool> updatePage(
    DownloadPageInfo pageInfo,
    Future<bool> Function(BiliDownloadEntryInfo e) toElement,
  ) => updateEntries(pageInfo.entries, toElement);

  String? _updateTag;
  bool _updatesClosed = false;

  @override
  void dispose() {
    _updatesClosed = true;
    final tag = _updateTag;
    if (tag != null) unawaited(SmartDialog.dismiss(tag: tag));
    super.dispose();
  }

  /// Snapshot leaf entries, not selected groups. A single flat batch caps
  /// all concurrent requests and shares the exact same cancellation policy.
  Future<bool> updateEntries(
    Iterable<BiliDownloadEntryInfo> entries,
    Future<bool> Function(BiliDownloadEntryInfo e) toElement, {
    VoidCallback? endSelection,
  }) async {
    if (_updatesClosed || !mounted || _updateTag != null) return false;
    final selected = entries.take(kMaxUpdateCount + 1).toList(growable: false);
    if (checkUpdateCount(selected.length)) return false;

    final tag = 'download-metadata-update-${_nextUpdateDialog++}';
    _updateTag = tag;
    bool dismissed = false;
    bool finishing = false;
    bool selectionEnded = false;
    bool cancelled() => dismissed || _updatesClosed || !mounted;
    void finishSelection() {
      if (selectionEnded) return;
      selectionEnded = true;
      if (mounted && !_updatesClosed) endSelection?.call();
    }

    // Use our own tagged dialog (with the existing loading appearance).
    // A completed/cancelled job must never dismiss another page's dialog.
    bool isSuccess = true;
    try {
      unawaited(
        SmartDialog.show<void>(
          tag: tag,
          bindWidget: context,
          clickMaskDismiss: SmartDialog.config.loading.clickMaskDismiss,
          builder: (_) => const LoadingWidget('loading...'),
          onDismiss: () {
            if (!finishing) dismissed = true;
            finishSelection();
          },
        ),
      );
      for (
        var start = 0;
        start < selected.length && !cancelled();
        start += kUpdateConcurrency
      ) {
        final results = await Future.wait([
          for (final entry in selected.skip(start).take(kUpdateConcurrency))
            () async {
              if (cancelled()) return false;
              try {
                return await toElement(entry);
              } catch (_) {
                return false;
              }
            }(),
        ]);
        if (results.any((ok) => !ok)) isSuccess = false;
      }
      return isSuccess && !cancelled();
    } catch (_) {
      isSuccess = false;
      return false;
    } finally {
      final wasCancelled = cancelled();
      finishing = true;
      finishSelection();
      if (mounted && !_updatesClosed) {
        SmartDialog.showToast(
          wasCancelled
              ? '已取消'
              : isSuccess
              ? '更新成功'
              : '更新失败',
        );
      }
      if (!dismissed) unawaited(SmartDialog.dismiss(tag: tag));
      _updateTag = null;
    }
  }

  Future<bool> onUpdate(
    Future<bool> Function(BiliDownloadEntryInfo e) toElement,
  );

  void _onUpdateDm() {
    onUpdate((e) => downloadService.downloadDanmaku(entry: e, isUpdate: true));
  }

  void _onUpdateSeg() => onUpdate(downloadService.updateSegments);

  void _onUpdateVolume() => onUpdate(downloadService.updateVolume);

  void _onUpdateSeasonInfo() =>
      onUpdate(downloadService.updateSeasonInfo)
          .then(downloadService.refreshIfUpdated);

  void _onUpdatePlayInfo() => onUpdate(downloadService.updatePlayInfo);

  void _showUpdateMenu(BuildContext context) {
    final renderBox = context.findRenderObject() as RenderBox;
    showMenu(
      context: context,
      position: PageUtils.menuPosition(
        renderBox.localToGlobal(renderBox.size.bottomLeft(.zero)),
      ),
      items: [
        PopupMenuItem(
          onTap: _onUpdateDm,
          child: const Text('更新弹幕'),
        ),
        PopupMenuItem(
          onTap: _onUpdateSeg,
          child: const Text('更新片段'),
        ),
        PopupMenuItem(
          onTap: _onUpdateSeasonInfo,
          child: const Text('更新合集信息'),
        ),
        PopupMenuItem(
          onTap: _onUpdateVolume,
          child: const Text('更新音量均衡'),
        ),
        PopupMenuItem(
          onTap: _onUpdatePlayInfo,
          child: const Text('更新字幕、分段信息'),
        ),
      ],
    );
  }

  Widget updateBtn() {
    return Builder(
      builder: (context) => TextButton(
        style: TextButton.styleFrom(visualDensity: .compact),
        onPressed: () => _showUpdateMenu(context),
        child: Text('更新', style: TextStyle(color: colorScheme.onSurface)),
      ),
    );
  }
}
