import 'dart:io';

import 'package:PiliPlus/desktop/windows/continuation.dart';
import 'package:PiliPlus/desktop/windows/library.dart';
import 'package:PiliPlus/desktop/windows/danmaku_panel.dart';
import 'package:PiliPlus/desktop/windows/discovery.dart';
import 'package:PiliPlus/desktop/windows/home.dart';
import 'package:PiliPlus/desktop/windows/playback.dart';
import 'package:PiliPlus/desktop/windows/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Optional offline review fixtures. Never read a user profile or the network.
void main() {
  group(
    'Windows fixtures',
    _previews,
    skip: !const bool.fromEnvironment('PILIDESK_PREVIEW'),
  );
}

void _previews() {
  setUpAll(() async {
    final fonts = {
      'Segoe UI Variable Text':
          '${Platform.environment["WINDIR"]}/Fonts/SegUIVar.ttf',
      'Segoe UI': '${Platform.environment["WINDIR"]}/Fonts/segoeui.ttf',
      'Microsoft YaHei UI': '${Platform.environment["WINDIR"]}/Fonts/msyh.ttc',
      'Microsoft YaHei': '${Platform.environment["WINDIR"]}/Fonts/msyh.ttc',
      'MaterialIcons':
          '${Platform.environment["FLUTTER_ROOT"]}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    };
    for (final entry in fonts.entries) {
      final loader = FontLoader(entry.key)
        ..addFont(File(entry.value).readAsBytes().then(ByteData.sublistView));
      await loader.load();
    }
  });
  for (final fixture in [
    'home-light',
    'home-dark',
    'home-grid',
    'home-snap',
    'library-light',
    'player-dark',
  ]) {
    final home = fixture.startsWith('home');
    final playing = fixture == 'player-dark';
    testWidgets('offline desktop preview: $fixture', (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = switch (fixture) {
          'home-dark' => const Size(1440, 900),
          'home-snap' => const Size(400, 530),
          'home-grid' => const Size(1920, 1080),
          _ => const Size(1280, 720),
        };
      final text = TextEditingController();
      final focus = FocusNode();
      final tabs = TabController(length: 3, vsync: tester);
      final capture = GlobalKey();
      final theme = ThemeData(
        fontFamily: 'Microsoft YaHei',
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xff3367bc),
          brightness: playing || fixture == 'home-dark'
              ? Brightness.dark
              : Brightness.light,
        ),
      );
      DesktopLink link(String label, IconData icon) => (
        label: label,
        icon: Icon(icon),
        onTap: () {},
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: RepaintBoundary(
            key: capture,
            child: Material(
              child: playing
                  ? WindowsPlayback(
                      fullScreen: false,
                      title: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 20),
                        child: Text('冬日漫步 · 离线布局样例'),
                      ),
                      controls: const Row(
                        children: [
                          SizedBox(width: 18),
                          Icon(Icons.play_arrow),
                          SizedBox(width: 12),
                          Text('布局预览 · 未加载视频'),
                          Spacer(),
                          Icon(Icons.fullscreen),
                          SizedBox(width: 18),
                        ],
                      ),
                      player: const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.play_circle_outline,
                              size: 64,
                              color: Colors.white,
                            ),
                            SizedBox(height: 16),
                            Text('离线布局样例 · 未加载视频'),
                          ],
                        ),
                      ),
                      intro: const ListTile(
                        title: Text('冬日漫步 · 城市与河岸'),
                        subtitle: Text('离线布局样例　｜　简介区域'),
                      ),
                      panel: WindowsDanmakuPanel(
                        readVisible: () => [
                          '阳光照到桥上的时候很美',
                          '这里的风景真好',
                          '想再看一次日落',
                        ],
                        send: () {},
                      ),
                    )
                  : WindowsShell(
                      pages: [
                        link('发现', Icons.explore_outlined),
                        link('动态', Icons.explore_outlined),
                        link('我的', Icons.person_outline),
                      ],
                      selected: home ? 0 : -1,
                      library: [
                        link('收藏夹', Icons.star_border),
                        link('稍后再看', Icons.watch_later_outlined),
                        link('观看记录', Icons.history),
                        link('离线缓存', Icons.download_outlined),
                      ],
                      activeSection: home ? null : '观看记录',
                      openSettings: () {},
                      search: text,
                      searchFocus: focus,
                      submit: () {},
                      refresh: home ? () {} : null,
                      refreshInPage: home,
                      account: const Icon(Icons.person_outline),
                      startCompact: false,
                      initialExpanded: true,
                      labelCompact: true,
                      child: home
                          ? _homeFixture(tabs, fixture != 'home-grid')
                          : Column(
                              children: [
                                const SizedBox(
                                  height: 76,
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 48,
                                    ),
                                    child: WindowsLibraryTitle('观看记录'),
                                  ),
                                ),
                                Expanded(
                                  child: ListView(
                                    children: [
                                      for (final (index, title) in const [
                                        '冬日漫步 · 城市与河岸',
                                        '记录乡间的日落',
                                        '厨房里的小实验',
                                        '山间露营手记',
                                        '从一张纸开始',
                                      ].indexed)
                                        WindowsHistoryRow(
                                          heading: index == 0
                                              ? '今天'
                                              : index == 3
                                              ? '昨天'
                                              : null,
                                          timestamp: 1735161600 - index * 1800,
                                          title: title,
                                          subtitle: '示例作者 · 离线布局样例',
                                          progress: index == 1
                                              ? -1
                                              : 35 + index * 15,
                                          duration: 206,
                                          thumbnail: const ColoredBox(
                                            color: Color(0xff879eab),
                                            child: Icon(Icons.movie_outlined),
                                          ),
                                          menu: const Icon(Icons.more_horiz),
                                          open: () {},
                                          select: () {},
                                          selecting: false,
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                    ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byKey(capture),
        matchesGoldenFile('goldens/$fixture.png'),
      );
      await tester.pumpWidget(const SizedBox());
      text.dispose();
      focus.dispose();
      tabs.dispose();
    });
  }
}

