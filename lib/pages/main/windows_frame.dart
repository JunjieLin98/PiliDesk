import 'dart:io' show Platform;

import 'package:PiliPlus/desktop/windows/keys.dart';
import 'package:PiliPlus/desktop/windows/navigation.dart';
import 'package:PiliPlus/desktop/windows/refresh.dart';
import 'package:PiliPlus/desktop/windows/shell.dart';
import 'package:PiliPlus/pages/home/view.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/pages/search/controller.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// The original navigator remains the owner of page state and pop scopes.
class WindowsFrame extends StatefulWidget {
  const WindowsFrame({super.key, required this.child, this.route = '/'});

  final Widget child;
  final String route;

  static Widget wrap(String route, Widget child) {
    if (!Platform.isWindows ||
        !Get.isRegistered<MainController>() ||
        !Get.find<MainController>().useSideBar) {
      return child;
    }
    return WindowsFrame(route: route, child: child);
  }

  @override
  State<WindowsFrame> createState() => _WindowsFrameState();
}

class _WindowsFrameState extends State<WindowsFrame> {
  final main = Get.find<MainController>();
  static const _tag = 'pilidesk-main-search';
  SSearchController get _search =>
      Get.isRegistered<SSearchController>(
        tag: _tag,
      )
      ? Get.find<SSearchController>(tag: _tag)
      : Get.put(
          SSearchController(_tag),
          tag: _tag,
        );
  final _refresh = WindowsRefreshCommand();
  final _focus = FocusNode();
  final _text = TextEditingController();
  bool get _root => widget.route == '/';

  @override
  void initState() {
    super.initState();
    if (widget.route == '/searchResult') {
      _text.text = Get.parameters['keyword'] ?? '';
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _switchTab(int index) {
    if (!_root) {
      if (!windowsNavigation.select()) return;
      if (index == main.selectedIndex.value) return;
    }
    main.setIndex(index);
  }

  void _open(String next) {
    if (widget.route == next) return;
    windowsNavigation.select(
      destination: next,
      open: () => Get.toNamed(next),
    );
  }

  void _refreshList() {
    if (!WindowsKeys.composing && !SmartDialog.checkExist()) {
      _refresh.run();
    }
  }

  void _submit() {
    final query = _text.text.trim();
    if (query.isEmpty) {
      _open('/search');
      return;
    }
    _focus.unfocus();
    final search = _search;
    search.controller.text = query;
    search.submit(allowAnotherResult: widget.route == '/searchResult');
  }

  @override
  Widget build(BuildContext context) {
    const library = [
      ('/history', '观看记录', Icons.history),
      ('/later', '稍后再看', Icons.watch_later_outlined),
      ('/fav', '收藏夹', Icons.star_border),
      ('/download', '离线缓存', Icons.download_outlined),
    ];
    return Obx(() {
      final current = main.selectedIndex.value;
      final selected = _root ? current : -1;
      final section = library
          .where((e) => e.$1 == widget.route)
          .firstOrNull
          ?.$2;
      final loggedIn = main.accountService.isLogin.value;
      void login() => Get.toNamed('/loginPage');
      void openAccount() {
        if (!loggedIn) return login();
        final index = main.navigationBars.indexWhere((p) => p == .mine);
        if (index < 0) {
          main.toMinePage();
        } else if (!_root || current != index) {
          _switchTab(index);
        }
      }

      final VoidCallback? refresh = !_root
          ? switch (widget.route) {
              '/download' || '/searchResult' => _refreshList,
              '/fav' ||
              '/later' ||
              '/history' ||
              '/whisper' when loggedIn => _refreshList,
              _ => null,
            }
          : switch (main.navigationBars[current]) {
              .home => () => main.homeController.showRefresh(),
              .dynamics when loggedIn =>
                () => main.dynamicController.showRefresh(),
              _ => null,
            };
      final shell = WindowsShell(
        startCompact: main.hideSideBarLabel,
        initialExpanded: main.desktopRailExpanded.value,
        labelCompact: !main.hideSideBarLabel,
        onExpansionChanged: (expanded) {
          main.desktopRailExpanded.value = expanded;
          Pref.windowsRailExpanded = expanded;
        },
        activeSection: widget.route == '/setting' ? '设置' : section,
        searchPage: widget.route == '/search',
        pages: [
          for (final (index, page) in main.navigationBars.indexed)
            (
              label: page == .home ? '发现' : page.label,
              icon: page == .home
                  ? const Icon(Icons.explore_outlined)
                  : page == .dynamics
                  ? Badge(
                      isLabelVisible: main.dynCount.value > 0,
                      label: main.dynamicBadgeMode == .number
                          ? Text(main.dynCount.value.toString())
                          : null,
                      child: index == selected ? page.selectIcon : page.icon,
                    )
                  : index == selected
                  ? page.selectIcon
                  : page.icon,
              onTap: () => _switchTab(index),
            ),
        ],
        selected: selected,
        library: [
          for (final (route, label, icon) in library)
            (
              label: label,
              icon: Icon(icon),
              onTap: () => _open(route),
            ),
        ],
        openSettings: () => _open('/setting'),
        search: _text,
        searchFocus: _focus,
        submit: _submit,
        refresh: refresh,
        refreshInPage: _root && main.navigationBars[current] == .home,
        account: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.route != '/whisper') msgBadge(main),
            const SizedBox(width: 6),
            Builder(
              builder: (context) {
                final colors = ColorScheme.of(context);
                return userAvatar(
                  colorScheme: colors.copyWith(
                    primary: colors.onSecondaryContainer,
                    onInverseSurface: colors.secondaryContainer,
                  ),
                  mainController: main,
                  onAccountTap: openAccount,
                );
              },
            ),
          ],
        ),
        child: section != null && widget.route != '/download'
            ? WindowsAccountGate(
                section: section,
                signedIn: loggedIn,
                onLogin: login,
                showBack: true,
                child: widget.child,
              )
            : widget.child,
      );
      if (_root) return shell;
      return WindowsRefreshScope(command: _refresh, child: shell);
    });
  }
}
