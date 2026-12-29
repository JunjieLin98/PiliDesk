import 'dart:async';

import 'package:PiliPlus/services/audio_session.dart';
import 'package:PiliPlus/services/audio_handler.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:flutter/services.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';

class FixtureSession extends Fake implements AudioSession {
  final List<bool> activations = [];
  final ready = Completer<void>();
  var configurations = 0;
  final interruptions = StreamController<AudioInterruptionEvent>.broadcast();
  final noisy = StreamController<void>.broadcast();
  @override
  Stream<AudioInterruptionEvent> get interruptionEventStream =>
      interruptions.stream;
  @override
  Stream<void> get becomingNoisyEventStream => noisy.stream;
  @override
  Future<void> configure(AudioSessionConfiguration configuration) async {
    configurations++;
    await ready.future;
  }

  @override
  Future<bool> setActive(
    bool active, {
    AVAudioSessionSetActiveOptions? avAudioSessionSetActiveOptions,
    AndroidAudioFocusGainType? androidAudioFocusGainType,
    AndroidAudioAttributes? androidAudioAttributes,
    bool? androidWillPauseWhenDucked,
    AudioSessionConfiguration fallbackConfiguration =
        const AudioSessionConfiguration.music(),
  }) async {
    activations.add(active);
    return true;
  }

  Future<void> close() async {
    await interruptions.close();
    await noisy.close();
  }
}

