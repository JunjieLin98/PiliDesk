import 'dart:async';

import 'package:PiliPlus/pages/audio/base_controller.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:media_kit/media_kit.dart';

class QuietStream extends Fake implements PlayerStream {
  @override
  Stream<Duration> get position => const Stream.empty();
  @override
  Stream<Duration> get duration => const Stream.empty();
  @override
  Stream<bool> get playing => const Stream.empty();
  @override
  Stream<bool> get buffering => const Stream.empty();
  @override
  Stream<bool> get completed => const Stream.empty();
}

class FixturePlayer extends Fake implements Player {
  final List<String> events = [];
  Completer<void>? openGate;
  Completer<void>? openStarted;
  @override
  final state = PlayerState();
  @override
  final stream = QuietStream();
  @override
  Future<void> open(
    Playable playable, {
    bool play = true,
    bool synchronized = true,
  }) async {
    events.add('open:${(playable as Media).uri}');
    openStarted?.complete();
    await openGate?.future;
  }

  @override
  Future<void> play({bool synchronized = true}) async {
    events.add('play');
  }

  @override
  Future<void> pause({bool synchronized = true}) async {
    events.add('pause');
  }

  @override
  Future<void> dispose() async {
    events.add('dispose');
  }
}

class FixtureController extends GetxController
    with
        GetSingleTickerProviderStateMixin,
        BlockConfigMixin,
        BlockMixin,
        BaseAudioController<int> {
  FixtureController(this.factory, {this.configurator}) {
    animController = AnimationController(vsync: const TestVSync());
  }
  final Future<FixturePlayer> Function() factory;
  final Future<void> Function(Player)? configurator;
  @override
  bool get isUgc => true;
  @override
  bool get isFileSource => true;
  @override
  bool get enableBlock => false;
  @override
  Future<Player> createAudioPlayer() => factory();
  @override
  Future<void> configureAudioPlayer(Player current) async {
    await configurator?.call(current);
  }

  @override
  bool playNext() => false;
  @override
  bool playPrev() => false;
  @override
  void playIndex(int index) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'creation failure does not permanently suppress subsequent audio',
    () async {
      final p = FixturePlayer();
      var attempts = 0;
      final c = FixtureController(() async {
        if (++attempts == 1) throw StateError('fixture failure');
        return p;
      });
      addTearDown(c.onClose);
      await c.onOpenMedia('https://example.com/a').catchError((Object _) {});
      await c.onOpenMedia('https://example.com/b');
      expect(attempts, 2);
      expect(p.events, ['open:https://example.com/b', 'play']);
    },
  );
  test(
    'newer open during player creation wins without duplicate native creation',
    () async {
      final p = FixturePlayer(), creation = Completer<FixturePlayer>();
      final c = FixtureController(() => creation.future);
      addTearDown(c.onClose);
      final first = c.onOpenMedia('https://example.com/a');
      final last = c.onOpenMedia('https://example.com/b');
      creation.complete(p);
      await Future.wait([first, last]);
      expect(p.events, ['open:https://example.com/b', 'play']);
    },
  );
  test('close during native open suppresses late autoplay and defers native disposal', () async {
    final p = FixturePlayer()
      ..openGate = Completer<void>()
      ..openStarted = Completer<void>();
    final c = FixtureController(() async => p);
    final pending = c.onOpenMedia('https://example.com/a');
    await p.openStarted!.future;
    c.onClose();
    expect(p.events, ['open:https://example.com/a']);
    p.openGate!.complete();
    await pending;
    await Future<void>.delayed(Duration.zero);
    expect(p.events, ['open:https://example.com/a', 'dispose']);
  });
  test(
    'configuration failure releases local player and allows retry',
    () async {
      final first = FixturePlayer(), second = FixturePlayer();
      var count = 0;
      final c = FixtureController(
        () async => ++count == 1 ? first : second,
        configurator: (player) async {
          if (identical(player, first)) throw StateError('fixture config');
        },
      );
      addTearDown(c.onClose);
      await c.onOpenMedia('https://example.com/a');
      expect(first.events, ['dispose']);
      await c.onOpenMedia('https://example.com/b');
      expect(second.events, ['open:https://example.com/b', 'play']);
    },
  );
  test('close during creation releases late native player', () async {
    final fixture = FixturePlayer(),
        creation = Completer<FixturePlayer>(),
        started = Completer<void>();
    final c = FixtureController(() {
      started.complete();
      return creation.future;
    });
    final pending = c.onOpenMedia('https://example.com/a');
    await started.future;
    c.onClose();
    creation.complete(fixture);
    await pending;
    expect(fixture.events, ['dispose']);
  });
}
