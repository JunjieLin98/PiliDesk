import 'dart:async';

import 'package:PiliPlus/tcp/live.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class RecordingSocketSink extends Fake implements WebSocketSink {
  int closeCount = 0;
  final sent = <dynamic>[];
  @override
  void add(dynamic data) => sent.add(data);
  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    closeCount++;
  }
}

class PendingSocket extends Fake implements WebSocketChannel {
  final readyGate = Completer<void>();
  final incoming = StreamController<dynamic>();
  final recordingSink = RecordingSocketSink();
  @override
  Future<void> get ready => readyGate.future;
  @override
  Stream<dynamic> get stream => incoming.stream;
  @override
  WebSocketSink get sink => recordingSink;
}

class Fixture {
  final channels = <PendingSocket>[];
  final errors = <String>[];
  late final stream = LiveMessageStream(
    streamToken: 'fixture',
    roomId: 123,
    uid: 0,
    servers: ['wss://first.fixture.invalid', 'wss://second.fixture.invalid'],
    channelFactory: (_) {
      final channel = PendingSocket();
      channels.add(channel);
      return channel;
    },
    onConnectionError: errors.add,
  );
  void dispose() => stream.close();
}

Future<void> tick() => Future<void>.delayed(Duration.zero);
void main() {
  test(
    'failed candidate closes once and successful fallback sends auth',
    () async {
      final f = Fixture();
      addTearDown(f.dispose);
      final pending = f.stream.init();
      f.channels[0].readyGate.completeError(StateError('first failed'));
      await tick();
      expect(f.channels, hasLength(2));
      final failedClosed = f.channels[0].recordingSink.closeCount;
      f.channels[1].readyGate.complete();
      await pending;
      expect(f.channels[1].recordingSink.sent, hasLength(1));
      expect(failedClosed, 1);
      expect(f.errors, isEmpty);
      f.stream.close();
      expect(f.channels[1].recordingSink.closeCount, 1);
    },
  );
  test('close while ready pending closes candidate immediately and late success cannot authenticate', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    final pending = f.stream.init();
    f.stream.close();
    final closedImmediately = f.channels[0].recordingSink.closeCount;
    f.channels[0].readyGate.complete();
    await pending;
    expect(closedImmediately, 1);
    expect(f.channels, hasLength(1));
    expect(f.channels[0].recordingSink.closeCount, 1);
    expect(f.channels[0].recordingSink.sent, isEmpty);
    expect(f.errors, isEmpty);
  });
  test('late failed ready after close never tries another server or displays error', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    final pending = f.stream.init();
    f.stream.close();
    f.channels[0].readyGate.completeError(StateError('late failure'));
    await tick();
    if (f.channels.length > 1) {
      f.channels[1].readyGate.completeError(StateError('wrong fallback'));
    }
    await pending;
    expect(f.channels, hasLength(1));
    expect(f.channels[0].recordingSink.closeCount, 1);
    expect(f.errors, isEmpty);
  });
  test(
    'all failed channels close and stream becomes inactive with one error',
    () async {
      final f = Fixture();
      addTearDown(f.dispose);
      final pending = f.stream.init();
      f.channels[0].readyGate.completeError(StateError('first failed'));
      await tick();
      f.channels[1].readyGate.completeError(StateError('second failed'));
      await pending;
      expect(f.channels.map((c) => c.recordingSink.closeCount), [1, 1]);
      expect(f.stream.active, isFalse);
      expect(f.errors, hasLength(1));
    },
  );
  test('duplicate init never starts a second connection', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    final a = f.stream.init();
    final b = f.stream.init();
    final created = f.channels.length;
    for (final c in f.channels) {
      c.readyGate.complete();
    }
    await Future.wait([a, b]);
    expect(created, 1);
    expect(f.channels[0].recordingSink.sent, hasLength(1));
  });
  test('close resolves init without waiting for readiness and ignores a later error', () async {
    final f = Fixture();
    addTearDown(f.dispose);
    final pending = f.stream.init();
    f.stream.close();
    await pending.timeout(const Duration(seconds: 1));
    expect(f.channels[0].recordingSink.closeCount, 1);
    f.channels[0].readyGate.completeError(
      StateError('late failure after stop'),
    );
    await tick();
    expect(f.channels, hasLength(1));
    expect(f.errors, isEmpty);
  });
}
