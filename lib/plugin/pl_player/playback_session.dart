/// Exactly one route owns the shared native handle. A route can select the
/// same CID repeatedly, and can reload its source without changing its CID.
final class PlaybackQueue {
  PlaybackSession? _owner;
  Future<void> _tail = Future.value();
  bool _closed = false;

  PlaybackSource? get source => _owner?.source;
  bool get processing => source?._opening ?? false;
  bool get ready => !processing && source?.ready == true;

  PlaybackSession claim({void Function()? onRelease}) {
    final session = PlaybackSession._(this, onRelease);
    if (!_closed) {
      _owner?.release();
      _owner = session;
    }
    return session;
  }

  Future<void> _enqueue(Future<void> Function() action) {
    final operation = _tail.then((_) => action());
    // The caller observes this operation's error. A failed open must not
    // prevent the next owner from opening, or the last owner from disposing.
    _tail = operation.catchError((Object _) {});
    return operation;
  }

  Future<void> close(Future<void> Function() dispose) {
    if (_closed) return _tail;
    _closed = true;
    _owner?.release();
    return _enqueue(dispose);
  }
}

final class PlaybackSession {
  PlaybackSession._(this._queue, this._onRelease);
  final PlaybackQueue _queue;
  final void Function()? _onRelease;
  PlaybackSource? _source;
  Object? _selection;
  bool querying = false;

  PlaybackSource? get source => _source;
  bool get active => identical(_queue._owner, this);

  // The episode's CID may itself require an asynchronous lookup.
  Object select() => _selection = Object();
  bool selected(Object token) => active && identical(token, _selection);

  Future<void> open(Future<void> Function(PlaybackSource) action) {
    if (!active) return Future.value();
    final target = _source = PlaybackSource._(this);
    return target.run(() async {
      try {
        await action(target);
      } finally {
        target._opening = false;
      }
    });
  }

  void release() {
    if (!active) return;
    _queue._owner = null;
    _onRelease?.call();
  }
}

final class PlaybackSource {
  PlaybackSource._(this._session);
  final PlaybackSession _session;
  bool _opening = true;
  bool _ready = false;
  bool get ready => _ready;
  set ready(bool value) {
    _ready = value;
    _opening = false;
  }

  bool get active => _session.active && identical(_session.source, this);

  // mpv may emit a final pre-seek position after accepting a seek. Publish
  // the user's intent immediately, then wait briefly for matching feedback.
  // Do not pin a stalled/failed seek forever, or compare progress with max().
  Object? _seek;
  Duration? _target;
  bool _awaitingSeek = false;
  Duration _tolerance = const Duration(seconds: 2);
  final _elapsed = Stopwatch();

  Object expectPosition(Duration target, {Duration? previous}) {
    final priorIntent = _target;
    _target = target;
    _awaitingSeek = previous != null;
    // A two-second tolerance alone accepts the old sample after a short seek.
    // A queued prior seek can also arrive after the new native acknowledgement.
    // Bound the tolerance by the closest known superseded playhead or intent.
    if (previous == null) {
      _tolerance = const Duration(seconds: 2);
    } else {
      var distance = (target - previous).abs().inMilliseconds;
      if (priorIntent != null) {
        final priorDistance = (target - priorIntent).abs().inMilliseconds;
        if (priorDistance < distance) distance = priorDistance;
      }
      _tolerance = Duration(milliseconds: (distance ~/ 2).clamp(50, 2000));
    }
    _elapsed
      ..reset()
      ..start();
    return _seek = Object();
  }

  bool latest(Object token) => active && identical(_seek, token);

  void acknowledgePosition(Object token) {
    if (!latest(token)) return;
    _awaitingSeek = false;
    if (_target != null) {
      _elapsed
        ..reset()
        ..start();
    }
  }

  bool acceptPosition(Duration value) {
    if (!active || !ready) return false;
    final target = _target;
    if (target != null &&
        (_awaitingSeek || (value - target).abs() > _tolerance) &&
        _elapsed.elapsed < const Duration(seconds: 2)) {
      return false;
    }
    _target = null;
    _awaitingSeek = false;
    _elapsed.stop();
    return true;
  }

  /// Serialize all operations which can move the native playhead or replace
  /// its source. In-flight operations finish before a subsequent open/dispose.
  Future<void> run(
    Future<void> Function() action, {
    bool beforeHandoff = false,
  }) {
    if (!active) return Future.value();
    return _session._queue._enqueue(() async {
      // Only a pause already enqueued by a departing page should finish
      // before the next open. Never do this for play, seek or callbacks.
      if (active || beforeHandoff) await action();
    });
  }
}
