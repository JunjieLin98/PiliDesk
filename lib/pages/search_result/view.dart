import 'dart:io' show Platform;

import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/scroll_physics.dart' show tabBarView;
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/desktop/windows/categories.dart';
import 'package:PiliPlus/desktop/windows/home.dart';
import 'package:PiliPlus/desktop/windows/refresh.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/models/common/search/search_type.dart';
import 'package:PiliPlus/pages/search/controller.dart';
import 'package:PiliPlus/pages/search_panel/all/view.dart';
import 'package:PiliPlus/pages/search_panel/article/view.dart';
import 'package:PiliPlus/pages/search_panel/live/view.dart';
import 'package:PiliPlus/pages/search_panel/pgc/view.dart';
import 'package:PiliPlus/pages/search_panel/user/view.dart';
import 'package:PiliPlus/pages/search_panel/video/view.dart';
import 'package:PiliPlus/pages/search_result/controller.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class SearchResultPage extends StatefulWidget {
  const SearchResultPage({super.key});

  @override
  State<SearchResultPage> createState() => _SearchResultPageState();
}

class _SearchResultPageState extends State<SearchResultPage>
    with SingleTickerProviderStateMixin {
  late SearchResultController _searchResultController;
  late TabController _tabController;
  final String _tag = DateTime.now().millisecondsSinceEpoch.toString();
  final bool _isFromSearch = Get.arguments?['fromSearch'] ?? false;
  SSearchController? sSearchController;

  @override
  void initState() {
    super.initState();
    _searchResultController = Get.put(
      SearchResultController(),
      tag: _tag,
    );

    _tabController = TabController(
      vsync: this,
      initialIndex: Get.arguments?['initIndex'] ?? 0,
      length: SearchType.actives.length,
    );

    if (_isFromSearch) {
      try {
        sSearchController = Get.find<SSearchController>(
          tag: Get.parameters['tag'],
        );
        _tabController.addListener(listener);
      } catch (_) {}
    }
  }

  void listener() {
    sSearchController?.initIndex = _tabController.index;
  }

  @override
  void dispose() {
    _tabController
      ..removeListener(listener)
      ..dispose();
    super.dispose();
  }

  String _label(SearchType item) {
    final count = _searchResultController.count[item.index];
    return item.label +
        (count == -1
            ? ''
            : count > 99
            ? ' 99+'
            : ' $count');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = tabBarView(
      controller: _tabController,
      children: WindowsRefreshScope.tabs(
        context,
        _tabController,
        SearchType.actives
            .map(
              (item) => switch (item) {
                .all => SearchAllPanel(
                  tag: _tag,
                  searchType: item,
                  keyword: _searchResultController.keyword,
                ),
                .video => SearchVideoPanel(
                  tag: _tag,
                  searchType: item,
                  keyword: _searchResultController.keyword,
                ),
                .media_bangumi || .media_ft => SearchPgcPanel(
                  tag: _tag,
                  searchType: item,
                  keyword: _searchResultController.keyword,
                ),
                .live_room => SearchLivePanel(
                  tag: _tag,
                  searchType: item,
                  keyword: _searchResultController.keyword,
                ),
                .bili_user => SearchUserPanel(
                  tag: _tag,
                  searchType: item,
                  keyword: _searchResultController.keyword,
                ),
                .article => SearchArticlePanel(
                  tag: _tag,
                  searchType: item,
                  keyword: _searchResultController.keyword,
                ),
              },
            )
            .toList(),
      ),
    );
    void reselect(int index) {
      if (_tabController.indexIsChanging) return;
      final target = _searchResultController.toTopIndex;
      if (target.value == index) {
        target.refresh();
      } else {
        target.value = index;
      }
    }

    if (Platform.isWindows && Pref.useSideBar) {
      return SimpleScaffold(
        appBar: AppBar(
          toolbarHeight: 76,
          titleSpacing: 0,
          title: Obx(
            () => WindowsHomeTabs(
              controller: _tabController,
              labels: [for (final item in SearchType.actives) _label(item)],
              reselect: () => reselect(_tabController.index),
            ),
          ),
        ),
        body: ViewSafeArea.horizontal(child: content),
      );
    }
    return SimpleScaffold(
      appBar: AppBar(
        shape: Border(
          bottom: BorderSide(
            color: theme.dividerColor.withValues(alpha: 0.08),
            width: 1,
          ),
        ),
        title: GestureDetector(
          onTap: () {
            if (_isFromSearch) {
              Get.back(result: true);
            } else {
              Get.offNamed(
                '/search',
                parameters: {'text': _searchResultController.keyword},
              );
            }
          },
          behavior: HitTestBehavior.opaque,
          child: SizedBox(
            width: double.infinity,
            child: Text(
              _searchResultController.keyword,
              style: theme.textTheme.titleMedium,
              maxLines: 1,
            ),
          ),
        ),
      ),
      body: ViewSafeArea.horizontal(
        child: DesktopCategories(
          desktop: Platform.isWindows,
          alignment: CrossAxisAlignment.start,
          tabs: TabBar(
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            splashFactory: NoSplash.splashFactory,
            padding: const EdgeInsets.only(top: 4, left: 8, right: 8),
            controller: _tabController,
            tabs: SearchType.actives
                .map(
                  (item) => Obx(
                    () {
                      final label = _label(item);
                      return Platform.isWindows
                          ? Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            )
                          : Tab(text: label);
                    },
                  ),
                )
                .toList(),
            isScrollable: true,
            indicatorWeight: 0,
            indicatorPadding: const EdgeInsets.symmetric(
              horizontal: 3,
              vertical: 8,
            ),
            indicator: BoxDecoration(
              color: theme.colorScheme.secondaryContainer,
              borderRadius: const BorderRadius.all(Radius.circular(20)),
            ),
            indicatorSize: TabBarIndicatorSize.tab,
            labelColor: theme.colorScheme.onSecondaryContainer,
            labelStyle:
                TabBarTheme.of(
                  context,
                ).labelStyle?.copyWith(fontSize: 13) ??
                const TextStyle(fontSize: 13),
            dividerColor: Colors.transparent,
            dividerHeight: 0,
            unselectedLabelColor: theme.colorScheme.outline,
            tabAlignment: TabAlignment.start,
            onTap: reselect,
          ),
          content: content,
        ),
      ),
    );
  }
}