class FixtureAudioService extends Fake implements VideoPlayerServiceHandler {
  int pauses = 0, plays = 0;
  @override
  late bool Function()? isPlaying = () => true;
  @override
  late Future<void>? Function()? onPlay = () async {
    plays++;
  };
  @override
  late Future<void>? Function()? onPause = () async {
    pauses++;
  };
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  test('activation can start while platform audio session configuration is pending', () async {
    const channel = MethodChannel('com.ryanheise.audio_session');
    final gate = Completer<void>();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'getConfiguration') await gate.future;
      return null;
    });
    addTearDown(
      () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    final handler = AudioSessionHandler();
    final activation = Future<bool>.sync(() => handler.setActive(true));
    gate.complete();
    expect(await activation, isA<bool>());
  });
  test('concurrent activation waits for one configuration and preserves latest order', () async {
    final fixture = FixtureSession();
    var loads = 0;
    final handler = AudioSessionHandler(
      loadSession: () async {
        loads++;
        return fixture;
      },
    );
    addTearDown(() async {
      await handler.dispose();
      await fixture.close();
    });
    final first = handler.setActive(true);
    final second = handler.setActive(false);
    await Future<void>.delayed(Duration.zero);
    expect(loads, 1);
    expect(fixture.configurations, 1);
    expect(fixture.activations, isEmpty);
    fixture.ready.complete();
    expect(await first, isTrue);
    expect(await second, isTrue);
    expect(fixture.activations, [true, false]);
  });

  test(
    'failed initialization is retryable and does not poison future activation',
    () async {
      final fixture = FixtureSession()..ready.complete();
      var loads = 0;
      final handler = AudioSessionHandler(
        loadSession: () async {
          if (++loads == 1) throw StateError('fixture failure');
          return fixture;
        },
      );
      addTearDown(() async {
        await handler.dispose();
        await fixture.close();
      });
      await handler.initSession();
      expect(await handler.setActive(true), isTrue);
      expect(loads, 2);
      expect(fixture.activations, [true]);
    },
  );

  test(
    'dispose during configuration prevents late subscription and activation',
    () async {
      final fixture = FixtureSession();
      final handler = AudioSessionHandler(loadSession: () async => fixture);
      addTearDown(fixture.close);
      final pending = handler.setActive(true);
      await Future<void>.delayed(Duration.zero);
      await handler.dispose();
      fixture.ready.complete();
      expect(await pending, isFalse);
      expect(fixture.activations, isEmpty);
      expect(fixture.interruptions.hasListener, isFalse);
      expect(fixture.noisy.hasListener, isFalse);
    },
  );
  test(
    'interruption resume cannot play a different current audio source',
    () async {
      final fixture = FixtureSession()..ready.complete();
      final handler = AudioSessionHandler(loadSession: () async => fixture);
      final a = FixtureAudioService(), b = FixtureAudioService();
      final previous = videoPlayerServiceHandler;
      addTearDown(() async {
        videoPlayerServiceHandler = previous;
        await handler.dispose();
        await fixture.close();
      });
      await handler.initSession();
      videoPlayerServiceHandler = a;
      fixture.interruptions.add(
        AudioInterruptionEvent(true, AudioInterruptionType.pause),
      );
      await Future<void>.delayed(Duration.zero);
      expect(a.pauses, 1);
      videoPlayerServiceHandler = b;
      fixture.interruptions.add(
        AudioInterruptionEvent(false, AudioInterruptionType.pause),
      );
      await Future<void>.delayed(Duration.zero);
      expect(a.plays, 0);
      expect(b.plays, 0);
    },
  );
  test('interruption resumes the exact still-current source once', () async {
    final fixture = FixtureSession()..ready.complete();
    final handler = AudioSessionHandler(loadSession: () async => fixture);
    final a = FixtureAudioService();
    final previous = videoPlayerServiceHandler;
    addTearDown(() async {
      videoPlayerServiceHandler = previous;
      await handler.dispose();
      await fixture.close();
    });
    await handler.initSession();
    videoPlayerServiceHandler = a;
    fixture.interruptions.add(
      AudioInterruptionEvent(true, AudioInterruptionType.pause),
    );
    fixture.interruptions.add(
      AudioInterruptionEvent(false, AudioInterruptionType.pause),
    );
    fixture.interruptions.add(
      AudioInterruptionEvent(false, AudioInterruptionType.pause),
    );
    await Future<void>.delayed(Duration.zero);
    expect(a.pauses, 1);
    expect(a.plays, 1);
  });
  for (final scenario in ['duplicate', 'manual', 'source switch']) {
    test(
      'duck lease preserves ownership and exact volume: $scenario',
      () async {
        final fixture = FixtureSession()..ready.complete();
        var volume = 0.8;
        var current = true;
        final applied = <double>[];
        final target = AudioDuckTarget(
          isCurrent: () => current,
          isPlaying: () => true,
          readVolume: () => volume,
          setVolume: (value) async {
            volume = value;
            applied.add(value);
          },
        );
        final handler = AudioSessionHandler(
          loadSession: () => Future.value(fixture),
          duckTarget: () => target,
        );
        addTearDown(() async {
          await handler.dispose();
          await fixture.close();
        });
        await handler.initSession();
        fixture.interruptions.add(
          AudioInterruptionEvent(true, AudioInterruptionType.duck),
        );
        fixture.interruptions.add(
          AudioInterruptionEvent(true, AudioInterruptionType.duck),
        );
        await Future<void>.delayed(Duration.zero);
        expect(applied, [0.4]);
        if (scenario == 'manual') volume = 0.25;
        if (scenario == 'source switch') current = false;
        fixture.interruptions.add(
          AudioInterruptionEvent(false, AudioInterruptionType.duck),
        );
        fixture.interruptions.add(
          AudioInterruptionEvent(false, AudioInterruptionType.duck),
        );
        await Future<void>.delayed(Duration.zero);
        expect(applied, scenario == 'duplicate' ? [0.4, 0.8] : [0.4]);
        expect(
          volume,
          scenario == 'duplicate'
              ? 0.8
              : scenario == 'manual'
              ? 0.25
              : 0.4,
        );
      },
    );
  }
  test(
    'changing callbacks on same service cannot resume a replacement source',
    () async {
      final fixture = FixtureSession()..ready.complete();
      final handler = AudioSessionHandler(
        loadSession: () => Future.value(fixture),
      );
      final service = FixtureAudioService();
      final previous = videoPlayerServiceHandler;
      addTearDown(() async {
        videoPlayerServiceHandler = previous;
        await handler.dispose();
        await fixture.close();
      });
      await handler.initSession();
      videoPlayerServiceHandler = service;
      fixture.interruptions.add(
        AudioInterruptionEvent(true, AudioInterruptionType.pause),
      );
      await Future<void>.delayed(Duration.zero);
      var replacementPlays = 0;
      service.onPlay = () async {
        replacementPlays++;
      };
      fixture.interruptions.add(
        AudioInterruptionEvent(false, AudioInterruptionType.pause),
      );
      await Future<void>.delayed(Duration.zero);
      expect(replacementPlays, 0);
      expect(service.plays, 0);
    },
  );
  test(
    'headphone disconnection cancels pending interruption autoresume',
    () async {
      final fixture = FixtureSession()..ready.complete();
      final handler = AudioSessionHandler(
        loadSession: () => Future.value(fixture),
      );
      final service = FixtureAudioService();
      final previous = videoPlayerServiceHandler;
      addTearDown(() async {
        videoPlayerServiceHandler = previous;
        await handler.dispose();
        await fixture.close();
      });
      await handler.initSession();
      videoPlayerServiceHandler = service;
      fixture.interruptions.add(
        AudioInterruptionEvent(true, AudioInterruptionType.pause),
      );
      await Future<void>.delayed(Duration.zero);
      fixture.noisy.add(null);
      await Future<void>.delayed(Duration.zero);
      fixture.interruptions.add(
        AudioInterruptionEvent(false, AudioInterruptionType.pause),
      );
      await Future<void>.delayed(Duration.zero);
      expect(service.plays, 0);
    },
  );
}
