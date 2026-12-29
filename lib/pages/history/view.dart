import 'dart:io' show Platform;

import 'package:PiliPlus/common/widgets/appbar/appbar.dart';
import 'package:PiliPlus/common/widgets/flutter/pop_scope.dart';
import 'package:PiliPlus/common/widgets/gesture/horizontal_drag_gesture_recognizer.dart';
import 'package:PiliPlus/common/widgets/keep_alive_wrapper.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/scroll_physics.dart'
    show tabBarScrollPhysics;
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/common/widgets/view_sliver_safe_area.dart';
import 'package:PiliPlus/desktop/windows/categories.dart';
import 'package:PiliPlus/desktop/windows/refresh.dart';
import 'package:PiliPlus/desktop/windows/shell.dart';
import 'package:PiliPlus/desktop/windows/library.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/pages/common/desktop_refresh.dart';
import 'package:PiliPlus/pages/history/controller.dart';
import 'package:PiliPlus/pages/history/widgets/item.dart';
import 'package:PiliPlus/utils/extension/scroll_controller_ext.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key, this.type}) : _scope = null;
  const HistoryPage._child(this._scope, {super.key, required this.type});

  final String? type;
  final HistoryRouteScope? _scope;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage>
    with AutomaticKeepAliveClientMixin, GridMixin {
  late final HistoryController _historyController;
  late final HistoryRouteScope _scope;

  @override
  void initState() {
    super.initState();
    _scope = widget._scope ?? HistoryRouteScope();
    _historyController = _scope.mount(widget.type);
  }

  HistoryController currCtr([int? index]) {
    try {
      index ??= _historyController.tabController!.index;
      if (index != 0) {
        return _scope.find(_historyController.tabs[index - 1].type) ??
            _historyController;
      }
    } catch (_) {}
    return _historyController;
  }

  @override
  void dispose() {
    if (widget._scope == null) {
      _scope.dispose();
    } else {
      _scope.release(widget.type, _historyController);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    Widget child = refreshableList(
      _historyController,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        controller: _historyController.scrollController,
        slivers: [
          ViewSliverSafeArea.bottom(
            minTop: 7,
            sliver: Obx(
              () => _buildBody(_historyController.loadingState.value),
            ),
          ),
        ],
      ),
    );
    if (widget.type != null) {
      return child;
    }
    return Obx(
      () {
        final enableMultiSelect =
            _historyController.baseCtr.enableMultiSelect.value;
        return popScope(
          canPop: !enableMultiSelect,
          onPopInvokedWithResult: (didPop, result) {
            if (enableMultiSelect) {
              currCtr().handleSelect();
            }
          },
          child: SimpleScaffold(
            appBar: MultiSelectAppBarWidget(
              visible: enableMultiSelect,
              ctr: currCtr(),
              child: _buildAppBar,
            ),
            body: ViewSafeArea.horizontal(
              child: Obx(() {
                final tabs = _historyController.tabs;
                if (tabs.isEmpty) {
                  return child;
                }
                return DesktopCategories(
                  desktop: Platform.isWindows && !Pref.useSideBar,
                  alignment: CrossAxisAlignment.start,
                  banner: _buildPauseTip,
                  tabs: TabBar(
                    isScrollable: Platform.isWindows,
                    tabAlignment: Platform.isWindows
                        ? TabAlignment.start
                        : null,
                    controller: _historyController.tabController,
                    onTap: (index) {
                      if (!_historyController.tabController!.indexIsChanging) {
                        currCtr().scrollController.animToTop();
                      } else {
                        if (enableMultiSelect) {
                          currCtr(
                            _historyController.tabController!.previousIndex,
                          ).handleSelect();
                        }
                      }
                    },
                    tabs: [
                      const Tab(text: '全部'),
                      ...tabs.map((item) => Tab(text: item.name)),
                    ],
                  ),
                  content: TabBarView(
                    physics: enableMultiSelect
                        ? const NeverScrollableScrollPhysics()
                        : tabBarScrollPhysics,
                    controller: _historyController.tabController,
                    horizontalDragGestureRecognizer:
                        CustomHorizontalDragGestureRecognizer.new,
                    children: WindowsRefreshScope.tabs(
                      context,
                      _historyController.tabController!,
                      [
                        KeepAliveWrapper(child: child),
                        ...tabs.map(
                          (item) => HistoryPage._child(
                            _scope,
                            key: ValueKey(item.type),
                            type: item.type,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ),
          ),
        );
      },
    );
  }

  AppBar get _buildAppBar => AppBar(
    title: const WindowsLibraryTitle('观看记录'),
    actions: [
      IconButton(
        tooltip: '搜索',
        onPressed: () => Get.toNamed('/historySearch'),
        icon: const Icon(Icons.search_outlined),
      ),
      PopupMenuButton(
        itemBuilder: (_) => [
          PopupMenuItem(
            onTap: () => _historyController.baseCtr.onPauseHistory(context),
            child: Text(
              !_historyController.baseCtr.pauseStatus.value
                  ? '暂停观看记录'
                  : '恢复观看记录',
            ),
          ),
          PopupMenuItem(
            onTap: () => _historyController.baseCtr.onClearHistory(
              context,
              () {
                _historyController.loadingState.value = const Success(null);
                if (_historyController.tabController != null) {
                  for (final item in _historyController.tabs) {
                    try {
                      _scope.find(item.type)?.loadingState.value =
                          const Success(null);
                    } catch (_) {}
                  }
                }
              },
            ),
            child: const Text('清空观看记录'),
          ),
          PopupMenuItem(
            onTap: currCtr().onDelViewedHistory,
            child: const Text('删除已看记录'),
          ),
        ],
      ),
      const SizedBox(width: 6),
    ],
  );

  Widget _buildBody(LoadingState<List<HistoryItemModel>?> loadingState) {
    if (Platform.isWindows &&
        Pref.useSideBar &&
        loadingState.dataOrNull?.isNotEmpty == true) {
      final rows = loadingState.dataOrNull!;
      final today = DateTime.now();
      return SliverList.builder(
        itemCount: rows.length,
        itemBuilder: (context, i) {
          if (i == rows.length - 1) _historyController.onLoadMore();
          final row = rows[i];
          final day = LibraryDate.heading(row.viewAt, today);
          final previous = i == 0
              ? null
              : LibraryDate.heading(rows[i - 1].viewAt, today);
          return HistoryItem(
            item: row,
            ctr: _historyController,
            desktop: true,
            day: day == previous ? null : day,
            onDelete: (_, _) => _historyController.delHistory(row),
          );
        },
      );
    }
    return switch (loadingState) {
      Loading() => gridSkeleton,
      Success(:final response) =>
        response != null && response.isNotEmpty
            ? SliverGrid.builder(
                gridDelegate: gridDelegate,
                itemBuilder: (context, index) {
                  if (index == response.length - 1) {
                    _historyController.onLoadMore();
                  }
                  final item = response[index];
                  return HistoryItem(
                    item: item,
                    ctr: _historyController,
                    onDelete: (kid, business) =>
                        _historyController.delHistory(item),
                  );
                },
                itemCount: response.length,
              )
            : HttpError(onReload: _historyController.onReload),
      Error(:final errMsg) => HttpError(
        errMsg: errMsg,
        onReload: _historyController.onReload,
      ),
    };
  }

  PreferredSizeWidget? get _buildPauseTip {
    if (_historyController.baseCtr.pauseStatus.value) {
      final theme = Theme.of(context).colorScheme;
      return PreferredSize(
        preferredSize: const Size.fromHeight(38),
        child: Container(
          height: 38,
          color: theme.secondaryContainer.withValues(alpha: 0.8),
          padding: const EdgeInsets.only(left: 16, right: 6),
          child: Row(
            children: [
              Expanded(
                child: Text.rich(
                  strutStyle: const StrutStyle(height: 1, leading: 0),
                  style: TextStyle(
                    height: 1,
                    color: theme.onSecondaryContainer,
                  ),
                  TextSpan(
                    children: [
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Icon(
                          Icons.info_outline,
                          size: 18,
                          color: theme.onSecondaryContainer,
                        ),
                      ),
                      const TextSpan(text: ' 历史记录功能已关闭'),
                    ],
                  ),
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _historyController.baseCtr.onPauseHistory(context),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 6,
                    horizontal: 10,
                  ),
                  child: Text(
                    '点击开启',
                    strutStyle: const StrutStyle(height: 1, leading: 0),
                    style: TextStyle(height: 1, color: theme.primary),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return null;
  }

  @override
  bool get wantKeepAlive => widget.type != null;
}
