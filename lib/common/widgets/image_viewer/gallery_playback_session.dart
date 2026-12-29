import 'dart:async';

/// Single-owner, serialized live-photo media lifecycle. Always open paused, and
/// only start playback if the desired page still matches after async work.
class GalleryPlaybackSession<P extends Object, C extends Object> {
  GalleryPlaybackSession({
    required this.createPlayer,
    required this.createController,
    required this.openPaused,
    required this.play,
    required this.pause,
    required this.disposePlayer,
    required this.onChanged,
  });

  final Future<P> Function() createPlayer;
  final Future<C> Function(P) createController;
  final Future<void> Function(P, String) openPaused;
  final Future<void> Function(P) play;
  final Future<void> Function(P) pause;
  final Future<void> Function(P) disposePlayer;
  final void Function() onChanged;

  P? _player;
  C? _controller;
  C? _visibleController;
  Future<void> _tail = Future.value();
  bool _closed = false;
  int _generation = 0;

  C? get visibleController => _visibleController;
  bool _current(int generation) => !_closed && generation == _generation;

  Future<void> select(String? liveUrl) {
    if (_closed) return Future.value();
    final generation = ++_generation;
    if (_visibleController != null) {
      _visibleController = null;
      onChanged();
    }
    final task = _tail.then((_) => _apply(generation, liveUrl));
    _tail = task;
    return task;
  }

  Future<void> _safeDispose(P player) async {
    try {
      await disposePlayer(player);
    } catch (_) {}
  }

  Future<void> _release() async {
    final player = _player;
    _player = null;
    _controller = null;
    _visibleController = null;
    if (player != null) await _safeDispose(player);
  }

  Future<void> _apply(int generation, String? liveUrl) async {
    if (!_current(generation)) return;
    P? created;
    try {
      if (liveUrl == null) {
        if (_player case final player?) await pause(player);
        return;
      }
      if (_player == null) {
        created = await createPlayer();
        if (!_current(generation)) return;
        final controller = await createController(created);
        if (!_current(generation)) return;
        _player = created;
        _controller = controller;
        created = null;
      }
      final player = _player!;
      await pause(player);
      if (!_current(generation)) return;
      await openPaused(player, liveUrl);
      if (!_current(generation)) return;
      await play(player);
      if (!_current(generation)) return;
      _visibleController = _controller;
      onChanged();
    } catch (_) {
      // A failed init or uncertain native state must not poison later page
      // selection. The next selection can create a fresh player.
      await _release();
    } finally {
      if (created != null) await _safeDispose(created);
    }
  }

  Future<void> dispose() {
    if (_closed) return _tail;
    _closed = true;
    _generation++;
    _visibleController = null;
    // Do not destroy while an open/play operation still owns the native handle.
    _tail = _tail.then((_) => _release());
    return _tail;
  }
}
