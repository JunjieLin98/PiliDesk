import 'dart:io' show Platform;

import 'package:PiliPlus/common/skeleton/video_card_v.dart';
import 'package:PiliPlus/common/sliver_single_child_delegate.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/video_card/video_card_v.dart';
import 'package:PiliPlus/desktop/windows/continuation.dart';
import 'package:PiliPlus/desktop/windows/discovery.dart';
import 'package:PiliPlus/desktop/windows/home.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/pages/rcmd/controller.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class RcmdPage extends StatefulWidget {
  const RcmdPage({super.key, this.desktop = false});
  final bool desktop;

  @override
  State<RcmdPage> createState() => _RcmdPageState();
}

class _RcmdPageState extends State<RcmdPage>
    with AutomaticKeepAliveClientMixin {
  final controller = Get.put(RcmdController());

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colorScheme = ColorScheme.of(context);
    final desktop = widget.desktop ? DiscoveryScope.of(context) : null;
    final child = Container(
      clipBehavior: .hardEdge,
      margin: EdgeInsets.symmetric(
        horizontal: widget.desktop
            ? 0
            : Platform.isWindows
            ? 18
            : Style.safeSpace,
      ),
      decoration: const BoxDecoration(borderRadius: Style.mdRadius),
      child: refreshIndicator(
        key: controller.refreshKey,
        onRefresh: controller.onRefresh,
        child: CustomScrollView(
          controller: controller.scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: .only(
                top: widget.desktop ? 0 : Style.cardSpace,
                bottom: 100,
              ),
              sliver: Obx(
                () => _buildBody(
                  colorScheme,
                  controller.loadingState.value,
                  desktop,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (widget.desktop) return child;
    if (PlatformUtils.isDesktop && Pref.showRefreshFAB) {
      return ScaffoldLayout(
        body: child,
        fab: Padding(
          padding: const .only(
            right: kFloatingActionButtonMargin,
            bottom: 80 + kFloatingActionButtonMargin,
          ),
          child: FloatingActionButton(
            tooltip: '刷新',
            onPressed: controller.toTopAndRefresh,
            backgroundColor: colorScheme.secondaryContainer,
            foregroundColor: colorScheme.onSecondaryContainer,
            child: const Icon(Icons.refresh),
          ),
        ),
      );
    }
    return child;
  }

  SliverGridDelegate get gridDelegate {
    final detailsHeight = MediaQuery.textScalerOf(context).scale(90);
    if (Platform.isWindows) {
      return WindowsVideoGrid(
        maxWidth: Pref.recommendCardWidth,
        detailsHeight: detailsHeight,
      );
    }
    return SliverGridDelegateWithExtentAndRatio(
      mainAxisSpacing: Style.cardSpace,
      crossAxisSpacing: Style.cardSpace,
      maxCrossAxisExtent: Pref.recommendCardWidth,
      childAspectRatio: Style.aspectRatio,
      mainAxisExtent: detailsHeight,
    );
  }

  Widget _buildBody(
    ColorScheme colorScheme,
    LoadingState<List<dynamic>?> loadingState,
    DiscoveryScope? desktop,
  ) {
    if (loadingState case Success(:final response)
        when desktop != null && response != null && response.isNotEmpty) {
      return RoseFeed(
        geometry: desktop.geometry,
        inline: desktop.inline,
        length: response.length,
        marker: controller.lastRefreshAt,
        loadMore: controller.onLoadMore,
        markerTile: Material(
          color: colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            onTap: controller.toTopAndRefresh,
            child: const Center(
              child: Text('上次看到这里\n点击刷新', textAlign: TextAlign.center),
            ),
          ),
        ),
        itemBuilder: (context, index) {
          final item = response[index] as BaseRcmdVideoItemModel;
          return VideoCardV(
            key: ObjectKey(item),
            videoItem: item,
            desktopLayout: DiscoveryLayout.grid,
            onRemove: () {
              final current = controller.loadingState.value.data;
              if (!mounted ||
                  current == null ||
                  !identical(current, response)) {
                return;
              }
              final before = current.length;
              controller.lastRefreshAt = DiscoveryPlan.remove(
                current,
                item,
                controller.lastRefreshAt,
              );
              if (current.length != before) {
                controller.loadingState.refresh();
              }
            },
          );
        },
      );
    }
    return switch (loadingState) {
      Loading() => _buildSkeleton,
      Success(:final response) =>
        response != null && response.isNotEmpty
            ? SliverGrid.builder(
                gridDelegate: gridDelegate,
                itemBuilder: (context, index) {
                  if (index == response.length - 1) {
                    controller.onLoadMore();
                  }
                  if (controller.lastRefreshAt != null) {
                    if (controller.lastRefreshAt == index) {
                      return GestureDetector(
                        onTap: () => controller
                          ..animateToTop()
                          ..showRefresh(),
                        child: Card(
                          child: Container(
                            alignment: Alignment.center,
                            padding: const .symmetric(horizontal: 10),
                            child: Text(
                              '上次看到这里\n点击刷新',
                              textAlign: .center,
                              style: TextStyle(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      );
                    }
                    final actualIndex = index > controller.lastRefreshAt!
                        ? index - 1
                        : index;
                    return VideoCardV(
                      videoItem: response[actualIndex],
                      onRemove: () {
                        if (controller.lastRefreshAt != null &&
                            actualIndex < controller.lastRefreshAt!) {
                          controller.lastRefreshAt =
                              controller.lastRefreshAt! - 1;
                        }
                        controller.loadingState
                          ..value.data!.removeAt(actualIndex)
                          ..refresh();
                      },
                    );
                  } else {
                    return VideoCardV(
                      videoItem: response[index],
                      onRemove: () => controller.loadingState
                        ..value.data!.removeAt(index)
                        ..refresh(),
                    );
                  }
                },
                itemCount: controller.lastRefreshAt != null
                    ? response.length + 1
                    : response.length,
              )
            : HttpError(onReload: controller.onReload),
      Error(:final errMsg) => HttpError(
        errMsg: errMsg,
        onReload: controller.onReload,
      ),
    };
  }

  Widget get _buildSkeleton => SliverGrid(
    gridDelegate: gridDelegate,
    delegate: const SliverSingleChildDelegate(
      count: 10,
      child: VideoCardVSkeleton(),
    ),
  );
}
