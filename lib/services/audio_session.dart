import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart' show debugPrint;

class AudioSessionHandler {
  AudioSession? _session;
  Future<AudioSession?>? _initializing;
  Future<bool> _activation = Future.value(false);
  bool _shouldResume = false;
  bool _disposed = false;
  StreamSubscription<AudioInterruptionEvent>? _interruptions;
  StreamSubscription<void>? _noisy;
  final Future<AudioSession> Function() _loadSession;

  AudioSessionHandler({Future<AudioSession> Function()? loadSession})
    : _loadSession = loadSession ?? (() => AudioSession.instance) {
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
    await _interruptions?.cancel();
    await _noisy?.cancel();
  }

  void _onInterrupted(AudioInterruptionEvent event) {
    if (_disposed) return;
    if (event.begin) {
      final player = PlPlayerController.instance;
      switch (event.type) {
        case .duck:
          if (player != null && player.playerStatus.isPlaying) {
            player.setVolume(player.volume.value * 0.5, showIndicator: false);
          }
        case .pause:
        case .unknown:
          final isAudioPlaying = videoPlayerServiceHandler?.isPlaying;
          if (isAudioPlaying != null) {
            if (isAudioPlaying()) {
              _shouldResume = true;
              videoPlayerServiceHandler?.onPause?.call();
            }
          } else if (player != null && player.playerStatus.isPlaying) {
            _shouldResume = true;
            player.pause(isInterrupt: true);
          }
      }
    } else {
      switch (event.type) {
        case .duck:
          final player = PlPlayerController.instance;
          player?.setVolume(player.volume.value * 2, showIndicator: false);
        case .pause:
          if (_shouldResume) {
            _shouldResume = false;
            videoPlayerServiceHandler?.onPlay?.call() ??
                PlPlayerController.instance?.play();
          }
        case .unknown:
      }
    }
  }
}
