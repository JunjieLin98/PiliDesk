import 'dart:async' show Timer, StreamSubscription, unawaited;
import 'dart:io' show Platform;

import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/playback_player.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:PiliPlus/services/shutdown_timer_service.dart'
    show shutdownTimerService;
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/video_utils.dart' show playerHeaders;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/widgets.dart'
    show AnimationController, TickerProvider, BuildContext;
import 'package:get/get.dart';
import 'package:media_kit/media_kit.dart';

mixin BaseAudioController<T>
    on GetxController, TickerProvider, BlockConfigMixin, BlockMixin {
  bool hasInit = false;
  bool _audioClosing = false;
  int _openGeneration = 0;
  Future<void> _openTail = Future.value();

  bool _isCurrent(int generation) =>
      !_audioClosing && !isClosed && generation == _openGeneration;

  @override
  Object? get blockPlaybackIdentity => _openGeneration;

  Future<void> _enqueue(Future<void> Function() action) {
    final task = _openTail.then((_) async {
      try {
        await action();
      } catch (error) {
        debugPrint('Audio playback operation failed: ${error.runtimeType}');
      }
    });
    _openTail = task;
    return task;
  }

  Future<void> _disposeAudioPlayer(Player current) async {
    try {
      await current.dispose();
    } catch (error) {
      debugPrint('Audio playback disposal failed: ${error.runtimeType}');
    }
  }

  @override
  Player? player;
  List<StreamSubscription>? subscriptions;

  int? index;
  List<T>? playlist;
  final audioItem = Rxn<T>();

  Duration? start;
  VideoDetailController? videoDetailController;

  late bool isDragging = false;
  final RxInt position = RxInt(0);
  final RxInt duration = RxInt(0);

  Timer? _statusTimer;
  double? _lastVolume;
  late double speed = 1.0;
  PlayerStatus playerStatus = .paused;
  late final RxDouble desktopVolume = RxDouble(Pref.desktopVolume);
  late final Rx<PlayRepeat> playMode = Pref.audioPlayMode.obs;
  late final AnimationController animController;

  void didChangeDependencies(BuildContext context) {}

  @override
  void onInit() {
    super.onInit();
    final args = Get.arguments;
    start = args['start'];
    if (args['heroTag'] case String heroTag) {
      try {
        videoDetailController = Get.find<VideoDetailController>(tag: heroTag);
      } catch (_) {}
    }

    videoPlayerServiceHandler
      ?..onPlay = onPlay
      ..onPause = onPause
      ..onSeek = onSeek
      ..onSkipToNext = playNext
      ..onSkipToPrevious = playPrev
      ..isPlaying = (() => player?.state.playing ?? false)
      ..hasEpisodes = (() => playlist != null && playlist!.length > 1);

    animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );

    if (shutdownTimerService.isActive) {
      shutdownTimerService
        ..onPause = onPause
        ..isPlaying = isPlaying;
    }
  }

  void setSpeed(double value) {
    if (player case final player?) {
      speed = value;
      player.setRate(value);
      updatePlaybackState();
    }
  }

  void toggleVolume() {
    if (_lastVolume == null) {
      _lastVolume = desktopVolume.value;
      setVolume(0, clearLastVolme: false);
    } else {
      setVolume(_lastVolume!);
    }
  }

  void setVolume(double volume, {bool clearLastVolme = true}) {
    if (clearLastVolme) {
      _lastVolume = null;
    }
    if (Platform.isWindows && player != null) {
      WindowsMedia.setVolume(
        player!,
        volume,
        applied: (v) => desktopVolume.value = v,
      );
    } else {
      desktopVolume.value = volume;
      player?.setVolume(volume * 100);
    }
  }

  void syncVolume([_]) {
    final volume = desktopVolume.value;
    if (Platform.isWindows) {
      PlPlayerController.instance?.setVolume(volume, showIndicator: false);
    } else {
      PlPlayerController.instance
        ?..volume.value = volume
        ..videoPlayerController?.setVolume(volume * 100);
    }
    GStorage.setting.put(SettingBoxKey.desktopVolume, volume.toPrecision(3));
  }

  void startStatusTimer() {
    _statusTimer?.cancel();
    _statusTimer = Timer(
      const Duration(milliseconds: 500),
      updatePlaybackState,
    );
  }

  void stopStatusTimer() {
    _statusTimer?.cancel();
    _statusTimer = null;
  }

  bool isPlaying() {
    return player?.state.playing ?? false;
  }

  Future<void> _changePlaying(bool playing) {
    final generation = _openGeneration;
    return _enqueue(() async {
      if (!_isCurrent(generation)) return;
      final current = player;
      if (current == null) return;
      if (playing) {
        await current.play();
      } else {
        await current.pause();
      }
      if (_isCurrent(generation) && identical(current, player)) {
        await audioSessionHandler?.setActive(playing);
      }
    });
  }

  Future<void> onPlay() => _changePlaying(true);

  Future<void> onPause() => _changePlaying(false);

  Future<void>? playOrPause() {
    if (player == null) return null;
    if (player!.state.playing) {
      return onPause();
    } else {
      return onPlay();
    }
  }

  @override
  Future<void>? onSeek(Duration duration) {
    updatePlaybackState(position: duration);
    return player?.seek(duration);
  }

  void updateCurrItem(T item) {
    audioItem.value = item;
  }

  bool? _grpcHeader;

  void _setMediaHeaderIfNeeded(bool grpc) {
    if (isFileSource || _grpcHeader == grpc) return;
    _grpcHeader = grpc;
    final (String userAgent, String? referer) = playerHeaders(grpc);
    player!.setMediaHeader(
      userAgent: userAgent,
      // mpv cannot clear referer option
      headers: {'Referer': ?referer},
    );
  }

  Future<void> onOpenMedia(String url, {bool grpc = true}) {
    if (_audioClosing || isClosed) return Future.value();
    final generation = ++_openGeneration;
    final resume = start;
    return _enqueue(() async {
      if (!_isCurrent(generation)) return;
      await _initPlayerIfNeeded();
      if (!_isCurrent(generation)) return;
      final current = player;
      if (current == null) return;
      _setMediaHeaderIfNeeded(grpc);
      await current.open(Media(url, start: resume), play: false);
      if (!_isCurrent(generation) || !identical(current, player)) return;
      await current.play();
      if (!_isCurrent(generation) || !identical(current, player)) return;
      start = null;
      await audioSessionHandler?.setActive(true);
    });
  }

  void updatePlaybackState({Duration? position, String? debugLabel}) {
    videoPlayerServiceHandler?.onUpdateState(
      playerStatus,
      false,
      false,
      position: position ?? player?.state.position ?? .zero,
      speed: speed,
      debugLabel: debugLabel,
    );
  }

  Future<Player> createAudioPlayer() => createPlaybackPlayer(
    options: {
      'volume': PlatformUtils.isDesktop
          ? (desktopVolume.value * 100).toString()
          : Pref.playerVolume.toString(),
      ...Pref.initBuffer(),
    },
  );

  Future<void> configureAudioPlayer(Player current) async {
    if (Platform.isWindows) {
      await WindowsMedia.setVolume(
        current,
        desktopVolume.value,
        applied: (v) => desktopVolume.value = v,
      );
    }
  }

  Future<void> _initPlayerIfNeeded() async {
    if (hasInit || _audioClosing || isClosed) return;
    assert(player == null && subscriptions == null);
    Player? created;
    try {
      created = await createAudioPlayer();
      if (_audioClosing || isClosed) return;
      await configureAudioPlayer(created);
      if (_audioClosing || isClosed) return;
      player = created;
      created = null;
    } finally {
      if (created != null) await _disposeAudioPlayer(created);
    }
    final current = player!;
    final stream = current.stream;
    bool active() => !_audioClosing && !isClosed && identical(current, player);
    subscriptions = [
      stream.position.listen((position) {
        if (!active()) return;
        if (isDragging) return;
        final seconds = position.inSeconds;
        if (seconds != this.position.value) {
          if (seconds == 0 && playerStatus.isPlaying) {
            updatePlaybackState(position: position);
          }
          this.position.value = seconds;
          videoDetailController?.playedTime = position;
        }
      }),
      stream.duration.listen((duration) {
        if (!active()) return;
        this.duration.value = duration.inSeconds;
      }),
      stream.playing.listen((playing) {
        if (!active()) return;
        if (playing) {
          animController.forward();
          playerStatus = .playing;
          stopStatusTimer();
          updatePlaybackState();
        } else {
          animController.reverse();
          playerStatus = .paused;
          startStatusTimer();
        }
      }),
      stream.buffering.listen((bool buffering) {
        if (!active()) return;
        if (!playerStatus.isCompleted) {
          stopStatusTimer();
          updatePlaybackState();
        }
      }),
      stream.completed.listen((completed) {
        if (!active()) return;
        videoDetailController?.playedTime = current.state.duration;
        if (completed) {
          playerStatus = .completed;
          startStatusTimer();
          if (shutdownTimerService.isWaiting) {
            shutdownTimerService.handleWaiting();
          } else {
            switch (playMode.value) {
              case .pause:
                break;
              case .listOrder:
                playNext();
                break;
              case .singleCycle:
                onPlay();
                break;
              case .listCycle:
                if (!playNext()) {
                  if (index != null && index != 0 && playlist != null) {
                    playIndex(0);
                  } else {
                    onPlay();
                  }
                }
                break;
              case .autoPlayRelated:
            }
          }
        }
      }),
    ];
    hasInit = true;
  }

  bool playPrev();

  bool playNext();

  void playIndex(int index);

  @override
  BlockConfigMixin get blockConfig => this;

  @override
  int get currPosInMilliseconds => player?.state.position.inMilliseconds ?? 0;

  @override
  int? get timeLength => player?.state.duration.inMilliseconds ?? 0;

  @override
  bool get autoPlay => true;

  @override
  bool get preInitPlayer => true;

  @override
  void onClose() {
    _audioClosing = true;
    ++_openGeneration;
    stopStatusTimer();
    shutdownTimerService
      ..onPause = null
      ..isPlaying = null
      ..reset();
    videoPlayerServiceHandler
      ?..onPlay = null
      ..onPause = null
      ..onSeek = null
      ..onSkipToNext = null
      ..onSkipToPrevious = null
      ..isPlaying = null
      ..hasEpisodes = null
      ..onVideoDetailDispose(hashCode.toString());
    subscriptions?.forEach((e) => e.cancel());
    subscriptions?.clear();
    subscriptions = null;
    final current = player;
    player = null;
    hasInit = false;
    if (current != null) {
      // Pending open or play operations own the native handle until completion.
      unawaited(_enqueue(() => _disposeAudioPlayer(current)));
    }
    animController.dispose();
    videoDetailController = null;
    super.onClose();
  }
}
