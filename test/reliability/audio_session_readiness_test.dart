import 'dart:async';

import 'package:PiliPlus/services/audio_session.dart';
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
}
