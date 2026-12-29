import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/model_hot_video_item.dart';
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:get/get.dart';

class RelatedController
    extends CommonListController<List<HotVideoItemModel>?, HotVideoItemModel> {
  RelatedController({this.autoQuery = true, String? bvid})
    : bvid = bvid ?? Get.arguments['bvid'];

  String bvid;
  final bool autoQuery;
  String? _requestedBvid;
  Future<void>? _request;

  bool readyFor(String source) =>
      !isClosed &&
      !requestAccountChanged &&
      !isLoading &&
      _requestedBvid == source &&
      bvid == source &&
      loadingState.value.isSuccess;

  Future<void> ensureFor(String source) {
    if (readyFor(source)) return Future.value();
    bvid = source;
    return queryData();
  }

  @override
  Future<void> queryData([bool isRefresh = true]) {
    if (isClosed) return Future.value();
    if (isLoading && _requestedBvid == bvid && !requestAccountChanged) {
      return _request ?? Future.value();
    }
    _requestedBvid = bvid;
    loadingState.value = LoadingState.loading();
    return _request = super.queryData();
  }

  @override
  void onInit() {
    super.onInit();
    if (autoQuery) {
      queryData();
    }
  }

  @override
  Future<LoadingState<List<HotVideoItemModel>?>> customGetData() =>
      VideoHttp.relatedVideoList(bvid: bvid);
}
