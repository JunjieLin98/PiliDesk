/// Keep Chromium off the startup and playback paths. The first embedded page
/// waits for its isolated profile and the latest account cookies. Concurrent
/// opens share the same operation. Logout may need to clear a prior session
/// on disk even when no page was opened in the current process.
final class WindowsWebSession<T extends Object> {
  WindowsWebSession({required this.create, required this.prime});

  final Future<T> Function() create;
  final Future<void> Function(T) prime;
  Future<T>? _active;

  Future<T> open() => _active ??= _start(seed: true);

  Future<T> forLogout() => _active ??= _start(seed: false);

  Future<T> _start({required bool seed}) async {
    try {
      final profile = await Future.sync(create);
      if (seed) await prime(profile);
      return profile;
    } catch (_) {
      _active = null;
      rethrow;
    }
  }

  Future<void> ifActive(Future<void> Function(T) update) async {
    final profile = _active;
    if (profile != null) await update(await profile);
  }
}
