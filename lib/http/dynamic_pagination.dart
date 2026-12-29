import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/dynamics/result.dart';

const int maxDynamicAutoLoadPages = 10;

/// Skip fully filtered pages only while the opaque cursor advances.
/// A terminal or repeated cursor must not cause the caller to request it again.
Future<LoadingState<DynamicsDataModel>> loadDynamicPages({
  String? offset,
  required Future<LoadingState<DynamicsDataModel>> Function(String? offset)
  fetchPage,
}) async {
  final visited = <String>{
    if (offset != null && offset.trim().isNotEmpty) offset.trim(),
  };
  var current = offset;
  try {
    for (var page = 1; ; page++) {
      final result = await fetchPage(current);
      if (result is! Success<DynamicsDataModel>) return result;
      final data = result.response;
      final next = data.offset;
      final key = next?.trim();
      final canAdvance =
          key != null && key.isNotEmpty && !visited.contains(key);
      if (data.loadNext == true &&
          canAdvance &&
          page < maxDynamicAutoLoadPages) {
        visited.add(key);
        current = next;
        continue;
      }
      if (data.loadNext == true) {
        // Report the bounded scan distinctly from a genuine end of the feed.
        data
          ..paginationLimitReached =
              canAdvance && page >= maxDynamicAutoLoadPages
          ..hasMore = false
          ..loadNext = false;
      } else if (data.hasMore == true && !canAdvance) {
        // Retain visible items, but do not allow the UI to retry a stalled cursor.
        data
          ..hasMore = false
          ..loadNext = false;
      }
      return result;
    }
  } catch (e, s) {
    // The previous recursive path only caught errors after the first page.
    return Error('$e\n\n$s');
  }
}
