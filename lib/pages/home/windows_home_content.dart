import 'dart:async';

import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/desktop/windows/continuation.dart';
import 'package:PiliPlus/desktop/windows/navigation.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/models_new/later/data.dart';
import 'package:PiliPlus/pages/history/controller.dart';
import 'package:PiliPlus/pages/history/widgets/item.dart';
import 'package:PiliPlus/pages/home/windows_resume.dart';
import 'package:PiliPlus/pages/later/controller.dart';
import 'package:PiliPlus/pages/later/widgets/video_card_h_later.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// This widget owns only the optional shelf. The original TabBarView remains
/// in the same element on every layout change, including privacy transitions.
class WindowsHomeContent extends StatefulWidget {
  const WindowsHomeContent({
    super.key,
    required this.main,
    required this.recommending,
    required this.enabled,
    required this.onClose,
    required this.child,
  });
  final MainController main;
  final bool recommending, enabled;
  final VoidCallback onClose;
  final Widget child;
  @override
  State<WindowsHomeContent> createState() => _WindowsHomeContentState();
}

class _WindowsHomeContentState extends State<WindowsHomeContent> {
  final _subscriptions = <StreamSubscription<dynamic>>[];
  Future<ResumeData?>? _result;
  Object? _owner;
  int _version = -1;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    void changed(dynamic _) {
      if (mounted) setState(() {});
    }

    _subscriptions.addAll([
      Accounts.account.watch().listen(changed),
      GStorage.localCache
          .watch(key: LocalCacheKey.historyPause)
          .listen(changed),
      widget.main.accountService.isLogin.listen(changed),
      MineController.anonymity.listen(changed),
      widget.main.selectedIndex.listen(changed),
    ]);
  }

  @override
  void dispose() {
    for (final s in _subscriptions) {
      s.cancel();
    }
    super.dispose();
  }

  bool get _allowed =>
      widget.enabled &&
      widget.main.accountService.isLogin.value &&
      ResumeLoader.permitted(
        Accounts.main.mid,
        Accounts.heartbeat.mid,
        MineController.anonymity.value,
        Pref.historyPause,
      );
  bool get _home =>
      widget.main.navigationBars[widget.main.selectedIndex.value] == .home;

  void _sync(bool current) {
    final owner = Accounts.main;
    if (!_allowed ||
        !identical(_owner, owner) ||
        _version != windowsNavigation.continuationRevision) {
      _owner = owner;
      _version = windowsNavigation.continuationRevision;
      _request++;
      _result = null;
    }
    if (!current ||
        !_home ||
        !widget.recommending ||
        !_allowed ||
        _result != null) {
      return;
    }
    final request = ++_request;
    bool allowed() =>
        mounted &&
        _request == request &&
        identical(owner, Accounts.main) &&
        _allowed;
    final account = Accounts.history;
    _result = ResumeLoader(
      isAllowed: allowed,
      history: () async {
        if (Get.isRegistered<HistoryController>(tag: 'all')) {
          final c = Get.find<HistoryController>(tag: 'all');
          if (c.account != account || c.baseCtr.pauseStatus.value) return [];
          return c.loadingState.value.dataOrNull ?? [];
        }
        // Do not read any history when the service reports a pause or
        // cannot confirm its privacy state. Never write that state here.
        if ((await UserHttp.historyStatus(account: account)).dataOrNull !=
                false ||
            !allowed()) {
          return [];
        }
        return (await UserHttp.historyList(
              type: 'all',
              account: account,
            )).dataOrNull?.list ??
            [];
      },
      later: () async {
        if (Get.isRegistered<LaterController>(tag: '0')) {
          final c = Get.find<LaterController>(tag: '0');
          if (c.mid != owner.mid) return null;
          return LaterData(
            list: c.loadingState.value.dataOrNull,
            count: c.baseCtr.counts.firstOrNull,
          );
        }
        return (await UserHttp.seeYouLater(page: 1, ps: 4)).dataOrNull;
      },
    ).load();
  }

  @override
  Widget build(BuildContext context) {
    _sync(ModalRoute.isCurrentOf(context) ?? true);
    return FutureBuilder<ResumeData?>(
      future: _result,
      builder: (context, state) {
        final data =
            state.connectionState == ConnectionState.done &&
                widget.recommending &&
                _allowed &&
                identical(_owner, Accounts.main)
            ? state.data
            : null;
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        return LayoutBuilder(
          builder: (context, bounds) {
            final g = DiscoveryGeometry(bounds.maxWidth, data != null, scale);
            final item = data?.item;
            final owner = _owner;
            bool canOpen() =>
                mounted &&
                identical(owner, Accounts.main) &&
                _allowed &&
                _home &&
                widget.recommending;
            final pane = data == null || item == null
                ? null
                : ContinuationPane(
                    title: item.title!,
                    author: item.authorName,
                    seconds: item.progress!,
                    duration: item.duration!,
                    cover: NetworkImgLayer.adaptive(
                      src: item.cover,
                      borderRadius: BorderRadius.zero,
                    ),
                    onResume: () {
                      if (canOpen()) onPushHistory(item);
                    },
                    onClose: widget.onClose,
                    onAll: () {
                      if (canOpen()) Get.toNamed('/later');
                    },
                    inline: g.rail == 0,
                    count: data.count,
                    queue: [
                      for (final e in data.queue)
                        (
                          title: e.title!,
                          author: e.owner?.name,
                          cover: NetworkImgLayer.adaptive(
                            src: e.pic,
                            borderRadius: BorderRadius.zero,
                          ),
                          duration: (e.duration ?? 0) > 0
                              ? ContinuationPane.clock(e.duration!)
                              : null,
                          open: () {
                            if (canOpen()) onPushLater(e);
                          },
                        ),
                    ],
                  );
            return Row(
              children: [
                Expanded(
                  child: DiscoveryScope(
                    geometry: g,
                    inline: g.rail == 0 ? pane : null,
                    child: widget.child,
                  ),
                ),
                if (g.rail > 0) SizedBox(width: g.rail, child: pane),
              ],
            );
          },
        );
      },
    );
  }
}
