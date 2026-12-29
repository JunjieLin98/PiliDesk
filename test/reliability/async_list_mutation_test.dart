import 'dart:async';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/later_view_type.dart';
import 'package:PiliPlus/models_new/later/list.dart';
import 'package:PiliPlus/models_new/fav/fav_folder/list.dart';
import 'package:PiliPlus/pages/later/controller.dart';
import 'package:PiliPlus/pages/fav/video/controller.dart';
import 'package:PiliPlus/pages/fav/video/view.dart';
import 'package:PiliPlus/models_new/fav/fav_detail/media.dart';
import 'package:PiliPlus/models_new/fav/fav_pgc/list.dart';
import 'package:PiliPlus/pages/fav/pgc/controller.dart';
import 'package:PiliPlus/pages/fav_detail/controller.dart';
import 'package:dio/dio.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import 'offline_http.dart';

class FixtureFav extends FavDetailController {
  int reloads = 0;

  @override
  Future<void> onReload() async {
    reloads++;
  }
}

class FixturePgc extends FavPgcController {
  FixturePgc(super.type, super.followStatus);

  @override
  Future<void> queryData([bool isRefresh = true]) async {}
}

class FixtureFolder extends FavController {
  @override
  Future<void> queryData([bool isRefresh = true]) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final http = OfflineHttp(anonymous: true);

  FixtureFav favorite(List<(int, int)> ids) {
    final c = FixtureFav()..mediaId = 100;
    c.folderInfo.value.mediaCount = ids.length;
    c.loadingState.value = Success([
      for (final (id, type) in ids) FavDetailItemModel(id: id, type: type),
    ]);
    return c;
  }

  List<(int?, int?)> favKeys(FavDetailController c) =>
      c.loadingState.value.data!.map((e) => (e.id, e.type)).toList();

  FavPgcController pgc(List<int> ids) {
    final c = FavPgcController(1, 1);
    c.loadingState.value = Success([
      for (final id in ids) FavPgcItemModel(seasonId: id),
    ]);
    return c;
  }

  List<int?> pgcKeys(FavPgcController c) =>
      c.loadingState.value.data!.map((e) => e.seasonId).toList();

