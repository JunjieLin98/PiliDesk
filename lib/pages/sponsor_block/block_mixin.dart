import 'dart:async' show StreamSubscription, Timer, unawaited;
import 'dart:math' as math;

import 'package:PiliPlus/common/widgets/dialog/simple_dialog_option.dart';
import 'package:PiliPlus/common/widgets/progress_bar/segment_progress_bar.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/sponsor_block.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/skip_type.dart';
import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

mixin BlockConfigMixin {
  late final pgcSkipType = Pref.pgcSkipType;
  late final enablePgcSkip = pgcSkipType != SkipType.disable;
  late final enableSponsorBlock = Pref.enableSponsorBlock;
  late final enableBlock = enableSponsorBlock || enablePgcSkip;
  late final blockColor = Pref.blockColor;
  late final blockLimit = Pref.blockLimit * 1000;
  late final blockSettings = Pref.blockSettings;
  late final enableList = blockSettings
      .where((item) => item.second != SkipType.disable)
      .map((item) => item.first.name)
      .toSet();

  Color _getColor(SegmentType segment) => blockColor[segment.index];
}

mixin BlockMixin on GetxController {
  int? _lastBlockPos;
  BlockConfigMixin get blockConfig;
  StreamSubscription<Duration>? _blockListener;
  int _listenerEpoch = 0;
  int _dataEpoch = 0;
  int get blockDataEpoch => _dataEpoch;

  // A shared Player is not itself proof that the same page/source owns it.
  bool get blockPlaybackActive => !isClosed;
  Object? get blockPlaybackIdentity => player;
  StreamSubscription<Duration>? get blockListener => _blockListener;
  late final List<SegmentModel> _segmentList = <SegmentModel>[];
  late final RxList<Segment> segmentProgressList = <Segment>[].obs;

  Timer? _skipTimer;
  late final listKey = GlobalKey<AnimatedListState>();
  late final List<Object> listData = [];

  RxString? get videoLabel => null;
  Player? get player;
  bool get autoPlay;
  int? get timeLength;
  bool get preInitPlayer;
  int get currPosInMilliseconds;
  bool get isFullScreen => false;

  bool get isUgc;
  bool get isFileSource => false;
  late final isBlock = isUgc || !blockConfig.enablePgcSkip;

  Future<void> querySponsorBlock({
    required String bvid,
    required int cid,
    bool Function()? active,
  }) async {
    if (isClosed || active?.call() == false) return;
    resetBlock();
    final epoch = _dataEpoch;

    final result = await SponsorBlock.getSkipSegments(bvid: bvid, cid: cid);
    if (isClosed || epoch != _dataEpoch || active?.call() == false) return;
    switch (result) {
      case Success<List<SegmentItemModel>>(:final response):
        handleSBData(response);
      case Error(:final code) when code != 404:
        if (kDebugMode) {
          result.toast();
        }
      default:
    }
  }

  Future<void> initSkip({bool Function()? active}) async {
    // A delayed initializer belonging to a departed page cannot cancel
    // the current source's already-installed listener.
    if (isClosed || !blockPlaybackActive || active?.call() == false) {
      return;
    }
    final current = player;
    if (current == null) return;
    _cancelPositionListener();
    if (_segmentList.isEmpty) return;

    final owner = blockPlaybackIdentity;
    final epoch = _listenerEpoch;
    // The caller attaches after source readiness. Waiting on an unbounded
    // buffer event allowed canceled/overlapping initializers to resurrect.
    bool currentOwner() =>
        !isClosed &&
        epoch == _listenerEpoch &&
        blockPlaybackActive &&
        identical(current, player) &&
        identical(owner, blockPlaybackIdentity) &&
        active?.call() != false;
    _lastBlockPos = null;
    final subscription = current.stream.position.listen((position) {
      if (currentOwner()) {
        _onPosChanged(position);
      } else if (epoch == _listenerEpoch) {
        _cancelPositionListener();
      }
    });
    if (currentOwner()) {
      _blockListener = subscription;
    } else {
      unawaited(subscription.cancel());
    }
  }

  void _onPosChanged(Duration position) {
    final currentPos = position.inSeconds;
    if (currentPos != _lastBlockPos) {
      _lastBlockPos = currentPos;
      final msPos = position.inMilliseconds;
      for (SegmentModel item in _segmentList) {
        // if (kDebugMode) {
        //   debugPrint(
        //       '${position.inSeconds},,${item.segment.first},,${item.segment.second},,${item.skipType.name},,${item.hasSkipped}');
        // }
        if (msPos >= item.segment.$1 && msPos < item.segment.$2) {
          switch (item.skipType) {
            case SkipType.alwaysSkip:
              onSkip(item);
              break;
            case SkipType.skipOnce:
              if (!item.hasSkipped) {
                item.hasSkipped = true;
                onSkip(item);
              }
              break;
            case SkipType.skipManually:
              if (!item.hasSkipped) {
                item.hasSkipped = true;
                onAddItem(item);
              }
              break;
            default:
              break;
          }
          break;
        } else {
          switch (item.skipType) {
            case .skipManually:
              item.hasSkipped = false;
            default:
          }
        }
      }
    }
  }

  void handleSBData(List<SegmentItemModel> list) {
    if (isClosed || list.isEmpty) return;

    // Treat malformed and unknown entries as individual failed records;
    // the remaining valid segments must still produce a usable timeline.
    num? duration = timeLength;
    for (final item in list) {
      final candidate = item.videoDuration;
      if (item.segment.length == 2 &&
          item.segment[0] >= 0 &&
          item.segment[1] >= item.segment[0] &&
          blockConfig.enableList.contains(item.category) &&
          candidate != null &&
          candidate.isFinite &&
          candidate > 0) {
        duration = candidate;
        break;
      }
    }
    if (duration != null && (!duration.isFinite || duration <= 0)) {
      duration = null;
    }
    for (final item in list) {
      if (!blockConfig.enableList.contains(item.category) ||
          item.segment.length != 2 ||
          item.segment[0] < 0 ||
          item.segment[1] < item.segment[0] ||
          (duration != null && item.segment[1] > duration)) {
        continue;
      }
      try {
        final segment = SegmentModel.fromItemModel(
          item,
          isBlock ? blockConfig : null,
        );
        final index = _segmentList.indexWhere(
          (existing) => segment.uuid.isNotEmpty
              ? existing.uuid == segment.uuid
              : existing.uuid.isEmpty &&
                    existing.segmentType == segment.segmentType &&
                    existing.segment == segment.segment,
        );
        if (index == -1) {
          _segmentList.add(segment);
        } else {
          final existing = _segmentList[index];
          // Retain the skip-once flag for unchanged data returned twice.
          if (existing.segment == segment.segment &&
              existing.segmentType == segment.segmentType &&
              existing.skipType == segment.skipType) {
            continue;
          }
          _segmentList[index] = segment;
        }
      } catch (error) {
        if (kDebugMode) {
          debugPrint('Invalid SponsorBlock segment: ${error.runtimeType}');
        }
      }
    }
    final label = videoLabel;
    if (label != null) {
      label.value = _segmentList
          .where((segment) => segment.segment == const (0, 0))
          .map((segment) => segment.segmentType.title)
          .toSet()
          .join('/');
    }
    final mediaDuration = duration;
    if (mediaDuration == null) {
      segmentProgressList.clear();
    } else {
      segmentProgressList.assignAll(
        _segmentList.map(
          (segment) => Segment(
            start: (segment.segment.$1 / mediaDuration).clamp(0.0, 1.0),
            end: (segment.segment.$2 / mediaDuration).clamp(0.0, 1.0),
            color: blockConfig._getColor(segment.segmentType),
          ),
        ),
      );
    }
    if (_blockListener == null && (autoPlay || preInitPlayer)) {
      unawaited(initSkip());
    }
  }

  void onAddItem(Object item) {
    if (listData.contains(item)) return;
    listData.insert(0, item);
    listKey.currentState?.insertItem(0);
    _skipTimer ??= Timer.periodic(const Duration(seconds: 4), (_) {
      if (listData.isNotEmpty) {
        onRemoveItem(listData.length - 1, listData.last);
      }
    });
  }

  void onRemoveItem(int index, Object item) {
    // UI callbacks may retain an index while a timer or newer state removes
    // another item. Resolve identity again before removing anything.
    final actual =
        index >= 0 &&
            index < listData.length &&
            identical(listData[index], item)
        ? index
        : listData.indexOf(item);
    if (actual < 0) return;
    listData.removeAt(actual);
    if (listData.isEmpty) _stopSkipTimer();
    listKey.currentState?.removeItem(
      actual,
      (context, animation) => buildItem(item, animation),
    );
  }

  Widget buildItem(Object item, Animation<double> animation) =>
      throw UnimplementedError();

  void _stopSkipTimer() {
    if (_skipTimer != null) {
      _skipTimer!.cancel();
      _skipTimer = null;
    }
  }

  Future<void>? onSeek(Duration duration);

  void _skipToast(SegmentModel item) {
    if (autoPlay && Pref.blockToast) {
      _showBlockToast('已跳过${item.segmentType.shortTitle}片段');
    }
    if (isBlock && Pref.blockTrack) {
      SponsorBlock.viewedVideoSponsorTime(item.uuid);
    }
  }

  Future<void> onSkip(SegmentModel item, {bool isSkip = true}) async {
    if (isClosed || !blockPlaybackActive) return;
    final owner = blockPlaybackIdentity;
    final current = player;
    final epoch = _dataEpoch;
    bool currentOwner() =>
        !isClosed &&
        epoch == _dataEpoch &&
        blockPlaybackActive &&
        identical(owner, blockPlaybackIdentity) &&
        identical(current, player) &&
        _segmentList.contains(item);
    if (!currentOwner()) return;
    try {
      await onSeek(Duration(milliseconds: item.segment.$2));
      if (!currentOwner()) return;
      if (isSkip) {
        _skipToast(item);
      } else {
        _showBlockToast('已定位${item.segmentType.shortTitle}');
      }
    } catch (error) {
      if (!currentOwner()) return;
      if (kDebugMode) {
        debugPrint('SponsorBlock skip failed: ${error.runtimeType}');
      }
      if (isSkip) {
        _showBlockToast('${item.segmentType.shortTitle}片段跳过失败');
      } else {
        _showBlockToast('跳转失败');
      }
    }
  }

  void _showBlockToast(String msg) {
    SmartDialog.showToast(
      msg,
      alignment: isFullScreen ? const Alignment(0, 0.7) : null,
    );
  }

  void _showVoteDialog(SegmentModel segment) {
    showDialog(
      context: Get.context!,
      builder: (context) => SimpleDialog(
        clipBehavior: .hardEdge,
        contentPadding: const .symmetric(vertical: 10),
        children: [
          DialogOption(
            child: const Text('赞成票', style: TextStyle(fontSize: 14)),
            onPressed: () {
              Get.back();
              _doVote(segment.uuid, 1);
            },
          ),
          DialogOption(
            child: const Text('反对票', style: TextStyle(fontSize: 14)),
            onPressed: () {
              Get.back();
              _doVote(segment.uuid, 0);
            },
          ),
          DialogOption(
            child: const Text('更改类别', style: TextStyle(fontSize: 14)),
            onPressed: () {
              Get.back();
              _showCategoryDialog(segment);
            },
          ),
        ],
      ),
    );
  }

  void _doVote(String uuid, int type) => SponsorBlock.voteOnSponsorTime(
    uuid: uuid,
    type: type,
  ).then((i) => SmartDialog.showToast(i.isSuccess ? '投票成功' : '投票失败: $i'));

  void _showCategoryDialog(SegmentModel segment) {
    showDialog(
      context: Get.context!,
      builder: (context) => SimpleDialog(
        clipBehavior: .hardEdge,
        contentPadding: const .symmetric(vertical: 10),
        children: SegmentType.values
            .map(
              (item) => ListTile(
                dense: true,
                onTap: () {
                  Get.back();
                  SponsorBlock.voteOnSponsorTime(
                    uuid: segment.uuid,
                    category: item,
                  ).then((i) {
                    SmartDialog.showToast(
                      '类别更改${i.isSuccess ? '成功' : '失败: $i'}',
                    );
                  });
                },
                title: Text.rich(
                  TextSpan(
                    children: [
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Container(
                          height: 10,
                          width: 10,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: blockConfig._getColor(item),
                          ),
                        ),
                        style: const TextStyle(fontSize: 14, height: 1),
                      ),
                      TextSpan(
                        text: ' ${item.title}',
                        style: const TextStyle(fontSize: 14, height: 1),
                      ),
                    ],
                  ),
                ),
              ),
            )
            .toList(),
      ),
    );
  }

  void showSBDetail() {
    showDialog(
      context: Get.context!,
      builder: (context) => SimpleDialog(
        clipBehavior: .hardEdge,
        contentPadding: const .symmetric(vertical: 10),
        children: _segmentList
            .map(
              (item) => ListTile(
                onTap: () {
                  Get.back();
                  if (isBlock) {
                    _showVoteDialog(item);
                  }
                },
                dense: true,
                title: Text.rich(
                  TextSpan(
                    children: [
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Container(
                          height: 10,
                          width: 10,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: blockConfig._getColor(item.segmentType),
                          ),
                        ),
                        style: const TextStyle(fontSize: 14, height: 1),
                      ),
                      TextSpan(
                        text: ' ${item.segmentType.title}',
                        style: const TextStyle(fontSize: 14, height: 1),
                      ),
                    ],
                  ),
                ),
                contentPadding: const EdgeInsets.only(left: 16, right: 8),
                subtitle: Text(
                  '${DurationUtils.formatDuration(item.segment.$1 / 1000)} 至 ${DurationUtils.formatDuration(item.segment.$2 / 1000)}',
                  style: const TextStyle(fontSize: 13),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.skipType.label,
                      style: const TextStyle(fontSize: 13),
                    ),
                    if (item.segment.$2 != 0)
                      SizedBox(
                        width: 36,
                        height: 36,
                        child: IconButton(
                          tooltip: item.skipType == SkipType.showOnly
                              ? '跳至此片段'
                              : '跳过此片段',
                          onPressed: () {
                            Get.back();
                            onSkip(
                              item,
                              isSkip: item.skipType != SkipType.showOnly,
                            );
                          },
                          style: IconButton.styleFrom(
                            padding: EdgeInsets.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: Icon(
                            item.skipType == SkipType.showOnly
                                ? Icons.my_location
                                : MdiIcons.debugStepOver,
                            size: 18,
                            color: ColorScheme.of(
                              context,
                            ).onSurface.withValues(alpha: 0.7),
                          ),
                        ),
                      )
                    else
                      const SizedBox(width: 10),
                  ],
                ),
              ),
            )
            .toList(),
      ),
    );
  }

  void _cancelPositionListener() {
    _listenerEpoch++;
    final previous = _blockListener;
    _blockListener = null;
    if (previous != null) unawaited(previous.cancel());
  }

  void _clearSegmentPrompts() {
    for (var index = listData.length - 1; index >= 0; index--) {
      if (listData[index] is SegmentModel) {
        listData.removeAt(index);
        listKey.currentState?.removeItem(
          index,
          (_, _) => const SizedBox.shrink(),
          duration: Duration.zero,
        );
      }
    }
    if (listData.isEmpty) _stopSkipTimer();
  }

  void cancelBlockListener() {
    _cancelPositionListener();
    _clearSegmentPrompts();
  }

  void resetBlock() {
    _dataEpoch++;
    cancelBlockListener();
    _lastBlockPos = null;
    videoLabel?.value = '';
    _segmentList.clear();
    segmentProgressList.clear();
  }

  Duration? getFirstSegment([int pos = 0]) {
    for (var i in _segmentList..sort()) {
      final (start, end) = i.segment;
      if (start == end) {
        continue;
      } else if (start - pos < 100) {
        if (switch (i.skipType) {
          .alwaysSkip => true,
          .skipOnce => !i.hasSkipped,
          _ => false,
        }) {
          _skipToast(i);
          i.hasSkipped = true;
          pos = math.max(pos, i.segment.$2);
        }
      } else {
        break;
      }
    }
    if (pos != 0) {
      return Duration(milliseconds: pos);
    }
    return null;
  }

  @override
  void onClose() {
    _stopSkipTimer();
    if (blockConfig.enableBlock) {
      resetBlock();
    } else {
      _cancelPositionListener();
    }
    super.onClose();
  }
}