Widget _homeFixture(TabController tabs, bool featured) {
  const stories = [
    ('沿着河岸，走进清晨的城市', Icons.location_city_outlined),
    ('把傍晚留在镜头里', Icons.wb_twilight),
    ('面包出炉之前的五分钟', Icons.bakery_dining_outlined),
    ('山间露营手记', Icons.terrain_outlined),
    ('从一张纸开始', Icons.draw_outlined),
    ('周末去车站看火车', Icons.train_outlined),
    ('给窗台添一点绿', Icons.local_florist_outlined),
    ('第一次带着望远镜出门', Icons.nightlight_outlined),
  ];
  return LayoutBuilder(
    builder: (context, b) {
      final g = DiscoveryGeometry(b.maxWidth, featured, 1);
      final pane = ContinuationPane(
        title: '冬日漫步 · 城市与河岸',
        author: '离线布局样例',
        seconds: 45,
        duration: 201,
        cover: const ColoredBox(
          color: Color(0xff7e9195),
          child: Icon(Icons.landscape_outlined, size: 68),
        ),
        onResume: () {},
        onClose: () {},
        onAll: () {},
        inline: g.rail == 0,
        queue: [
          for (final story in stories.take(4))
            (
              cover: ColoredBox(
                color: const Color(0xff879eab),
                child: Icon(story.$2),
              ),
              title: story.$1,
              author: '示例作者',
              duration: '04:26',
              open: () {},
            ),
        ],
      );
      return Row(
        children: [
          Expanded(
            child: Column(
              children: [
                WindowsHomeTabs(
                  controller: tabs,
                  labels: const ['推荐', '热门', '直播'],
                  trailing: const Icon(Icons.view_module_outlined),
                  reselect: () {},
                ),
                Expanded(
                  child: CustomScrollView(
                    slivers: [
                      RoseFeed(
                        geometry: g,
                        inline: featured && g.rail == 0 ? pane : null,
                        length: stories.length,
                        marker: null,
                        loadMore: () {},
                        markerTile: const SizedBox.shrink(),
                        itemBuilder: (context, index) {
                          final (title, icon) = stories[index];
                          const swatches = [
                            Color(0xff426784),
                            Color(0xffad654f),
                            Color(0xff93704c),
                            Color(0xff3a7267),
                            Color(0xff655878),
                          ];
                          return DiscoveryCard(
                            layout: DiscoveryLayout.grid,
                            title: title,
                            author: '示例作者',
                            duration: '0${index + 1}:35',
                            views: '${index + 1}.2万',
                            comments: '${52 + index}',
                            menu: const Icon(Icons.more_vert, size: 18),
                            cover: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.bottomLeft,
                                  end: Alignment.topRight,
                                  colors: [
                                    swatches[index % 5],
                                    Color.lerp(
                                      swatches[index % 5],
                                      Colors.white,
                                      .42,
                                    )!,
                                  ],
                                ),
                              ),
                              child: Center(
                                child: Icon(
                                  icon,
                                  size: 48,
                                  color: Colors.white70,
                                ),
                              ),
                            ),
                            onOpen: () {},
                            onLater: () {},
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (g.rail > 0) SizedBox(width: g.rail, child: pane),
        ],
      );
    },
  );
}
