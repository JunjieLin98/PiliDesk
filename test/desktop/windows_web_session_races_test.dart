import 'dart:async';

import 'package:PiliPlus/desktop/windows/web_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'profile cookie writes serialize instead of interleaving accounts',
    () async {
      final log = <String>[];
      final gate = Completer<void>();
      final started = Completer<void>();
      final session = WindowsWebSession<int>(
        create: () async => 1,
        prime: (_) async {},
      );
      await session.open();
      final a = session.ifActive((_) async {
        log.add('A starts');
        started.complete();
        await gate.future;
        log.add('A ends');
      });
      await started.future;
      final b = session.ifActive((_) async {
        log.add('B');
      });
      await Future<void>.delayed(Duration.zero);
      gate.complete();
      await Future.wait([a, b]);
      expect(log, ['A starts', 'A ends', 'B']);
    },
  );

  test('page open waits for credential update and logout barrier', () async {
    final gate = Completer<void>(), started = Completer<void>();
    final session = WindowsWebSession<int>(
      create: () async => 1,
      prime: (_) async {},
    );
    await session.open();
    final update = session.ifActive((_) async {
      started.complete();
      await gate.future;
    });
    await started.future;
    var opened = false, loggedOut = false;
    final open = session.open().then((v) {
      opened = true;
      return v;
    });
    final logout = session.forLogout().then((v) {
      loggedOut = true;
      return v;
    });
    await Future<void>.delayed(Duration.zero);
    final earlyOpen = opened, earlyLogout = loggedOut;
    gate.complete();
    await Future.wait([update, open, logout]);
    expect(earlyOpen, isFalse);
    expect(earlyLogout, isFalse);
  });

  test(
    'failed update forces a clean prime before another page opens',
    () async {
      var primes = 0;
      final session = WindowsWebSession<int>(
        create: () async => 1,
        prime: (_) async {
          primes++;
        },
      );
      await session.open();
      await expectLater(
        session.ifActive((_) => Future.error(StateError('fixture'))),
        throwsStateError,
      );
      expect(await session.open(), 1);
      expect(primes, 2);
    },
  );
  test(
    'logout without runtime fails safely and later open freshly primes',
    () async {
      var available = false, primes = 0;
      final session = WindowsWebSession<int>(
        create: () async {
          if (!available) throw StateError('fixture unavailable');
          return 1;
        },
        prime: (_) async {
          primes++;
        },
      );
      await expectLater(
        session.clearOnLogout((_) async => fail('no profile')),
        throwsStateError,
      );
      available = true;
      expect(await session.open(), 1);
      expect(primes, 1);
    },
  );

  test('revision listener opening a page waits for queued clear', () async {
    final gate = Completer<void>(), started = Completer<void>();
    final log = <String>[];
    final session = WindowsWebSession<int>(
      create: () async => 1,
      prime: (_) async {
        log.add('prime');
      },
    );
    await session.open();
    Future<int>? page;
    session.revision.addListener(() {
      page = session.open().then((id) {
        log.add('open');
        return id;
      });
    });
    final clear = session.clearOnLogout((_) async {
      log.add('clear start');
      started.complete();
      await gate.future;
      log.add('clear end');
    });
    await started.future;
    await Future<void>.delayed(Duration.zero);
    gate.complete();
    await clear;
    expect(await page, 1);
    expect(log, ['prime', 'clear start', 'clear end', 'prime', 'open']);
  });
}
