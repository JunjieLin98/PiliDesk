import 'dart:io' show Platform;

import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/badge.dart';
import 'package:PiliPlus/common/widgets/image/image_save.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/stat/stat.dart';
import 'package:PiliPlus/common/widgets/video_popup_menu.dart';
import 'package:PiliPlus/desktop/windows/discovery.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/models/home/rcmd/result.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/models_new/video/video_detail/dimension.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/extension/dimension_ext.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

// 视频卡片 - 垂直布局
class VideoCardV extends StatelessWidget {
  final BaseRcmdVideoItemModel videoItem;
  final VoidCallback? onRemove;
  final DiscoveryLayout? desktopLayout;

  const VideoCardV({
    super.key,
    required this.videoItem,
    this.onRemove,
    this.desktopLayout,
  });

  Future<void> onPushDetail() async {
    switch (videoItem.goto) {
      case 'bangumi':
        PageUtils.viewPgc(epId: videoItem.param!);
        break;
      case 'av':
        var bvid = videoItem.bvid ?? IdUtils.av2bv(videoItem.aid!);
        var cid = videoItem.cid;
        Dimension? dimension;
        if (videoItem is RcmdVideoItemAppModel) {
          dimension = videoItem.uri?.dimension;
        }
        if (cid == null) {
          if (await SearchHttp.ab2cWithDimension(aid: videoItem.aid, bvid: bvid)
              case final res?) {
            cid = res.cid;
            dimension ??= res.dimension;
          }
        }
        if (cid != null) {
          PageUtils.toVideoPage(
            aid: videoItem.aid,
            bvid: bvid,
            cid: cid,
            cover: videoItem.cover,
            title: videoItem.title,
            dimension: dimension,
          );
        }
        break;
      // 动态
      case 'picture':
        try {
          PiliScheme.routePushFromUrl(videoItem.uri!);
        } catch (err) {
          SmartDialog.showToast(err.toString());
        }
        break;
      default:
        if (videoItem.uri?.isNotEmpty == true) {
          PiliScheme.routePushFromUrl(videoItem.uri!);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    void onLongPress() => imageSaveDialog(
      title: videoItem.title,
      cover: videoItem.cover,
      bvid: videoItem.bvid,
    );
    void menuAt(TapUpDetails details) => showMenu<void>(
      context: context,
      position: PageUtils.menuPosition(details.globalPosition),
      items: [
        PopupMenuItem(onTap: onPushDetail, child: const Text('打开详情')),
        if (videoItem.bvid case final bvid?)
          PopupMenuItem(
            onTap: () => Utils.copyText('https://www.bilibili.com/video/$bvid'),
            child: const Text('复制视频链接'),
          ),
        PopupMenuItem(onTap: onLongPress, child: const Text('封面与分享')),
      ],
    );
    if (desktopLayout case final layout?) {
      final v = videoItem;
      final badges = [
        if (v.goto == 'bangumi') ?v.pgcBadge,
        ?v.rcmdReason,
        if (v.goto == 'picture') '动态',
        if (v.isFollowed) '已关注',
      ];
      return DiscoveryCard(
        layout: layout,
        title: v.title,
        author: v.owner.name ?? '',
        cover: NetworkImgLayer.adaptive(
          src: v.cover,
          fit: layout == DiscoveryLayout.grid ? BoxFit.contain : BoxFit.cover,
          borderRadius: BorderRadius.zero,
        ),
        duration: v.duration > 0
            ? DurationUtils.formatDuration(v.duration)
            : null,
        views: v.stat.view == null ? null : NumUtils.numFormat(v.stat.view),
        comments: v.goto == 'picture' || v.stat.danmu == null
            ? null
            : NumUtils.numFormat(v.stat.danmu),
        date: v is RcmdVideoItemModel && v.pubdate != null
            ? DateFormatUtils.dateFormat(
                v.pubdate,
                short: shortFormat,
                long: longFormat,
              )
            : null,
        badge: badges.isEmpty ? null : badges.join(' · '),
        onOpen: onPushDetail,
        onLongPress: onLongPress,
        onContext: menuAt,
        menu: v.goto == 'av'
            ? VideoPopupMenu(iconSize: 18, videoItem: v, onRemove: onRemove)
            : null,
        onLater: layout != DiscoveryLayout.feature
            ? null
            : () {
                if (!Accounts.main.isLogin) {
                  Get.toNamed('/loginPage');
                  return;
                }
                if (v.bvid?.isNotEmpty == true) {
                  UserHttp.toViewLater(bvid: v.bvid);
                } else if (v.aid != null) {
                  UserHttp.toViewLater(aid: v.aid);
                }
              },
      );
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Card(
          child: InkWell(
            onTap: onPushDetail,
            onLongPress: onLongPress,
            hoverColor: Platform.isWindows
                ? ColorScheme.of(context).primary.withValues(alpha: .09)
                : null,
            onSecondaryTap: PlatformUtils.isMobile || Platform.isWindows
                ? null
                : onLongPress,
            onSecondaryTapUp: Platform.isWindows ? menuAt : null,
            borderRadius: const .all(.circular(12)),
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AspectRatio(
                      aspectRatio: Style.aspectRatio,
                      child: NetworkImgLayer.adaptive(
                        src: videoItem.cover,
                        borderRadius: const .vertical(top: .circular(12)),
                      ),
                    ),
                    if (videoItem.duration > 0)
                      PBadge(
                        bottom: 6,
                        right: 7,
                        size: .small,
                        type: .gray,
                        text: DurationUtils.formatDuration(
                          videoItem.duration,
                        ),
                      ),
                  ],
                ),
                content(context),
              ],
            ),
          ),
        ),
        if (videoItem.goto == 'av')
          Positioned(
            right: -5,
            bottom: -2,
            width: 29,
            height: 29,
            child: VideoPopupMenu(
              iconSize: 17,
              videoItem: videoItem,
              onRemove: onRemove,
            ),
          ),
      ],
    );
  }

  Widget content(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Padding(
        padding: const .fromLTRB(6, 5, 6, 5),
        child: Column(
          crossAxisAlignment: .start,
          children: [
            Expanded(
              child: Text(
                videoItem.title,
                maxLines: 2,
                overflow: .ellipsis,
                style: const TextStyle(height: 1.38),
              ),
            ),
            videoStat(theme),
            Row(
              spacing: 2,
              children: [
                if (videoItem.goto == 'bangumi')
                  PBadge(
                    text: videoItem.pgcBadge,
                    isStack: false,
                    size: .small,
                    type: .line_primary,
                    fontSize: 9,
                  ),
                if (videoItem.rcmdReason != null)
                  PBadge(
                    text: videoItem.rcmdReason,
                    isStack: false,
                    size: .small,
                    type: .secondary,
                  ),
                if (videoItem.goto == 'picture')
                  const PBadge(
                    text: '动态',
                    isStack: false,
                    size: .small,
                    type: .line_primary,
                    fontSize: 9,
                  ),
                if (videoItem.isFollowed)
                  const PBadge(
                    text: '已关注',
                    isStack: false,
                    size: .small,
                    type: .secondary,
                  ),
                Expanded(
                  flex: 1,
                  child: Text(
                    videoItem.owner.name.toString(),
                    maxLines: 1,
                    overflow: .ellipsis,
                    semanticsLabel: 'UP：${videoItem.owner.name}',
                    style: TextStyle(
                      height: 1.5,
                      fontSize: theme.textTheme.labelMedium!.fontSize,
                      color: theme.colorScheme.outline,
                    ),
                  ),
                ),
                if (videoItem.goto == 'av') const SizedBox(width: 10),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static final shortFormat = DateFormat('M-d');
  static final longFormat = DateFormat('yy-M-d');

  Widget videoStat(ThemeData theme) {
    return Row(
      children: [
        StatWidget(
          type: .play,
          value: videoItem.stat.view,
        ),
        if (videoItem.goto != 'picture') ...[
          const SizedBox(width: 4),
          StatWidget(
            type: .danmaku,
            value: videoItem.stat.danmu,
          ),
        ],
        if (videoItem is RcmdVideoItemModel) ...[
          const Spacer(),
          Text.rich(
            maxLines: 1,
            TextSpan(
              style: TextStyle(
                fontSize: theme.textTheme.labelSmall!.fontSize,
                color: theme.colorScheme.outline.withValues(alpha: 0.8),
              ),
              text: DateFormatUtils.dateFormat(
                videoItem.pubdate,
                short: shortFormat,
                long: longFormat,
              ),
            ),
          ),
          const SizedBox(width: 2),
        ],
      ],
    );
  }
}
