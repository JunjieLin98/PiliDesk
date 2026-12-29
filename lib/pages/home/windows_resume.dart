import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/models_new/later/data.dart';
import 'package:PiliPlus/models_new/later/list.dart';

class ResumeData {
  const ResumeData(this.item, this.queue, this.count);
  final HistoryItemModel item;
  final List<LaterItemModel> queue;
  final int? count;

  static HistoryItemModel? latest(Iterable<HistoryItemModel> rows) {
    HistoryItemModel? selected;
    for (final row in rows) {
      final h = row.history;
      final progress = row.progress;
      final duration = row.duration;
      if ((row.viewAt ?? 0) <= (selected?.viewAt ?? 0) ||
          progress == null ||
          progress <= 0 ||
          duration == null ||
          progress >= duration ||
          row.title?.trim().isNotEmpty != true ||
          row.cover?.trim().isNotEmpty != true) {
        continue;
      }
      final playable = switch (h.business) {
        'archive' => (h.oid ?? 0) > 0 && (h.cid ?? 0) > 0,
        'pgc' => (h.epid ?? 0) > 0,
        _ => false,
      };
      if (playable) selected = row;
    }
    return selected;
  }
}

/// One owner per signed-in session. A late reply must not unlock the next
/// request, or reach another account after sign-out, hide or privacy changes.
class ResumeLoader {
  ResumeLoader({
    required this.isAllowed,
    required this.history,
    required this.later,
  });
  final bool Function() isAllowed;
  final Future<List<HistoryItemModel>> Function() history;
  final Future<LaterData?> Function() later;
  Future<ResumeData?>? _pending;
  static bool permitted(int main, int heartbeat, bool private, bool paused) =>
      main > 0 && main == heartbeat && !private && !paused;
  Future<ResumeData?> load() => _pending ??= _read().whenComplete(() {
    _pending = null;
  });
  Future<ResumeData?> _read() async {
    if (!isAllowed()) return null;
    HistoryItemModel? item;
    try {
      item = ResumeData.latest(await history());
    } catch (_) {
      return null;
    }
    if (item == null || !isAllowed()) return null;
    LaterData? data;
    try {
      data = await later();
    } catch (_) {
      // A queue failure must not prevent resuming a valid video.
    }
    if (!isAllowed()) return null;
    final queue =
        data?.list
            ?.where(
              (e) =>
                  e.title?.trim().isNotEmpty == true &&
                  e.pic?.trim().isNotEmpty == true &&
                  (e.isPgc == true
                      ? (e.bangumi?.epId ?? 0) > 0 ||
                            e.redirectUrl?.isNotEmpty == true
                      : e.isPugv == true
                      ? (e.aid ?? 0) > 0
                      : e.bvid?.isNotEmpty == true),
            )
            .take(4)
            .toList(growable: false) ??
        const <LaterItemModel>[];
    final count = data?.count;
    return ResumeData(
      item,
      queue,
      count != null && count >= queue.length ? count : null,
    );
  }
}
