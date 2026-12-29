/// In-memory handoff between a player and an already mounted history row.
/// No account, title, URL or credentials are retained. A later backward seek
/// is as authoritative as a forward seek. Files use their own Hive box.
final class RecentPlayback {
  final _positions = <(int, int), ({int at, int millis})>{};

  void remember(int aid, int cid, Duration value) {
    if (aid <= 0 || cid <= 0 || value.isNegative) return;
    final key = (aid, cid);
    _positions.remove(key);
    _positions[key] = (
      at: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      millis: value.inMilliseconds,
    );
    if (_positions.length > 64) _positions.remove(_positions.keys.first);
  }

  int? lookup(int aid, int cid, {int? viewAt}) {
    final key = (aid, cid);
    final cached = _positions[key];
    if (cached == null) return null;
    if (viewAt != null && viewAt > cached.at) {
      _positions.remove(key);
      return null;
    }
    return cached.millis;
  }

  void forget(int? aid, int? cid) {
    if (aid == null || cid == null) {
      _positions.clear();
    } else {
      _positions.remove((aid, cid));
    }
  }
}

/// The CID of a season or course may be known only after resolving its URI.
typedef HistoryStart = ({RecentPlayback? owner, int? viewAt});
