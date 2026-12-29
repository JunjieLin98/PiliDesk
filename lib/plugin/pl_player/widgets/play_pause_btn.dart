import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';

class PlayOrPauseButton extends StatefulWidget {
  final PlPlayerController plPlayerController;

  const PlayOrPauseButton({
    super.key,
    required this.plPlayerController,
  });

  @override
  PlayOrPauseButtonState createState() => PlayOrPauseButtonState();
}

class PlayOrPauseButtonState extends State<PlayOrPauseButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller;
  @override
  void initState() {
    super.initState();
    controller = AnimationController(
      vsync: this,
      value: widget.plPlayerController.playerStatus.isPlaying ? 1 : 0,
      duration: const Duration(milliseconds: 200),
    );
    widget.plPlayerController.addStatusLister(_onStatus);
  }

  @override
  void didUpdateWidget(PlayOrPauseButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.plPlayerController != oldWidget.plPlayerController) {
      oldWidget.plPlayerController.removeStatusLister(_onStatus);
      widget.plPlayerController.addStatusLister(_onStatus);
      _onStatus(widget.plPlayerController.playerStatus);
    }
  }

  void _onStatus(PlayerStatus status) {
    if (!mounted) return;
    if (status.isPlaying) {
      controller.forward();
    } else {
      controller.reverse();
    }
    setState(() {});
  }

  @override
  void dispose() {
    widget.plPlayerController.removeStatusLister(_onStatus);
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 42,
      height: 34,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.plPlayerController.onDoubleTapCenter,
        child: Center(
          child: AnimatedIcon(
            semanticLabel: widget.plPlayerController.playerStatus.isPlaying
                ? '暂停'
                : '播放',
            progress: controller,
            icon: AnimatedIcons.play_pause,
            color: Colors.white,
            size: 20,
          ),
        ),
      ),
    );
  }
}
