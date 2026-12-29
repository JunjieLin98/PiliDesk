import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

/// Control native completions without a platform texture.
class ControlledPlayer extends Fake implements Player {
  @override
  final state = PlayerState();
  final ticks = StreamController<Duration>.broadcast(sync: true);
  @override
  late final stream = PlayerStream(
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    ticks.stream,
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
    const Stream.empty(),
  );
  final calls = <String>[];
  Completer<void>? waitOpen, waitSeek;
  String? active;
  @override
  bool disposed = false;

  void _use(String operation) {
    if (disposed) fail('Native call $operation after disposal');
    calls.add(operation);
  }

  @override
  Future<void> open(
    Playable playable, {
    bool play = true,
    bool synchronized = true,
  }) async {
    final item = playable as Media;
    final name = Uri.parse(item.uri).pathSegments.last;
    _use('open:$name');
    await waitOpen?.future;
    active = item.uri;
    state
      ..position = item.start ?? Duration.zero
      ..completed = false
      ..playing = play;
  }

  @override
  Future<void> seek(Duration duration, {bool synchronized = true}) async {
    final ms = duration.inMilliseconds;
    _use('seek:$ms');
    await waitSeek?.future;
    state
      ..position = duration
      ..completed = false;
  }

  @override
  Future<void> play({bool synchronized = true}) {
    _use('play');
    state.playing = true;
    return Future.value();
  }

  @override
  Future<void> pause({bool synchronized = true}) {
    _use('pause');
    state.playing = false;
    return Future.value();
  }

  @override
  Future<void> setSubtitleTrack(
    SubtitleTrack track, {
    bool synchronized = true,
  }) {
    _use('subtitle');
    return Future.value();
  }

  @override
  Future<void> dispose() {
    _use('dispose');
    disposed = true;
    return ticks.close();
  }
}
