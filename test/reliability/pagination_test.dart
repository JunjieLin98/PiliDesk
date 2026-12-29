import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/dynamics.dart';
import 'package:PiliPlus/http/loading_state.dart' hide Error;
import 'package:PiliPlus/http/loading_state.dart' as feed show Error;
import 'package:PiliPlus/http/member.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';

import 'offline_http.dart';

Map<String, Object?> page(
  String? offset, {
  bool filtered = true,
  bool more = true,
}) => {
  'has_more': more,
  'offset': offset,
  'items': [
    {
      'id_str': 'item',
      'modules': {
        'module_dynamic': {
          'desc': {'text': filtered ? 'excluded' : 'visible'},
        },
      },
    },
  ],
};
void main() {
  final http = OfflineHttp();
  setUp(() async {
    DynamicsDataModel.banWordForDyn = RegExp('excluded');
    DynamicsDataModel.enableFilter = true;
    DynamicsDataModel.antiGoodsDyn = false;
    await GStorage.localCache.putAll({
      LocalCacheKey.timeStamp: DateTime.now().millisecondsSinceEpoch,
      LocalCacheKey.mixinKey: 'a' * 32,
    });
  });
  for (final member in [false, true]) {
    group(member ? 'memberDynamic' : 'followDynamic', () {
      late List<String?> calls;
      setUp(() => calls = []);
      Future<LoadingState<DynamicsDataModel>> run(
        Map<String, Object?> Function(String?) fakePage,
      ) async {
        http.respond = (options) {
          final path = options.path;
          final params = options.queryParameters;
          expect(path, member ? Api.memberDynamic : Api.followDynamic);
          final cursor = params['offset'] as String?;
          calls.add(cursor);
          // A fixture safety ceiling turns the legacy unbounded recursion into
          // a deterministic red test rather than permitting a hang.
          if (calls.length > 12) {
            throw StateError('cursor loop exceeded budget');
          }
          return Response<dynamic>(
            requestOptions: RequestOptions(path: path),
            data: {'code': 0, 'data': fakePage(cursor)},
          );
        };
        return member
            ? await MemberHttp.memberDynamic(mid: 1, offset: 'A')
            : await DynamicsHttp.followDynamic(offset: 'A');
      }

      void expectTerminal(LoadingState<DynamicsDataModel> result) {
        expect(result, isA<Success<DynamicsDataModel>>());
        final data = (result as Success<DynamicsDataModel>).response;
        expect(
          data.hasMore,
          isFalse,
          reason: 'UI must not fetch a stalled cursor again',
        );
      }

      test('repeated filtered cursor stops after one request', () async {
        final result = await run((_) => page('A'));
        expect(calls, ['A']);
        expectTerminal(result);
      });
      test(
        'empty filtered cursor stops without sending an empty cursor',
        () async {
          final result = await run((_) => page(''));
          expect(calls, ['A']);
          expectTerminal(result);
        },
      );
      test('null filtered cursor stops without restarting the feed', () async {
        final result = await run((_) => page(null));
        expect(calls, ['A']);
        expectTerminal(result);
      });
      test(
        'multi-step A-B-A filtered loop terminates without repeated fetch',
        () async {
          final result = await run((cursor) => page(cursor == 'A' ? 'B' : 'A'));
          expect(calls, ['A', 'B']);
          expectTerminal(result);
        },
      );
      test(
        'valid filtered A-B-C progression returns visible item and cursor',
        () async {
          final result = await run(
            (cursor) => switch (cursor) {
              'A' => page('B'),
              'B' => page('C'),
              _ => page('D', filtered: false),
            },
          );
          expect(calls, ['A', 'B', 'C']);
          final data = (result as Success<DynamicsDataModel>).response;
          expect(data.items!.single.idStr, 'item');
          expect(data.offset, 'D');
          expect(data.hasMore, isTrue);
        },
      );
      test('whitespace-only filtered cursor is terminal', () async {
        final result = await run((_) => page('   '));
        expect(calls, ['A']);
        expectTerminal(result);
      });
      test(
        'visible page with repeated cursor retains content, stops pagination',
        () async {
          final result = await run((_) => page('A', filtered: false));
          expect(calls, ['A']);
          expectTerminal(result);
          expect(
            (result as Success<DynamicsDataModel>).response.items!.single.idStr,
            'item',
          );
        },
      );
      test('unique cursor sequence of all-filtered pages has bounded request count', () async {
        final result = await run((cursor) {
          final n = cursor == 'A' ? 1 : int.parse(cursor!) + 1;
          return page(n.toString());
        });
        expect(calls, ['A', '1', '2', '3', '4', '5', '6', '7', '8', '9']);
        expectTerminal(result);
        expect(
          (result as Success<DynamicsDataModel>)
              .response
              .paginationLimitReached,
          isTrue,
        );
      });
      test('visible content on last allowed page is retained with valid next cursor', () async {
        final result = await run((cursor) {
          final n = cursor == 'A' ? 1 : int.parse(cursor!) + 1;
          return page(n.toString(), filtered: n < 10);
        });
        expect(calls, ['A', '1', '2', '3', '4', '5', '6', '7', '8', '9']);
        final data = (result as Success<DynamicsDataModel>).response;
        expect(data.items!.single.idStr, 'item');
        expect(data.offset, '10');
        expect(data.hasMore, isTrue);
      });
      test('transport exception is returned as Error rather than leaving the UI loading', () async {
        final result = await run(
          (_) => throw StateError('synthetic transport failure'),
        );
        expect(calls, ['A']);
        expect(result, isA<feed.Error>());
      });
      test(
        'filtering at genuine end returns empty terminal without re-fetch',
        () async {
          final result = await run((_) => page('B', more: false));
          expect(calls, ['A']);
          expectTerminal(result);
        },
      );
    });
  }
}
