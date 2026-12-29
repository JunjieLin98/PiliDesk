import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/desktop/windows/continuation.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:PiliPlus/common/widgets/badge.dart';
import 'package:PiliPlus/common/widgets/image/image_save.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/progress_bar/video_progress_indicator.dart';
import 'package:PiliPlus/common/widgets/stat/stat.dart';
import 'package:PiliPlus/common/widgets/video_popup_menu.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/models/horizontal_video_model.dart';
import 'package:PiliPlus/models_new/video/video_detail/dimension.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';

// 视频卡片 - 水平布局
class VideoCardH extends StatelessWidget {
  const VideoCardH({
    super.key,
    required this.videoItem,
    this.onTap,
    this.onViewLater,
    this.onRemove,
    this.desktopSearch = false,
  });
  final HorizontalVideoModel videoItem;
  final bool desktopSearch;
  final VoidCallback? onTap;
  final ValueChanged<int>? onViewLater;
  final VoidCallback? onRemove;

  void onLongPress() => imageSaveDialog(
    bvid: videoItem.bvid,
    title: videoItem.title,
    cover: videoItem.cover,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (desktopSearch) return _desktop(theme.colorScheme);
    final progress = videoItem.progress;
    return Material(
      type: .transparency,
      child: Stack(
        clipBehavior: .none,
        children: [
          InkWell(
            onLongPress: onLongPress,
            onSecondaryTap: PlatformUtils.isMobile ? null : onLongPress,
            onTap: onTap ?? () => pushVideoH(videoItem),
            child: Padding(
              padding: const .symmetric(
                horizontal: Style.safeSpace,
                vertical: 5,
              ),
              child: Row(
                crossAxisAlignment: .start,
                children: [
                  Stack(
                    clipBehavior: .none,
                    children: [
                      NetworkImgLayer(
                        width: 160,
                        height: 100,
                        src: videoItem.cover,
                      ),
                      if (videoItem.badge case final badge?)
                        PBadge(
                          text: badge,
                          top: 6.0,
                          right: 6.0,
                          type: switch (badge) {
                            '充电专属' => .error,
                            _ => .primary,
                          },
                        ),
                      if (progress != null && progress != 0) ...[
                        PBadge(
                          text: progress == -1
                              ? '已看完'
                              : '${DurationUtils.formatDuration(progress)}/${DurationUtils.formatDuration(videoItem.duration)}',
                          right: 6,
                          bottom: 8,
                          type: .gray,
                        ),
                        Positioned(
                          left: 0,
                          bottom: 0,
                          right: 0,
                          child: VideoProgressIndicator(
                            color: theme.colorScheme.primary,
                            backgroundColor:
                                theme.colorScheme.secondaryContainer,
                            progress: progress == -1
                                ? 1
                                : progress / videoItem.duration,
                          ),
                        ),
                      ] else if (videoItem.duration > 0)
                        PBadge(
                          text: DurationUtils.formatDuration(
                            videoItem.duration,
                          ),
                          right: 6.0,
                          bottom: 6.0,
                          type: .gray,
                        ),
                    ],
                  ),
                  const SizedBox(width: 10),
                  content(theme),
                ],
              ),
            ),
          ),
          Positioned(
            bottom: 0,
            right: 12,
            width: 29,
            height: 29,
            child: VideoPopupMenu(
              iconSize: 17,
              videoItem: videoItem,
              onRemove: onRemove,
            ),
          ),
        ],
      ),
    );
  }

