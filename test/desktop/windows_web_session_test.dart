import 'dart:async';

import 'package:PiliPlus/desktop/windows/web_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Home and cookie refresh do not start an unused browser', () async {
    var opens = 0;
    final session = WindowsWebSession<int>(
      create: () async => ++opens,
      prime: (_) async => fail('No guest page'),
    );
    await session.ifActive((_) async => fail('No browser created'));
    expect(opens, 0);
  });

  test(
    'concurrent pages wait for one profile and cookie initialization',
    () async {
      final ready = Completer<void>();
      final log = <String>[];
      final session = WindowsWebSession<int>(
        create: () async {
          log.add('create');
          return 42;
        },
        prime: (profile) async {
          log.add('prime $profile');
          await ready.future;
        },
      );
      final a = session.open();
      final b = session.open();
      final update = session.ifActive((id) async => log.add('refresh $id'));
      await Future<void>.delayed(Duration.zero);
      expect(log, ['create', 'prime 42']);
      ready.complete();
      expect(await Future.wait([a, b]), [42, 42]);
      await update;
      expect(log, ['create', 'prime 42', 'refresh 42']);
    },
  );

  test(
    'logout can reach an existing disk profile without repopulating it',
    () async {
      final session = WindowsWebSession<String>(
        create: () async => 'isolated',
        prime: (_) async => fail('Do not copy credentials on logout'),
      );
      expect(await session.forLogout(), 'isolated');
      var synced = false;
      await session.ifActive((_) async => synced = true);
      expect(synced, isTrue);
    },
  );

  test(
    'a failed open can be retried with no default-profile fallback',
    () async {
      var attempts = 0;
      final session = WindowsWebSession<int>(
        create: () async {
          if (++attempts == 1) throw StateError('unavailable');
          return attempts;
        },
        prime: (_) async {},
      );
      await expectLater(session.open(), throwsStateError);
      expect(await session.open(), 2);
      expect(await session.open(), 2);
    },
  );
}
