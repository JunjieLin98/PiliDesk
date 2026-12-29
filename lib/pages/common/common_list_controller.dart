import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/common/common_controller.dart';
import 'package:get/get.dart';

abstract class CommonListController<R, T> extends CommonController<R, T> {
  int page = 1;
  bool isEnd = false;
  bool get endIfNullOrEmpty => true;
  bool get hasFooter => false;

  @override
  Rx<LoadingState<List<T>?>> loadingState =
      LoadingState<List<T>?>.loading().obs;

  void handleListResponse(List<T> dataList) {}

  List<T>? getDataList(R response) {
    return response as List<T>?;
  }

  void checkIsEnd(int length) {}

  @override
  Future<void> queryData([bool isRefresh = true]) async {
    if (isClosed) return;
    if (!isRefresh && requestAccountChanged) {
      return onRefresh();
    }
    // A new explicit refresh supersedes an older request; ordinary paging is
    // still serialized and cannot consume the same cursor twice.
    if (!isRefresh && (isLoading || isEnd)) return;
    final generation = beginRequest();
    if (generation == null) return;
    try {
      final LoadingState<R> res = await customGetData();
      if (!isCurrentRequest(generation)) return;
      if (res case Success(:final response)) {
        if (!customHandleResponse(isRefresh, res)) {
          final dataList = getDataList(response);
          if (dataList == null || dataList.isEmpty) {
            if (endIfNullOrEmpty) isEnd = true;
            if (isRefresh) {
              loadingState.value = Success(dataList);
            } else if (hasFooter) {
              loadingState.refresh();
            }
            return;
          }
          handleListResponse(dataList);
          if (isRefresh) {
            checkIsEnd(dataList.length);
            loadingState.value = Success(dataList);
          } else if (loadingState.value case Success(:final response)) {
            if (response == null) {
              checkIsEnd(dataList.length);
              loadingState.value = Success(dataList);
            } else {
              response.addAll(dataList);
              checkIsEnd(response.length);
              loadingState.refresh();
            }
          }
        }
        page++;
      } else {
        if (isRefresh && !handleError(res is Error ? res.errMsg : null)) {
          loadingState.value = res as Error;
        }
      }
    } catch (_) {
      if (!isCurrentRequest(generation)) return;
      if (isRefresh && !handleError(null)) {
        loadingState.value = const Error('加载失败，请重试');
      } else if (!isRefresh && hasFooter) {
        loadingState.refresh();
      }
    } finally {
      finishRequest(generation);
    }
  }

  @override
  Future<void> onRefresh() {
    if (isClosed) return Future.value();
    page = 1;
    isEnd = false;
    return super.onRefresh();
  }

  @override
  Future<void> onReload() {
    if (isClosed) return Future.value();
    loadingState.value = LoadingState<List<T>?>.loading();
    return super.onReload();
  }
}
