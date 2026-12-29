import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart' show debugPrint;

/// A snapshot of the precise playback owner's volume controls.
class AudioDuckTarget {
  const AudioDuckTarget({
    required this.isCurrent,
    required this.isPlaying,
    required this.readVolume,
    required this.setVolume,
    this.readRevision,
  });

  final bool Function() isCurrent;
  final bool Function() isPlaying;
  final double Function() readVolume;
  final Future<void> Function(double) setVolume;
  final int Function()? readRevision;
}

class AudioSessionHandler {
  AudioSession? _session;
  Future<AudioSession?>? _initializing;
  Future<bool> _activation = Future.value(false);
  Future<void> Function()? _resume;
  int _resumeEpoch = 0;
  Future<void> _duckTail = Future.value();
  (AudioDuckTarget, double, double, int?)? _ducked;
  bool _disposed = false;
  StreamSubscription<AudioInterruptionEvent>? _interruptions;
  StreamSubscription<void>? _noisy;
  final Future<AudioSession> Function() _loadSession;
  final AudioDuckTarget? Function() _duckTarget;

  AudioSessionHandler({
    Future<AudioSession> Function()? loadSession,
    AudioDuckTarget? Function()? duckTarget,
  }) : _loadSession = loadSession ?? (() => AudioSession.instance),
       _duckTarget = duckTarget ?? _currentDuckTarget {
    unawaited(initSession());
  }

  Future<AudioSession?> _ensureSession() {
    if (_disposed) return Future.value(null);
    if (_session case final session?) return Future.value(session);
    return _initializing ??= _configure().whenComplete(() {
      _initializing = null;
    });
  }

  Future<AudioSession?> _configure() async {
    StreamSubscription<AudioInterruptionEvent>? interruptions;
    StreamSubscription<void>? noisy;
    try {
      final session = await _loadSession();
      if (_disposed) return null;
      await session.configure(const AudioSessionConfiguration.music());
      if (_disposed) return null;
      interruptions = session.interruptionEventStream.listen(_onInterrupted);
      noisy = session.becomingNoisyEventStream.listen((_) {
        if (_disposed) return;
        _resume = null;
        ++_resumeEpoch;
        videoPlayerServiceHandler?.onPause?.call() ??
            PlPlayerController.pauseIfExists();
      });
      _interruptions = interruptions;
      _noisy = noisy;
      return _session = session;
    } catch (error) {
      await interruptions?.cancel();
      await noisy?.cancel();
      debugPrint('Audio session initialization failed: ${error.runtimeType}');
      return null;
    }
  }

  Future<void> initSession() async {
    await _ensureSession();
  }

  Future<bool> setActive(bool active) {
    return _activation = _activation.then((_) async {
      try {
        final session = await _ensureSession();
        return !_disposed && session != null && await session.setActive(active);
      } catch (error) {
        debugPrint('Audio session activation failed: ${error.runtimeType}');
        return false;
      }
    });
  }

  Future<void> dispose() async {
    _disposed = true;
    _session = null;
    _resume = null;
    ++_resumeEpoch;
    _ducked = null;
    await _interruptions?.cancel();
    await _noisy?.cancel();
  }

  static AudioDuckTarget? _currentDuckTarget() {
    final player = PlPlayerController.instance;
    if (player == null) return null;
    final owner = PlPlayerController.playOwner;
    return AudioDuckTarget(
      isCurrent: () =>
          identical(player, PlPlayerController.instance) &&
          identical(owner, PlPlayerController.playOwner),
      isPlaying: () => player.playerStatus.isPlaying && !player.isMuted,
      readVolume: () => player.volume.value,
      setVolume: (volume) =>
          player.setVolume(volume, showIndicator: false, persist: false),
      readRevision: () => player.volumeRevision,
    );
  }

  Future<bool> _attempt(Future<void>? Function() operation) async {
    try {
      await operation();
      return true;
    } catch (error) {
      debugPrint('Audio interruption operation failed: ${error.runtimeType}');
      return false;
    }
  }

  void _handleDuck(bool begin) {
    final target = begin ? _duckTarget() : null;
    _duckTail = _duckTail.then((_) async {
      if (_disposed) return;
      if (begin) {
        if (_ducked != null ||
            target == null ||
            !target.isCurrent() ||
            !target.isPlaying()) {
          return;
        }
        final original = target.readVolume();
        if (!original.isFinite || original <= 0) return;
        final reduced = original * 0.5;
        final applied = _attempt(() => target.setVolume(reduced));
        final revision = target.readRevision?.call();
        if (await applied && !_disposed) {
          _ducked = (target, original, reduced, revision);
        }
      } else {
        final ducked = _ducked;
        _ducked = null;
        if (ducked == null) return;
        final (target, original, reduced, revision) = ducked;
        // Do not double a different player's volume or overwrite a manual
        // volume change made during the interruption.
        if (target.isCurrent() &&
            target.readRevision?.call() == revision &&
            (target.readVolume() - reduced).abs() < 0.000001) {
          await _attempt(() => target.setVolume(original));
        }
      }
    });
  }

  void _pauseOwner() {
    if (_resume != null) return;
    final epoch = ++_resumeEpoch;
    final service = videoPlayerServiceHandler;
    final isAudioPlaying = service?.isPlaying;
    if (isAudioPlaying != null) {
      final pause = service?.onPause;
      final play = service?.onPlay;
      if (pause != null && play != null && isAudioPlaying()) {
        final paused = _attempt(pause);
        _resume = () async {
          if (await paused &&
              !_disposed &&
              epoch == _resumeEpoch &&
              identical(service, videoPlayerServiceHandler) &&
              service?.onPlay == play &&
              service?.onPause == pause) {
            await _attempt(play);
          }
        };
      }
      return;
    }
    final player = PlPlayerController.instance;
    if (player != null && player.playerStatus.isPlaying) {
      final owner = PlPlayerController.playOwner;
      final paused = _attempt(() => player.pause(isInterrupt: true));
      _resume = () async {
        if (await paused &&
            !_disposed &&
            epoch == _resumeEpoch &&
            identical(player, PlPlayerController.instance) &&
            identical(owner, PlPlayerController.playOwner)) {
          await _attempt(player.play);
        }
      };
    }
  }

  void _onInterrupted(AudioInterruptionEvent event) {
    if (_disposed) return;
    switch (event.type) {
      case .duck:
        _handleDuck(event.begin);
      case .pause:
      case .unknown:
        if (event.begin) {
          _pauseOwner();
        } else {
          final resume = _resume;
          _resume = null;
          if (event.type == .pause && resume != null) {
            unawaited(resume());
          } else if (event.type == .unknown) {
            ++_resumeEpoch;
          }
        }
    }
  }
}
