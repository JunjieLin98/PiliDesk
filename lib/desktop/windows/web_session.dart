import 'package:flutter/foundation.dart' show ValueNotifier;

/// Keep Chromium off the startup and playback paths. Pages and credential
/// mutations share one queue; a failed update cannot expose a stale profile.
final class WindowsWebSession<T extends Object> {
  WindowsWebSession({required this.create, required this.prime});

  final Future<T> Function() create;
  final Future<void> Function(T) prime;
  final revision = ValueNotifier<int>(0);
  T? _active;
  bool _requiresPrime = true;
  Future<void> _tail = Future.value();

  Future<R> _enqueue<R>(Future<R> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<T> _use({required bool seed}) async {
    final T profile = _active ?? await Future.sync(create);
    _active = profile;
    if (seed && _requiresPrime) {
      await prime(profile);
      _requiresPrime = false;
    }
    return profile;
  }

  Future<T> open() => _enqueue(() => _use(seed: true));

  Future<T> forLogout() => _enqueue(() {
    _requiresPrime = true;
    return _use(seed: false);
  });

  Future<void> ifActive(Future<void> Function(T) update) {
    final pending = _enqueue(() async {
      final profile = _active;
      if (profile == null) return;
      try {
        await update(profile);
      } catch (_) {
        _requiresPrime = true;
        rethrow;
      }
    });
    // The mutation must enter the queue before a page listener can open.
    revision.value++;
    return pending;
  }

  Future<void> clearOnLogout(Future<void> Function(T) clear) {
    final pending = _enqueue(() async {
      // Even after a successful clear, re-seed the next page with the then
      // current account. A missing runtime leaves no default-profile fallback.
      _requiresPrime = true;
      await clear(await _use(seed: false));
    });
    revision.value++;
    return pending;
  }
}
