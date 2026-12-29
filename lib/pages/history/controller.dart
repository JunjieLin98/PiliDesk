import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/models_new/history/data.dart';
import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/models_new/history/tab.dart';
import 'package:PiliPlus/pages/common/multi_select/multi_select_controller.dart';
import 'package:PiliPlus/pages/history/base_controller.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/extension/scroll_controller_ext.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class HistoryController
    extends MultiSelectController<HistoryData, HistoryItemModel>
    with GetSingleTickerProviderStateMixin {
  HistoryController(this.type, {HistoryBaseController? sharedBase})
    : baseCtr = sharedBase ?? HistoryBaseController(),
      _ownsBase = sharedBase == null;

  final HistoryBaseController baseCtr;
  final bool _ownsBase;
  static final List<HistoryController> _activeRoots = [];

  static HistoryController? activeRootFor(Account account) {
    for (final root in _activeRoots.reversed) {
      if (!root.isClosed && identical(root.account, account)) return root;
    }
    // Compatibility for independently created history controllers.
    if (!Get.isRegistered<HistoryController>(tag: 'all')) return null;
    final root = Get.find<HistoryController>(tag: 'all');
    return !root.isClosed && identical(root.account, account) ? root : null;
  }

  Account get account => baseCtr.account;

  @override
  bool get requestScopeValid => identical(account, Accounts.history);

  final String? type;
  TabController? tabController;
  late RxList<HistoryTab> tabs = <HistoryTab>[].obs;

  int? max;
  int? viewAt;

  @override
  RxInt get rxCount => baseCtr.checkedCount;

  @override
  RxBool get enableMultiSelect => baseCtr.enableMultiSelect;

  @override
  void onInit() {
    super.onInit();
    if (_ownsBase) baseCtr.onStart();
    historyStatus();
    queryData();
  }

  @override
  Future<void> onRefresh() {
    max = null;
    viewAt = null;
    return super.onRefresh();
  }

  @override
  List<HistoryItemModel>? getDataList(HistoryData response) {
    return response.list;
  }

  @override
  bool customHandleResponse(bool isRefresh, Success<HistoryData> response) {
    final data = response.response;
    final last = data.list?.lastOrNull;
    if (last == null) {
      isEnd = true;
      max = viewAt = null;
    } else {
      isEnd = false;
      max = last.history.oid;
      viewAt = last.viewAt;
    }

    if (isRefresh && type == null) {
      final tab = data.tab;
      if (tabs.isEmpty && tab != null && tab.isNotEmpty) {
        tabs.value = tab;
        tabController = TabController(length: tab.length + 1, vsync: this);
      }
    }

    return false;
  }

  // 观看历史暂停状态
  Future<void> historyStatus() async {
    final res = await UserHttp.historyStatus(account: account);
    if (isClosed || baseCtr.isClosed || !requestScopeValid) return;
    if (res case Success(:final response)) {
      if (response) Accounts.clearRecentPlayback();
      baseCtr.pauseStatus.value = response;
      if (GStorage.localCache.get(LocalCacheKey.historyPause) != response) {
        GStorage.localCache.put(LocalCacheKey.historyPause, response);
      }
    } else {
      res.toast();
    }
  }

  // 删除某条历史记录
  void delHistory(HistoryItemModel item) {
    _onDelete({item});
  }

  // 删除已看历史记录
  void onDelViewedHistory() {
    final viewedList = loadingState.value.dataOrNull
        ?.where((e) => e.progress == -1)
        .toSet();
    if (viewedList != null && viewedList.isNotEmpty) {
      _onDelete(viewedList);
    } else {
      SmartDialog.showToast('无已看记录');
    }
  }

  Future<void> _onDelete(Set<HistoryItemModel> removeList) async {
    SmartDialog.showLoading(msg: '请求中');
    final res = await UserHttp.delHistory(
      removeList
          .map((item) => '${item.history.business}_${item.kid}')
          .join(','),
      account: account,
    );
    SmartDialog.dismiss();
    if (res.isSuccess) {
      if (identical(account, Accounts.history)) {
        for (final row in removeList) {
          Accounts.recentPlayback?.forget(row.history.oid, row.history.cid);
        }
      }
      afterDelete(removeList);
      SmartDialog.showToast('已删除');
    } else {
      res.toast();
    }
  }

  // 删除选中的记录
  @override
  void onRemove() {
    showConfirmDialog(
      context: Get.context!,
      title: const Text('提示'),
      content: const Text('确认删除所选历史记录吗？'),
      onConfirm: () => _onDelete(allChecked.toSet()),
    );
  }

  @override
  Future<LoadingState<HistoryData>> customGetData() => UserHttp.historyList(
    type: type ?? 'all',
    max: max,
    viewAt: viewAt,
    account: account,
  );

  @override
  void onClose() {
    tabController?.dispose();
    if (_ownsBase) baseCtr.onDelete();
    super.onClose();
  }

  @override
  Future<void> onReload() {
    scrollController.jumpToTop();
    return super.onReload();
  }
}

/// A history surface owns its base state and every mounted category. A child
/// tab must never delete another tab's shared state or a different route.
class HistoryRouteScope {
  HistoryRouteScope() {
    base.onStart();
  }
  static int _nextId = 0;
  final int _id = ++_nextId;
  final base = HistoryBaseController();
  final Map<String?, HistoryController> _controllers = {};
  bool _closed = false;
  String _tag(String? type) => 'history_${_id}_${type ?? "root"}';

  HistoryController mount(String? type) {
    if (_closed) throw StateError('History route already closed');
    final controller = Get.put(
      HistoryController(type, sharedBase: base),
      tag: _tag(type),
    );
    _controllers[type] = controller;
    if (type == null && !HistoryController._activeRoots.contains(controller)) {
      HistoryController._activeRoots.add(controller);
    }
    return controller;
  }

  HistoryController? find(String? type) => _controllers[type];

  void release(String? type, HistoryController controller) {
    if (!identical(_controllers[type], controller)) return;
    _controllers.remove(type);
    HistoryController._activeRoots.remove(controller);
    final tag = _tag(type);
    if (Get.isRegistered<HistoryController>(tag: tag) &&
        identical(Get.find<HistoryController>(tag: tag), controller)) {
      Get.delete<HistoryController>(tag: tag);
    }
    if (!controller.isClosed) controller.onDelete();
  }

  void dispose() {
    if (_closed) return;
    _closed = true;
    for (final entry in _controllers.entries.toList()) {
      release(entry.key, entry.value);
    }
    base.onDelete();
  }
}