  Widget _desktop(ColorScheme c) {
    final v = videoItem;
    final summary = [
      if (v.badge?.isNotEmpty == true) v.badge!,
      if (v.owner.name?.isNotEmpty == true) v.owner.name!,
      if (v.stat.view != null) '${NumUtils.numFormat(v.stat.view)} 播放',
      if (v.stat.danmu != null) '${NumUtils.numFormat(v.stat.danmu)} 弹幕',
      if ((v.pubdate ?? 0) > 0) DateFormatUtils.dateFormat(v.pubdate!),
    ].join('   ');
    return LayoutBuilder(
      builder: (context, b) {
        final width = (b.maxWidth * .34).clamp(88.0, 220.0);
        final meta = TextStyle(
          color: c.onSurfaceVariant,
          fontSize: 13,
          height: 20 / 13,
        );
        return Material(
          color: Colors.transparent,
          child: InkWell(
            onLongPress: onLongPress,
            onSecondaryTap: onLongPress,
            onTap: onTap ?? () => pushVideoH(v),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.outlineVariant)),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: width,
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(7),
                        child: NetworkImgLayer.adaptive(
                          src: v.cover,
                          borderRadius: BorderRadius.zero,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Tooltip(
                          message: v.title,
                          child: Text.rich(
                            TextSpan(
                              text: v.titleList?.isNotEmpty == true
                                  ? null
                                  : v.title,
                              children: [
                                for (final e
                                    in v.titleList ??
                                        const <({String text, bool isEm})>[])
                                  TextSpan(
                                    text: e.text,
                                    style: e.isEm
                                        ? TextStyle(color: c.primary)
                                        : null,
                                  ),
                              ],
                            ),
                            style: TextStyle(
                              fontSize: 17,
                              height: 1.4,
                              fontWeight: FontWeight.w600,
                              color: c.onSurface,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (summary.isNotEmpty || v.duration > 0) ...[
                          const SizedBox(height: 7),
                          VideoMetadata(
                            author: summary,
                            duration: v.duration > 0
                                ? DurationUtils.formatDuration(v.duration)
                                : null,
                          ),
                        ],
                        if (v.desc?.trim().isNotEmpty == true) ...[
                          const SizedBox(height: 9),
                          Text(
                            v.desc!,
                            style: meta,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                  Align(
                    alignment: const Alignment(0, -.65),
                    child: SizedBox(
                      width: 32,
                      height: 32,
                      child: VideoPopupMenu(
                        iconSize: 18,
                        videoItem: v,
                        onRemove: onRemove,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget content(ThemeData theme) {
    String pubdate = DateFormatUtils.dateFormat(videoItem.pubdate!);
    if (pubdate != '') pubdate += '  ';
    return Expanded(
      child: Column(
        crossAxisAlignment: .start,
        children: [
          if (videoItem.titleList?.isNotEmpty == true)
            Expanded(
              child: Text.rich(
                overflow: .ellipsis,
                maxLines: 2,
                TextSpan(
                  children: videoItem.titleList!
                      .map(
                        (e) => TextSpan(
                          text: e.text,
                          style: TextStyle(
                            fontSize: theme.textTheme.bodyMedium!.fontSize,
                            height: 1.42,
                            letterSpacing: 0.3,
                            color: e.isEm
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurface,
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
            )
          else
            Expanded(
              child: Text(
                videoItem.title,
                textAlign: .start,
                style: TextStyle(
                  fontSize: theme.textTheme.bodyMedium!.fontSize,
                  height: 1.42,
                  letterSpacing: 0.3,
                ),
                maxLines: 2,
                overflow: .ellipsis,
              ),
            ),
          Text(
            "$pubdate${videoItem.owner.name}",
            maxLines: 1,
            style: TextStyle(
              fontSize: 12,
              height: 1,
              color: theme.colorScheme.outline,
              overflow: .ellipsis,
            ),
          ),
          if (videoItem.isLive != true) ...[
            const SizedBox(height: 3),
            Row(
              spacing: 8,
              children: [
                StatWidget(
                  type: .play,
                  value: videoItem.stat.view,
                ),
                StatWidget(
                  type: .danmaku,
                  value: videoItem.stat.danmu,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

Future<void> pushVideoH(HorizontalVideoModel videoItem) async {
  if (videoItem.isPugv ?? false) {
    PageUtils.viewPugv(seasonId: videoItem.seasonId);
    return;
  }

  if (videoItem.isLive ?? false) {
    if (videoItem.roomId case final roomId?) {
      PageUtils.toLiveRoom(roomId);
    }
    return;
  }

  if (videoItem.redirectUrl?.isNotEmpty == true &&
      PageUtils.viewPgcFromUri(videoItem.redirectUrl!)) {
    return;
  }

  int? cid = videoItem.cid;
  Dimension? dimension = videoItem.dimension;
  if (cid == null) {
    if (await SearchHttp.ab2cWithDimension(
          aid: videoItem.aid,
          bvid: videoItem.bvid,
        )
        case final res?) {
      cid = res.cid;
      dimension = res.dimension;
    }
  }
  if (cid != null) {
    PageUtils.toVideoPage(
      bvid: videoItem.bvid,
      cid: cid,
      cover: videoItem.cover,
      title: videoItem.title,
      dimension: dimension,
    );
  }
}
