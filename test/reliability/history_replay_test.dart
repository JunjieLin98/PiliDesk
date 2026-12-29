import 'package:PiliPlus/desktop/windows/continuation.dart';
import 'package:PiliPlus/http/loading_state.dart' show Success;
import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/models_new/history/history.dart';
import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/pages/history/controller.dart';
import 'package:PiliPlus/pages/history/widgets/item.dart';
import 'package:PiliPlus/pages/home/windows_home_content.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/pages/mine/widgets/history_item.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import 'offline_http.dart';

class _Home extends Fake implements MainController {
  @override
  final accountService = AccountService()..isLogin.value = true;
  @override
  final selectedIndex = 0.obs;
  @override
  final navigationBars = [NavigationBarType.home];
}

class _History extends HistoryController {
  _History(this.entry) : super('all');
  final HistoryItemModel entry;
  @override
  Future<void> historyStatus() => Future.value();
  @override
  Future<void> queryData([bool isRefresh = true]) {
    loadingState.value = Success([entry]);
    return Future.value();
  }
}

// In-memory account objects exercise identity boundaries without credentials.
void switchScope() {
  final jar = DefaultCookieJar();
  jar.domainCookies['bilibili.com'] = {
    '/': {'DedeUserID': SerializableCookie(Cookie('DedeUserID', '9000001'))},
  };
  final session = LoginAccount(cookieJar: jar);
  Accounts.accountMode.fillRange(0, Accounts.accountMode.length, session);
}

void main() {
  final http = OfflineHttp(anonymous: true);
  setUpAll(Accounts.init);
  setUp(() async {
    switchScope();
    await GStorage.setting.put(SettingBoxKey.autoPlayEnable, false);
    http.respond = (options) => Response(
      requestOptions: options,
      data: {
        'code': 0,
        'data': {'list': [], 'count': 0},
      },
    );
  });
  tearDown(Get.reset);
  for (final via in ['History', 'MineHistory', 'Continue Watching']) {
    testWidgets(
      '$via reopens A from latest backward seek without consuming the displayed row',
      (t) async {
        await t.binding.setSurfaceSize(const Size(1440, 900));
        addTearDown(() => t.binding.setSurfaceSize(null));
        final row = HistoryItemModel(
          title: '本地续播测试',
          history: History(oid: 42, cid: 84, business: 'archive'),
          cover: via == 'Continue Watching'
              ? 'https://fixture.invalid/cover.jpg'
              : null,
          duration: 300,
          progress: 90,
          viewAt: 1000,
          authorName: '离线样例',
        );
        final history = Get.put<HistoryController>(_History(row), tag: 'all');
        final opened = <int?>[];
        late VideoDetailController detail;
        final home = switch (via) {
          'History' => HistoryItem(
            desktop: true,
            item: row,
            ctr: history,
            onDelete: (_, _) {},
          ),
          'MineHistory' => MineHistoryItem(item: row, onPop: () {}),
          _ => WindowsHomeContent(
            main: _Home(),
            recommending: true,
            enabled: true,
            onClose: () {},
            child: const SizedBox.expand(),
          ),
        };
        await t.pumpWidget(
          GetMaterialApp(
            getPages: [
              GetPage(
                name: '/videoV',
                page: () {
                  opened.add(Get.arguments['progress'] as int?);
                  detail = Get.put(
                    VideoDetailController(),
                    tag: Get.arguments['heroTag'],
                  );
                  // An unavailable heartbeat must not erase the last local position.
                  detail.plPlayerController.enableHeart = false;
                  return const Scaffold(body: Text('播放器'));
                },
              ),
            ],
            home: Scaffold(body: home),
          ),
        );
        await t.pumpAndSettle();
        Future<void> open() async {
          if (via == 'Continue Watching') {
            expect(find.byType(ContinuationPane), findsOneWidget);
            await t.tap(find.text('继续播放'));
          } else {
            await t.tap(find.textContaining('本地续播测试').first);
          }
          await t.pumpAndSettle();
          expect(find.text('播放器'), findsOneWidget);
        }

        Future<void> back() async {
          detail.leavePlayback();
          Get.back();
          await t.pumpAndSettle();
          detail.plPlayerController.dispose();
          await t.pump();
        }

        await open();
        detail.playedTime = const Duration(milliseconds: 15350);
        await back();
        await open();
        await back();
        expect(row.progress, 90);
        expect(row.playbackProgress, 90000);
        expect(opened, [90000, 15350]);
      },
    );
  }
}
