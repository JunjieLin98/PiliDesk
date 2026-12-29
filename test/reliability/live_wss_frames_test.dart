import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/tcp/live.dart';
import 'package:flutter_test/flutter_test.dart';

import 'live_wss_lifecycle_test.dart' show Fixture;

Uint8List frame(List<int> body, {int op = 5, int version = 0}) =>
    Uint8List.fromList([
      ...PackageHeader(
        protocolVer: version,
        operationCode: op,
        seq: 1,
      ).toBytes(body.length),
      ...body,
    ]);

Uint8List event(String label) => frame(utf8.encode('{"cmd":"$label"}'));
Uint8List compressed(String label) =>
    frame(zlib.encode(event(label)), version: 2);

void main() {
  testWidgets('pending first server times out and next server authenticates', (
    tester,
  ) async {
    final f = Fixture();
    addTearDown(f.dispose);
    final pending = f.stream.init();
    await tester.pump(const Duration(seconds: 11));
    final count = f.channels.length;
    if (count == 2) {
      f.channels[1].readyGate.complete();
      await tester.pump();
    }
    final firstClosed = f.channels[0].recordingSink.closeCount;
    final sent = count == 2 ? f.channels[1].recordingSink.sent.length : 0;
    f.stream.close();
    await pending;
    f.channels[0].readyGate.completeError(StateError('late first server'));
    await tester.pump();
    expect(count, 2);
    expect(firstClosed, 1);
    expect(sent, 1);
    expect(f.errors, isEmpty);
  });

  testWidgets('close cancels pending connection timeout without fallback', (
    tester,
  ) async {
    final f = Fixture();
    addTearDown(f.dispose);
    final pending = f.stream.init();
    f.stream.close();
    await pending;
    await tester.pump(const Duration(seconds: 11));
    expect(f.channels, hasLength(1));
    expect(f.channels.single.recordingSink.closeCount, 1);
    expect(f.errors, isEmpty);
  });

  test('all concatenated compressed frames are delivered exactly once', () {
    final f = Fixture();
    addTearDown(f.dispose);
    final events = <String>[];
    f.stream.addEventListener((o) => events.add(o['cmd'] as String));
    f.stream.onData(
      Uint8List.fromList([...compressed('one'), ...compressed('two')]),
    );
    expect(events, ['one', 'two']);
  });

  test('heartbeat response cannot hide a following event', () {
    final f = Fixture();
    addTearDown(f.dispose);
    final events = <String>[];
    f.stream.addEventListener((o) => events.add(o['cmd'] as String));
    f.stream.onData(
      Uint8List.fromList([
        ...frame([0, 0, 0, 1], op: 3, version: 1),
        ...event('next'),
      ]),
    );
    expect(events, ['next']);
  });

  test('invalid JSON frame cannot hide a later valid event', () {
    final f = Fixture();
    addTearDown(f.dispose);
    final events = <String>[];
    f.stream.addEventListener((o) => events.add(o['cmd'] as String));
    f.stream.onData(
      Uint8List.fromList([...frame(utf8.encode('{broken')), ...event('next')]),
    );
    expect(events, ['next']);
  });

  test('invalid compressed frame cannot hide a later valid event', () {
    final f = Fixture();
    addTearDown(f.dispose);
    final events = <String>[];
    f.stream.addEventListener((o) => events.add(o['cmd'] as String));
    f.stream.onData(
      Uint8List.fromList([
        ...frame([0, 1, 2], version: 2),
        ...event('next'),
      ]),
    );
    expect(events, ['next']);
  });
}
