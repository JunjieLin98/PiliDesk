import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/pages/history/controller.dart';
import 'package:PiliPlus/pages/history/view.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import 'offline_http.dart';

void main() {
  final http = OfflineHttp(anonymous: true);
  setUp(() => GStorage.localCache.put(LocalCacheKey.historyPause, false));
  tearDown(Get.reset);
  testWidgets(
    'history route embedded in a desktop shell is released and reopened fresh',
    (tester) async {
      http.respond = (options) => Response(
        requestOptions: options,
        data: {
          'code': 0,
          'data': options.path == Api.historyStatus ? false : {'list': []},
        },
      );
      final visible = ValueNotifier(true);
      addTearDown(visible.dispose);
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: visible,
              builder: (context, show, _) =>
                  show ? const HistoryPage() : const SizedBox(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final first = HistoryController.activeRootFor(Accounts.history)!;
      final base = first.baseCtr;
      visible.value = false;
      await tester.pumpAndSettle();
      expect(first.isClosed, isTrue);
      expect(base.isClosed, isTrue);
      expect(HistoryController.activeRootFor(Accounts.history), isNull);
      visible.value = true;
      await tester.pumpAndSettle();
      final next = HistoryController.activeRootFor(Accounts.history)!;
      expect(identical(first, next), isFalse);
      expect(identical(base, next.baseCtr), isFalse);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'category release retains shared history owner and separate route state',
    (tester) async {
      http.respond = (options) => Response(
        requestOptions: options,
        data: {
          'code': 0,
          'data': options.path == Api.historyStatus ? false : {'list': []},
        },
      );
      await tester.pumpWidget(const GetMaterialApp(home: SizedBox()));
      final a = HistoryRouteScope(), b = HistoryRouteScope();
      final root = a.mount(null),
          child = a.mount('archive'),
          other = b.mount(null);
      addTearDown(() {
        a.dispose();
        b.dispose();
      });
      await tester.pumpAndSettle();
      expect(identical(root.baseCtr, child.baseCtr), isTrue);
      expect(identical(root.baseCtr, other.baseCtr), isFalse);
      root.baseCtr.enableMultiSelect.value = true;
      expect(child.baseCtr.enableMultiSelect.value, isTrue);
      expect(other.baseCtr.enableMultiSelect.value, isFalse);
      a.release('archive', child);
      expect(child.isClosed, isTrue);
      expect(root.baseCtr.isClosed, isFalse);
      expect(root.isClosed, isFalse);
      final newChild = a.mount('archive');
      expect(identical(child, newChild), isFalse);
      expect(identical(root.baseCtr, newChild.baseCtr), isTrue);
      a.dispose();
      expect(root.isClosed, isTrue);
      expect(newChild.isClosed, isTrue);
      expect(root.baseCtr.isClosed, isTrue);
      expect(other.isClosed, isFalse);
      expect(other.baseCtr.isClosed, isFalse);
      await tester.pumpAndSettle();
    },
  );
}
