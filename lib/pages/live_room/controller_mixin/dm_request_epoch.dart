/// Tracks in-flight request ownership using a monotonically increasing epoch.
///
/// Typical usage:
/// ```dart
/// final generation = epoch.begin();
/// if (generation == null) return;
/// try {
///   final result = await fetchLiveDm();
///   if (!epoch.isCurrent(generation)) return;
///   apply(result);
/// } finally {
///   epoch.finish(generation);
/// }
/// ```
class LiveDmRequestEpoch {
  int _generation = 0;
  int? _inFlightGeneration;

  /// The latest generation counter (monotonically increasing).
  int get generation => _generation;

  /// Whether a request is currently in flight.
  bool get isInFlight => _inFlightGeneration != null;

  /// The generation of the active in-flight request, or `null` if idle.
  int? get currentGeneration => _inFlightGeneration;

  /// Starts a new request if none is currently in flight.
  ///
  /// Returns a unique, strictly increasing generation ID on success,
  /// or `null` if another request is already in flight.
  int? begin() {
    if (_inFlightGeneration != null) {
      return null;
    }
    final nextGeneration = ++_generation;
    _inFlightGeneration = nextGeneration;
    return nextGeneration;
  }

  /// Returns `true` if [generation] currently owns the active in-flight request.
  bool isCurrent(int generation) {
    return _inFlightGeneration == generation;
  }

  /// Releases the in-flight state only if [generation] is the current owner.
  ///
  /// A late [finish] from an older or invalidated request is ignored and will
  /// not clear a newer in-flight request. Returns `true` if released.
  bool finish(int generation) {
    if (_inFlightGeneration != generation) {
      return false;
    }
    _inFlightGeneration = null;
    return true;
  }

  /// Invalidates any active request by clearing pending state and advancing
  /// the generation counter.
  ///
  /// Returns the new generation value.
  int invalidate() {
    _inFlightGeneration = null;
    return ++_generation;
  }
}