  Future<void> mount(WidgetTester tester) async {
    await tester.pumpWidget(
      GetMaterialApp(
        builder: FlutterSmartDialog.init(),
        home: const Scaffold(body: Text('fixture')),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> delayed(
    WidgetTester tester,
    Future<void> Function() action,
    void Function() change,
  ) async {
    await tester.runAsync(() async {
      final started = Completer<void>();
      final gate = Completer<void>();
      http.respond = (options) async {
        started.complete();
        await gate.future;
        return Response(
          requestOptions: options,
          data: {
            'code': 0,
            'result': {'toast': 'fixture'},
          },
        );
      };
      final pending = action();
      await started.future.timeout(const Duration(seconds: 5));
      change();
      gate.complete();
      await pending.timeout(const Duration(seconds: 5));
    });
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  }

  tearDown(Get.reset);

  testWidgets('favorite deletion locates id and type after list refresh', (
    tester,
  ) async {
    await mount(tester);
    final c = favorite([(7, 2), (7, 12), (9, 2)]);
    addTearDown(c.onDelete.call);
    await delayed(tester, () => c.onCancelFav(0, 7, 2), () {
      c.loadingState.value = Success([
        FavDetailItemModel(id: 9, type: 2),
        FavDetailItemModel(id: 7, type: 12),
        FavDetailItemModel(id: 7, type: 2),
      ]);
    });
    expect(favKeys(c), [(9, 2), (7, 12)]);
    expect(c.folderInfo.value.mediaCount, 2);
  });

  testWidgets(
    'duplicate deletion does not remove neighbor or decrement count',
    (tester) async {
      await mount(tester);
      final c = favorite([(7, 2), (9, 2)]);
      addTearDown(c.onDelete.call);
      await delayed(tester, () => c.onCancelFav(0, 7, 2), () {
        c.loadingState.value = Success([FavDetailItemModel(id: 9, type: 2)]);
        c.folderInfo.value.mediaCount = 1;
      });
      expect(favKeys(c), [(9, 2)]);
      expect(c.folderInfo.value.mediaCount, 1);
    },
  );

  testWidgets('favorite deletion during reload is safe when list absent', (
    tester,
  ) async {
    await mount(tester);
    final c = favorite([(7, 2)]);
    addTearDown(c.onDelete.call);
    await delayed(tester, () => c.onCancelFav(0, 7, 2), () {
      c.loadingState.value = LoadingState<List<FavDetailItemModel>?>.loading();
    });
    expect(c.loadingState.value.dataOrNull, isNull);
    expect(c.folderInfo.value.mediaCount, 1);
  });

  testWidgets('late favorite delete after close does not mutate', (
    tester,
  ) async {
    await mount(tester);
    final c = favorite([(7, 2), (9, 2)]);
    await delayed(tester, () => c.onCancelFav(0, 7, 2), c.onDelete.call);
    expect(c.isClosed, isTrue);
    expect(favKeys(c), [(7, 2), (9, 2)]);
    expect(c.folderInfo.value.mediaCount, 2);
  });

  testWidgets('PGC delete locates seasonId after list refresh', (tester) async {
    await mount(tester);
    final c = pgc([7, 9]);
    addTearDown(c.onDelete.call);
    await delayed(tester, () => c.pgcDel(0, 7), () {
      c.loadingState.value = Success([
        FavPgcItemModel(seasonId: 9),
        FavPgcItemModel(seasonId: 7),
      ]);
    });
    expect(pgcKeys(c), [9]);
  });

  testWidgets('PGC update moves only requested season after reorder', (
    tester,
  ) async {
    await mount(tester);
    final c = pgc([7, 9]);
    addTearDown(c.onDelete.call);
    await delayed(tester, () => c.onUpdate(0, 2, 7), () {
      c.loadingState.value = Success([
        FavPgcItemModel(seasonId: 9),
        FavPgcItemModel(seasonId: 7),
      ]);
    });
    expect(pgcKeys(c), [9]);
  });

  testWidgets('closed favorite cleanup cannot trigger pending reload', (
    tester,
  ) async {
    await mount(tester);
    final c = favorite([(7, 2)]);
    await tester.runAsync(() async {
      http.respond = (options) =>
          Response(requestOptions: options, data: {'code': 0});
      await c.cleanFav();
      c.onDelete();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(c.reloads, 0);
  });

  testWidgets(
    'batch PGC refresh with same list length keeps unrelated season',
    (tester) async {
      await mount(tester);
      final c = pgc([7])..isEnd = true;
      addTearDown(c.onDelete.call);
      c.loadingState.value.data!.first.checked = true;
      c.enableMultiSelect.value = true;
      await delayed(tester, () => c.onUpdateList(2), () {
        c.loadingState.value = Success([FavPgcItemModel(seasonId: 9)]);
      });
      expect(pgcKeys(c), [9]);
    },
  );

  testWidgets(
    'folder route return removes opened folder id not new row index',
    (tester) async {
      final c = Get.put<FavController>(FixtureFolder())
        ..isEnd = true
        ..loadingState.value = Success([
          FavFolderInfo(id: 7, fid: 1, title: 'fixture-a'),
          FavFolderInfo(id: 9, fid: 2, title: 'fixture-b'),
        ]);
      await tester.pumpWidget(
        GetMaterialApp(
          builder: FlutterSmartDialog.init(),
          home: const Scaffold(body: FavVideoPage()),
          getPages: [
            GetPage(
              name: '/favDetail',
              page: () => const Scaffold(body: Text('fixture-detail')),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('fixture-a'));
      await tester.pumpAndSettle();
      expect(find.text('fixture-detail'), findsOneWidget);
      c.loadingState.value = Success([
        FavFolderInfo(id: 9, fid: 2, title: 'fixture-b'),
        FavFolderInfo(id: 7, fid: 1, title: 'fixture-a'),
      ]);
      Get.back(result: true);
      await tester.pumpAndSettle();
      expect(c.loadingState.value.data!.map((e) => e.id), [9]);
    },
  );

  Future<void> dialogDelete(
    WidgetTester tester,
    void Function() launch,
    String confirm,
    void Function() change,
  ) async {
    final gate = Completer<void>();
    final started = Completer<void>();
    http.respond = (options) async {
      started.complete();
      await gate.future;
      return Response(requestOptions: options, data: {'code': 0});
    };
    launch();
    await tester.pumpAndSettle();
    await tester.tap(find.text(confirm));
    await tester.pump();
    for (var i = 0; i < 5 && !started.isCompleted; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(started.isCompleted, isTrue, reason: 'offline mutation entered');
    change();
    gate.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  }

  testWidgets('watch later delayed confirmation removes by aid after refresh', (
    tester,
  ) async {
    await mount(tester);
    final c = LaterController(LaterViewType.all);
    addTearDown(c.onDelete.call);
    c.baseCtr.counts[0] = 2;
    c.loadingState.value = Success([
      LaterItemModel(aid: 7),
      LaterItemModel(aid: 9),
    ]);
    await dialogDelete(
      tester,
      () => c.toViewDel(tester.element(find.text('fixture')), 0, 7),
      '\u786e\u8ba4\u79fb\u9664',
      () {
        c.loadingState.value = Success([
          LaterItemModel(aid: 9),
          LaterItemModel(aid: 7),
        ]);
      },
    );
    expect(c.loadingState.value.data!.map((e) => e.aid), [9]);
    expect(c.baseCtr.counts[0], 1);
  });

  testWidgets('favorite batch refresh does not clear a new unrelated list', (
    tester,
  ) async {
    await mount(tester);
    final c = favorite([(7, 2)])..isEnd = true;
    addTearDown(c.onDelete.call);
    c.loadingState.value.data!.first.checked = true;
    c.enableMultiSelect.value = true;
    await dialogDelete(tester, c.onRemove, '\u786e\u8ba4', () {
      c.loadingState.value = Success([FavDetailItemModel(id: 9, type: 2)]);
      c.folderInfo.value.mediaCount = 1;
    });
    expect(favKeys(c), [(9, 2)]);
    expect(c.folderInfo.value.mediaCount, 1);
  });

  FavPgcController destination(List<FavPgcItemModel> entries) {
    final c = Get.put<FavPgcController>(FixturePgc(1, 2), tag: '12');
    c.loadingState.value = Success(entries);
    return c;
  }

  testWidgets('PGC move avoids duplicating existing destination rows', (
    tester,
  ) async {
    await mount(tester);
    final c = pgc([7, 9]);
    addTearDown(c.onDelete.call);
    final row = FavPgcItemModel(seasonId: 7)..checked = true;
    final dest = destination([row]);
    dest.enableMultiSelect.value = true;
    dest.rxCount.value = 1;
    await delayed(tester, () => c.onUpdate(0, 2, 7), () {
      c.loadingState.value = Success([
        FavPgcItemModel(seasonId: 9),
        FavPgcItemModel(seasonId: 7),
      ]);
    });
    expect(pgcKeys(c), [9]);
    expect(pgcKeys(dest), [7]);
    expect(identical(dest.loadingState.value.data!.single, row), isTrue);
    expect(row.checked, isTrue);
    expect(dest.rxCount.value, 1);
  });

  testWidgets(
    'PGC batch moves current matching row and preserves other new selection',
    (tester) async {
      await mount(tester);
      final c = pgc([7, 9, 11]);
      addTearDown(c.onDelete.call);
      c.loadingState.value.data!.first.checked = true;
      c.enableMultiSelect.value = true;
      c.rxCount.value = 1;
      final dest = destination([FavPgcItemModel(seasonId: 9)]);
      final newSelected = FavPgcItemModel(seasonId: 11)..checked = true;
      final fresh = FavPgcItemModel(seasonId: 7)..checked = true;
      await delayed(tester, () => c.onUpdateList(2), () {
        c.loadingState.value = Success([
          newSelected,
          fresh,
          FavPgcItemModel(seasonId: 9),
        ]);
        c.rxCount.value = 2;
      });
      expect(pgcKeys(c), [11, 9]);
      expect(newSelected.checked, isTrue);
      expect(c.rxCount.value, 1);
      expect(c.enableMultiSelect.value, isTrue);
      expect(pgcKeys(dest), [7, 9]);
      expect(identical(dest.loadingState.value.data!.first, fresh), isTrue);
      expect(fresh.checked, isFalse);
    },
  );

  testWidgets(
    'matching favorite batch removes only target and decrements once',
    (tester) async {
      await mount(tester);
      final c = favorite([(7, 2), (9, 2)])..isEnd = true;
      addTearDown(c.onDelete.call);
      c.loadingState.value.data!.first.checked = true;
      c.enableMultiSelect.value = true;
      await dialogDelete(tester, c.onRemove, '\u786e\u8ba4', () {
        c.loadingState.value = Success([
          FavDetailItemModel(id: 9, type: 2),
          FavDetailItemModel(id: 7, type: 2),
        ]);
      });
      expect(favKeys(c), [(9, 2)]);
      expect(c.folderInfo.value.mediaCount, 1);
    },
  );
}
