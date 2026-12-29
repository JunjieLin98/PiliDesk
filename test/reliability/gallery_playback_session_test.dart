import 'dart:async';

import 'package:PiliPlus/common/widgets/image_viewer/gallery_playback_session.dart';
import 'package:flutter_test/flutter_test.dart';

class FakePlayer {
  FakePlayer(this.id);
  final int id;
  String? source;
  bool disposed = false;
}

class Fixture {
  final events = <String>[];
  final players = <FakePlayer>[];
  Completer<void>? createGate, openGate, controllerGate;
  final creating = Completer<void>(),
      opening = Completer<void>(),
      configuring = Completer<void>();
  bool failCreate = false, failController = false;
  int changes = 0;
  late final session = GalleryPlaybackSession<FakePlayer, String>(
    createPlayer: () async {
      if (!creating.isCompleted) creating.complete();
      await createGate?.future;
      if (failCreate) {
        failCreate = false;
        throw StateError('synthetic create');
      }
      final p = FakePlayer(players.length + 1);
      players.add(p);
      events.add('create:${p.id}');
      return p;
    },
    createController: (p) async {
      events.add('controller:${p.id}');
      if (!configuring.isCompleted) configuring.complete();
      await controllerGate?.future;
      if (failController) {
        failController = false;
        throw StateError('synthetic controller');
      }
      return 'controller:${p.id}';
    },
    pause: (p) async {
      expect(p.disposed, isFalse);
      events.add('pause:${p.id}');
    },
    openPaused: (p, url) async {
      expect(p.disposed, isFalse);
      events.add('open-paused:$url');
      if (!opening.isCompleted) opening.complete();
      final gate = openGate;
      openGate = null;
      await gate?.future;
      p.source = url;
    },
    play: (p) async {
      expect(p.disposed, isFalse);
      events.add('play:${p.source}');
    },
    disposePlayer: (p) async {
      expect(p.disposed, isFalse, reason: 'never double dispose');
      p.disposed = true;
      events.add('dispose:${p.id}');
    },
    onChanged: () => changes++,
  );
}

void main() {
  test('controller creation failure releases native player and later retry succeeds', () async {
    final f = Fixture()..failController = true;
    await f.session.select('old');
    expect(f.players.single.disposed, isTrue);
    expect(f.session.visibleController, isNull);
    await f.session.select('new');
    expect(f.session.visibleController, 'controller:2');
    expect(f.events, contains('play:new'));
    await f.session.dispose();
  });
  test(
    'dispose during creation releases late player without creating controller',
    () async {
      final f = Fixture()..createGate = Completer<void>();
      final initial = f.session.select('old');
      await f.creating.future;
      final closed = f.session.dispose();
      f.createGate!.complete();
      await Future.wait([initial, closed]);
      expect(f.events, ['create:1', 'dispose:1']);
      expect(f.session.visibleController, isNull);
    },
  );
  test(
    'dispose during controller creation releases unretained player',
    () async {
      final f = Fixture()..controllerGate = Completer<void>();
      final initial = f.session.select('old');
      await f.configuring.future;
      final closed = f.session.dispose();
      f.controllerGate!.complete();
      await Future.wait([initial, closed]);
      expect(f.events, ['create:1', 'controller:1', 'dispose:1']);
      expect(f.session.visibleController, isNull);
    },
  );
  test(
    'switching to still image during open cannot play the previous live photo',
    () async {
      final gate = Completer<void>();
      final f = Fixture()..openGate = gate;
      final first = f.session.select('old');
      await f.opening.future;
      final changed = f.session.select(null);
      gate.complete();
      await Future.wait([first, changed]);
      expect(f.events.where((e) => e.startsWith('play:')), isEmpty);
      expect(f.session.visibleController, isNull);
      await f.session.dispose();
    },
  );
  test(
    'rapid live page switch serializes open and plays only latest',
    () async {
      final gate = Completer<void>();
      final f = Fixture()..openGate = gate;
      final first = f.session.select('old');
      await f.opening.future;
      final second = f.session.select('new');
      gate.complete();
      await Future.wait([first, second]);
      expect(f.events.where((e) => e.startsWith('play:')), ['play:new']);
      expect(f.session.visibleController, 'controller:1');
      await f.session.dispose();
    },
  );
  test(
    'dispose during open waits for native operation then releases once',
    () async {
      final gate = Completer<void>();
      final f = Fixture()..openGate = gate;
      final first = f.session.select('old');
      await f.opening.future;
      final closed = f.session.dispose();
      expect(f.players.single.disposed, isFalse);
      gate.complete();
      await Future.wait([first, closed]);
      await f.session.dispose();
      expect(f.events.where((e) => e.startsWith('play:')), isEmpty);
      expect(f.events.where((e) => e.startsWith('dispose:')), ['dispose:1']);
    },
  );
}
