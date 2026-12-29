import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/playback_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'A opening, B queued, A finishing cannot publish or clear B processing',
    () async {
      final queue = PlaybackQueue();
      final gate = Completer<void>();
      final opened = Completer<void>();
      final calls = <String>[];
      final a = queue.claim();
      final first = a.open((source) async {
        calls.add('A');
        opened.complete();
        await gate.future;
        if (source.active) calls.add('stale init');
      });
      await opened.future;
      final b = queue.claim();
      final finish = Completer<void>(), started = Completer<void>();
      final next = b.open((source) async {
        calls.add('B');
        started.complete();
        await finish.future;
        source.ready = true;
      });
      a.release();
      expect(queue.processing, isTrue);
      expect(calls, ['A']);
      gate.complete();
      await first;
      await started.future;
      expect(calls, ['A', 'B']);
      expect(queue.processing, isTrue);
      expect(queue.ready, isFalse);
      finish.complete();
      await next;
      expect(queue.processing, isFalse);
      expect(queue.ready, isTrue);
      expect(b.active, isTrue);
      await a.open(
        (_) async => fail('retired A must never acquire the player'),
      );
      expect(queue.source, same(b.source));
    },
  );

  test(
    'a pending seek cannot replay A after B or revive a released handle',
    () async {
      final queue = PlaybackQueue();
      final route = queue.claim();
      await route.open((s) async => s.ready = true);
      final calls = <String>[];
      final started = Completer<void>(), settled = Completer<void>();
      final old = route.source!;
      final seeking = old.run(() async {
        calls.add('seek');
        started.complete();
        await settled.future;
        if (old.active) calls.add('play');
      });
      await started.future;
      final skipped = old.run(() async => calls.add('queued stale'));
      final opened = route.open((s) async {
        calls.add('new source');
        s.ready = true;
      });
      expect(queue.processing, isTrue);
      settled.complete();
      await Future.wait([seeking, skipped, opened]);
      expect(calls, ['seek', 'new source']);
      final last = route.source!;
      await queue.close(() async => calls.add('dispose'));
      await last.run(() async => calls.add('use-after-free'));
      await queue.close(() async => calls.add('dispose again'));
      expect(calls, ['seek', 'new source', 'dispose']);
      expect(last.active, isFalse);
      expect(queue.ready, isFalse);
    },
  );

  test('dispose waits for the native call and drops queued work', () async {
    final queue = PlaybackQueue();
    final a = queue.claim();
    final entered = Completer<void>(), gate = Completer<void>();
    final calls = <String>[];
    final open = a.open((source) async {
      entered.complete();
      await gate.future;
      calls.add('returned');
      if (source.active) calls.add('stale callback');
    });
    await entered.future;
    final b = queue.claim();
    final next = b.open((_) async => calls.add('queued after close'));
    final dispose = queue.close(() async => calls.add('disposed'));
    expect(calls, isEmpty);
    expect(queue.processing, isFalse);
    gate.complete();
    await Future.wait([open, next, dispose]);
    expect(calls, ['returned', 'disposed']);
  });

  test(
    'failed commands release the queue and stale selection tokens never win',
    () async {
      final queue = PlaybackQueue();
      final route = queue.claim();
      final one = route.select();
      final two = route.select();
      expect(route.selected(one), isFalse);
      expect(route.selected(two), isTrue);
      await expectLater(
        route.open((s) async => throw StateError('offline')),
        throwsStateError,
      );
      expect(queue.processing, isFalse);
      await route.open((s) async => s.ready = true);
      expect(queue.ready, isTrue);
      route.release();
      expect(route.selected(two), isFalse);
      expect(queue.ready, isFalse);
    },
  );
}
