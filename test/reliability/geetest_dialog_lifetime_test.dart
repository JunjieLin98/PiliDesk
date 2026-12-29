import 'dart:async';
import 'dart:convert';

import 'package:PiliPlus/pages/login/geetest/geetest_dialog_lifetime.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('provider strings round-trip as inert JS/inline HTML literals', () {
    for (final value in [
      'a\'b"c\\d',
      'a\nb\rc\u2028d\u2029e',
      '</script><img src=x onerror=fixture>',
      '<!-- & callback=fixture',
    ]) {
      final literal = geetestJsLiteral(value);
      expect(jsonDecode(literal), value);
      expect(literal, isNot(contains('<')));
      expect(literal, isNot(contains('>')));
      expect(literal, isNot(contains('&')));
      expect(literal, isNot(contains('\u2028')));
      expect(literal, isNot(contains('\u2029')));
    }
  });

  test('configuration gt stays a single query field and HTML attribute', () {
    const input = 'fixture&callback=other#fragment"<>\'\\';
    final url =
        '${geetestConfigPrefix('https://api.geetest.com/gettype.php', input)}123';
    final uri = Uri.parse(url);
    expect(uri.queryParameters, {'gt': input, 'callback': 'geetest_123'});
    expect(uri.fragment, isEmpty);
    final attribute = geetestHtmlAttribute(url);
    expect(attribute, contains('&amp;callback=geetest_123'));
    expect(attribute, isNot(contains('"')));
    expect(attribute, isNot(contains('<')));
  });

  testWidgets('polling is single-flight and finish suppresses late fallback', (
    tester,
  ) async {
    final lifetime = GeetestDialogLifetime();
    final gate = Completer<void>();
    var probes = 0, fallbacks = 0, accepted = 0;
    final active = lifetime.start(
      probe: (current) async {
        probes++;
        await gate.future;
        if (current()) accepted++;
      },
      fallback: (_) async {
        fallbacks++;
      },
    );
    await tester.pump(const Duration(seconds: 1));
    expect(probes, 1);
    expect(active(), isTrue);
    expect(lifetime.finish(), isTrue);
    expect(lifetime.finish(), isFalse);
    expect(active(), isFalse);
    gate.complete();
    await tester.pump(const Duration(seconds: 20));
    expect([probes, fallbacks, accepted], [1, 0, 0]);
  });

  testWidgets(
    'replacing browser invalidates previous in-flight probe and timer',
    (tester) async {
      final lifetime = GeetestDialogLifetime();
      final prior = Completer<void>();
      var stale = 0, currentProbes = 0, oldFallback = 0, newFallback = 0;
      final old = lifetime.start(
        probe: (current) async {
          await prior.future;
          if (current()) stale++;
        },
        fallback: (_) async {
          oldFallback++;
        },
      );
      await tester.pump(const Duration(seconds: 1));
      final current = lifetime.start(
        probe: (_) async {
          currentProbes++;
        },
        fallback: (_) async {
          newFallback++;
        },
      );
      prior.complete();
      expect(old(), isFalse);
      expect(current(), isTrue);
      await tester.pump(const Duration(seconds: 6));
      expect(stale, 0);
      expect(oldFallback, 0);
      expect(newFallback, 1);
      expect(currentProbes, greaterThan(0));
      lifetime.finish();
      await tester.pump(const Duration(seconds: 10));
      expect(newFallback, 1);
    },
  );

  testWidgets('provider errors do not leak async exceptions or lock polling', (
    tester,
  ) async {
    final lifetime = GeetestDialogLifetime();
    var probes = 0;
    lifetime.start(
      probe: (_) {
        probes++;
        return Future<void>.error(StateError('fixture unavailable'));
      },
      fallback: (_) => Future<void>.error(StateError('fixture unavailable')),
    );
    await tester.pump(const Duration(seconds: 6));
    expect(probes, greaterThan(1));
    expect(tester.takeException(), isNull);
    lifetime.finish();
  });
}
