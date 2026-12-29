import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/common/common_controller.dart';
import 'package:get/get.dart';

abstract class CommonDataController<R, T> extends CommonController<R, T> {
  @override
  Rx<LoadingState<T>> loadingState = LoadingState<T>.loading().obs;

  @override
  Future<void> queryData([bool isRefresh = true]) async {
    if (isClosed) return;
    if (!isRefresh && requestAccountChanged) return onRefresh();
    if (!isRefresh && isLoading) return;
    final generation = beginRequest();
    if (generation == null) return;
    try {
      final LoadingState<R> res = await customGetData();
      if (!isCurrentRequest(generation)) return;
      if (res is Success<R>) {
        if (!customHandleResponse(isRefresh, res)) {
          loadingState.value = res as LoadingState<T>;
        }
      } else {
        if (isRefresh && !handleError(res is Error ? res.errMsg : null)) {
          loadingState.value = res as Error;
        }
      }
    } catch (_) {
      if (isCurrentRequest(generation) && isRefresh && !handleError(null)) {
        loadingState.value = const Error('加载失败，请重试');
      }
    } finally {
      finishRequest(generation);
    }
  }

  @override
  Future<void> onReload() {
    if (isClosed) return Future.value();
    loadingState.value = LoadingState<T>.loading();
    return super.onReload();
  }
}
