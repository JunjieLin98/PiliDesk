import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models_new/fav/fav_pgc/data.dart';
import 'package:PiliPlus/models_new/fav/fav_pgc/list.dart';
import 'package:PiliPlus/pages/common/multi_select/multi_select_controller.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class FavPgcController
    extends MultiSelectController<FavPgcData, FavPgcItemModel> {
  final int type;
  final int followStatus;

  FavPgcController(this.type, this.followStatus);

  @override
  void onInit() {
    super.onInit();
    queryData();
  }

  @override
  final RxBool allSelected = false.obs;

  @override
  void handleSelect({bool checked = false, bool disableSelect = true}) {
    allSelected.value = checked;
    super.handleSelect(checked: checked, disableSelect: disableSelect);
  }

  @override
  List<FavPgcItemModel>? getDataList(FavPgcData response) {
    return response.list;
  }

  @override
  Future<LoadingState<FavPgcData>> customGetData() => FavHttp.favPgc(
    type: type,
    followStatus: followStatus,
    pn: page,
  );

  void onDisable() {
    if (checkedCount != 0) {
      handleSelect();
    }
    enableMultiSelect.value = false;
  }

  // 取消追番
  Future<void> pgcDel(int index, seasonId) async {
    if (seasonId is! int || isClosed) return;
    final result = await VideoHttp.pgcDel(seasonId: seasonId);
    if (isClosed) return;
    if (result case Success(:final response)) {
      final list = loadingState.value.dataOrNull;
      if (list != null) {
        final currentIndex = list.indexWhere(
          (item) => item.seasonId == seasonId,
        );
        if (currentIndex != -1) {
          list.removeAt(currentIndex);
          loadingState.refresh();
        }
      }
      SmartDialog.showToast(response);
    } else {
      result.toast();
    }
  }

  @override
  void onRemove() {
    assert(false, 'call onUpdateList');
  }

  void _moveToFollowStatus(int targetStatus, List<FavPgcItemModel> items) {
    if (items.isEmpty || targetStatus == followStatus) return;
    try {
      final ctr = Get.find<FavPgcController>(tag: '$type$targetStatus');
      if (ctr.isClosed) return;
      final target = ctr.loadingState.value.dataOrNull;
      if (target == null) return;
      final existingIds = target.map((item) => item.seasonId).toSet();
      final added = <FavPgcItemModel>[
        for (final item in items)
          if (item.seasonId != null && existingIds.add(item.seasonId))
            item..checked = false,
      ];
      if (added.isEmpty) return;
      target.insertAll(0, added);
      ctr
        ..loadingState.refresh()
        ..allSelected.value = false;
    } catch (e) {
      if (kDebugMode) debugPrint('fav pgc move: $e');
    }
  }

  Future<void> onUpdateList(int followStatus) async {
    if (isClosed) return;
    final ids = loadingState.value.dataOrNull
        ?.where((item) => item.checked)
        .map((item) => item.seasonId)
        .whereType<int>()
        .toSet();
    if (ids == null || ids.isEmpty) return;
    final res = await VideoHttp.pgcUpdate(
      seasonId: ids.join(','),
      status: followStatus,
    );
    if (isClosed) return;
    if (res case Success(:final response)) {
      final removed = removeCurrentWhere((item) => ids.contains(item.seasonId));
      _moveToFollowStatus(followStatus, removed);
      SmartDialog.showToast(response);
    } else {
      res.toast();
    }
  }

  Future<void> onUpdate(int index, int followStatus, int? seasonId) async {
    if (isClosed || seasonId == null) return;
    final res = await VideoHttp.pgcUpdate(
      seasonId: seasonId.toString(),
      status: followStatus,
    );
    if (isClosed) return;
    if (res case Success(:final response)) {
      final list = loadingState.value.dataOrNull;
      if (list != null) {
        final currentIndex = list.indexWhere(
          (item) => item.seasonId == seasonId,
        );
        if (currentIndex != -1) {
          final item = list.removeAt(currentIndex);
          loadingState.refresh();
          _moveToFollowStatus(followStatus, [item]);
        }
      }
      SmartDialog.showToast(response);
    } else {
      res.toast();
    }
  }
}
