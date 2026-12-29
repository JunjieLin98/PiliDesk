import 'package:PiliPlus/common/widgets/progress_bar/audio_video_progress_bar.dart';
import 'package:PiliPlus/desktop/windows/surface.dart';
import 'package:PiliPlus/pages/common/common_intro_controller.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/plugin/pl_player/view/view.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class CinemaTitle extends StatelessWidget {
  const CinemaTitle({super.key, required this.intro, required this.detail});
  final CommonIntroController intro;
  final VideoDetailController detail;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      const SizedBox(width: 8),
      IconButton(
        tooltip: '返回',
        onPressed: () =>
            detail.plPlayerController.onPopInvokedWithResult(false, null),
        icon: const Icon(Icons.arrow_back, size: 18),
      ),
      const SizedBox(width: 8),
      const DeskMark(),
      const SizedBox(width: 10),
      Expanded(
        child: Obx(() {
          final info = intro.videoDetail.value;
          final title =
              info.pages
                  ?.where((e) => e.cid == detail.cid.value)
                  .firstOrNull
                  ?.part ??
              info.title ??
              '';
          final author = info.owner?.name;
          return Row(
            children: [
              Flexible(
                child: Tooltip(
                  message: title,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              if (author?.isNotEmpty == true &&
                  MediaQuery.sizeOf(context).width > 900) ...[
                const SizedBox(height: 14, child: VerticalDivider(width: 26)),
                Flexible(
                  child: Text(
                    author!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: ColorScheme.of(context).onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ],
          );
        }),
      ),
    ],
  );
}

/// Bind the existing controller. In particular, no Player or stream decoder
/// is created here, and drag uses the same seconds/ms boundary as BottomControl.
class CinemaTransport extends StatefulWidget {
  const CinemaTransport({
    super.key,
    required this.detail,
    required this.intro,
    required this.start,
    required this.tools,
  });
  final VideoDetailController detail;
  final CommonIntroController intro;
  final VoidCallback start;
  final ValueNotifier<bool> tools;
  @override
  State<CinemaTransport> createState() => _CinemaTransportState();
}

class _CinemaTransportState extends State<CinemaTransport> {
  double _restore = 1;
  @override
  Widget build(BuildContext context) {
    final detail = widget.detail;
    final c = detail.plPlayerController;
    final scheme = ColorScheme.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return LayoutBuilder(
      builder: (context, b) {
        final width = b.maxWidth;
        final compact = width / scale < 655;
        final tiny = width / scale < 460;
        final wide = width / scale >= 900;
        return Obx(() {
          final player = detail.videoState.value && detail.autoPlay
              ? c.videoPlayerController
              : null;
          final ready = player != null;
          final info = widget.intro.videoDetail.value;
          final next =
              ready &&
              (info.hasParts ||
                  info.ugcSeason != null ||
                  !detail.isUgc ||
                  detail.isPlayAll ||
                  detail.isFileSource);
          Widget command(String label, IconData icon, VoidCallback? tap) =>
              IconButton(
                tooltip: label,
                onPressed: tap,
                icon: Icon(icon, size: 19),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 36,
                  height: 36,
                ),
                style: IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size(32, 32),
                ),
              );
          return Column(
            children: [
              SizedBox(
                height: 16,
                child: Obx(() {
                  final total = c.duration.value;
                  return total <= 0 || !ready
                      ? const SizedBox.shrink()
                      : ProgressBar(
                          progress: c.progress.clamp(0, total),
                          buffered: c.buffered.value.clamp(0, total),
                          total: total,
                          progressBarColor: scheme.primary,
                          thumbColor: scheme.primary,
                          bufferedBarColor: const Color(0xff526069),
                          baseBarColor: const Color(0xff293238),
                          thumbGlowColor: Colors.transparent,
                          barHeight: 3,
                          thumbRadius: 5,
                          thumbGlowRadius: 8,
                          onDragStart: (d) => c.onSeekStart(d.seconds),
                          onDragUpdate: (d) => c.seekPosition.value = d.seconds,
                          onSeek: (ms) => c
                            ..hoverDx = null
                            ..position.value = ms ~/ 1000
                            ..onSeekEnd()
                            ..seekTo(Duration(milliseconds: ms)),
                        );
                }),
              ),
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: tiny
                      ? 4
                      : compact
                      ? 10
                      : 20,
                ),
                child: Row(
                  children: [
                    StreamBuilder<bool>(
                      stream: player?.stream.playing,
                      initialData: player?.state.playing,
                      builder: (context, s) {
                        final playing = ready && (s.data ?? false);
                        return IconButton.filled(
                          tooltip: playing ? '暂停 (Space)' : '播放 (Space)',
                          onPressed: ready ? c.onDoubleTapCenter : widget.start,
                          style: IconButton.styleFrom(
                            backgroundColor: scheme.primaryContainer,
                            foregroundColor: scheme.onPrimaryContainer,
                            minimumSize: const Size(36, 36),
                            fixedSize: const Size(36, 36),
                            padding: EdgeInsets.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: Icon(
                            playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 21,
                          ),
                        );
                      },
                    ),
                    if (next && !tiny)
                      command('下一集', Icons.skip_next, () {
                        widget.intro.nextPlay();
                      }),
                    if (!tiny)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Obx(() {
                          final total = c.duration.value;
                          return Text(
                            total > 0
                                ? '${DurationUtils.formatDuration(c.progress)}  /  ${DurationUtils.formatDuration(total)}'
                                : '--:--',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          );
                        }),
                      ),
                    Obx(() {
                      final v = c.volume.value;
                      return command(
                        v > 0 ? '静音' : '取消静音',
                        v > 0
                            ? Icons.volume_up_outlined
                            : Icons.volume_off_outlined,
                        ready
                            ? () {
                                if (v > 0) _restore = v;
                                c.setVolume(
                                  v > 0 ? 0 : _restore,
                                  showIndicator: false,
                                );
                              }
                            : null,
                      );
                    }),
                    if (wide)
                      SizedBox(
                        width: 88,
                        height: 34,
                        child: Obx(
                          () => Slider(
                            value: c.volume.value.clamp(0.0, 1.0),
                            onChanged: ready
                                ? (v) => c.setVolume(v, showIndicator: false)
                                : null,
                          ),
                        ),
                      ),
                    const Spacer(),
                    if (ready)
                      Obx(
                        () => command(
                          c.enableShowDanmaku.value ? '关闭弹幕' : '开启弹幕',
                          c.enableShowDanmaku.value
                              ? Icons.subtitles
                              : Icons.subtitles_off_outlined,
                          c.toggleDanmaku,
                        ),
                      ),
                    if (!detail.isFileSource && ready && !tiny)
                      if (wide)
                        TextButton.icon(
                          onPressed: detail.showShootDanmakuSheet,
                          icon: const Icon(Icons.edit_outlined, size: 16),
                          label: const Text(
                            '发条弹幕吧',
                            style: TextStyle(fontSize: 13),
                          ),
                          style: TextButton.styleFrom(
                            foregroundColor: scheme.onSurfaceVariant,
                            backgroundColor: scheme.surfaceContainerHigh,
                            minimumSize: const Size(180, 32),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(5),
                            ),
                          ),
                        )
                      else
                        command(
                          '发弹幕',
                          Icons.edit_outlined,
                          detail.showShootDanmakuSheet,
                        ),
                    const Spacer(),
                    if (!compact && ready && !detail.isFileSource)
                      videoQualityMenu(detail, c),
                    if (!tiny && ready)
                      PopupMenuButton<double>(
                        tooltip: '播放速度',
                        initialValue: c.playbackSpeed,
                        onSelected: c.setPlaybackSpeed,
                        itemBuilder: (_) => [
                          for (final rate in [
                            .5,
                            .75,
                            1.0,
                            1.25,
                            1.5,
                            1.75,
                            2.0,
                            3.0,
                          ])
                            PopupMenuItem(value: rate, child: Text('$rate×')),
                        ],
                        child: SizedBox(
                          width: 52,
                          height: 36,
                          child: Center(
                            child: Text(
                              '${c.playbackSpeed}×',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (ready)
                      command('更多播放控件', Icons.tune, () {
                        widget.tools.value = !widget.tools.value;
                        c.controls = widget.tools.value;
                      }),
                    if (!tiny && ready)
                      command(
                        '小窗播放',
                        Icons.picture_in_picture_alt_outlined,
                        c.toggleDesktopPip,
                      ),
                    command(
                      '全屏 (F)',
                      Icons.fullscreen,
                      () => c.triggerFullScreen(status: true),
                    ),
                  ],
                ),
              ),
            ],
          );
        });
      },
    );
  }
}
