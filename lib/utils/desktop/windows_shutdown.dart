import 'dart:async';

typedef ShutdownStep = Future<void> Function();

/// All Windows close sources share this barrier. A local deadline only stops
/// waiting. It must never cancel a file write or let a late future exit the app.
final class WindowsShutdown {
  WindowsShutdown({
    required ShutdownStep stopDownloads,
    required ShutdownStep stopPlayer,
    required ShutdownStep flush,
    required ShutdownStep close,
    required ShutdownStep exit,
    this.timeout = const Duration(seconds: 8),
  }) : _steps = [
         () async {
           await Future.wait([
             Future<void>.sync(stopDownloads),
             Future<void>.sync(stopPlayer),
           ]);
         },
         flush,
         close,
         exit,
       ];

  final Duration timeout;
  final List<ShutdownStep> _steps;
  int _stage = 0;
  Future<void>? _running;
  Future<bool>? _request;
  bool _started = false;
  bool get started => _started;

  Future<bool> request() {
    _started = true;
    return _request ??= Future.microtask(_run);
  }

  Future<bool> _run() async {
    final clock = Stopwatch()..start();
    while (_stage < _steps.length) {
      final remaining = timeout - clock.elapsed;
      if (remaining <= Duration.zero) break;
      // Retry a failed step. Rejoin an unfinished one instead of launching a
      // second close over the same native handles.
      final work = _running ??= Future<void>.sync(_steps[_stage]);
      try {
        final settled = await work
            .then((_) => true)
            .timeout(
              remaining,
              onTimeout: () => false,
            );
        if (!settled) break;
      } catch (_) {
        _running = null;
        break;
      }
      _stage++;
      _running = null;
    }
    if (_stage == _steps.length) return true;
    _request = null;
    return false;
  }

  // A remote heartbeat is advisory. Local playback position and file drains
  // do not use this exception policy.
  static Future<void> bestEffortHeartbeat(
    Future<void> remote, {
    Duration timeout = const Duration(seconds: 2),
  }) async {
    try {
      await remote.timeout(timeout);
    } catch (_) {}
  }
}
