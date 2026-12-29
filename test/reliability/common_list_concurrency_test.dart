import 'dart:async';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/api.dart';
import 'package:dio/dio.dart';
import 'package:PiliPlus/models_new/history/data.dart';
import 'package:PiliPlus/pages/history_search/controller.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/pages/common/common_data_controller.dart';
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:PiliPlus/pages/rcmd/controller.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'offline_http.dart';

Success<List<int>> mutableRows(List<int> values) =>
    Success(List<int>.of(values));

class Rows extends CommonListController<List<int>, int> {
  final requests = <int>[];
  late Future<LoadingState<List<int>>> Function(int) respond;
  int responseHooks = 0;

  @override
  Future<LoadingState<List<int>>> customGetData() {
    requests.add(page);
    return respond(page);
  }

  @override
  bool customHandleResponse(bool isRefresh, Success<List<int>> response) {
    responseHooks++;
    return false;
  }
}

class Data extends CommonDataController<int, int> {
  late Future<LoadingState<int>> Function() respond;

  @override
  Future<LoadingState<int>> customGetData() => respond();
}

class FixtureHistorySearch extends HistorySearchController {
  int requests = 0;
  @override
  Future<LoadingState<HistoryData>> customGetData() async {
    requests++;
    return Success(HistoryData(list: []));
  }
}

class BrokenRcmd extends RcmdController {
  @override
  Future<LoadingState> customGetData() async => const Error('offline fixture');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final http = OfflineHttp(anonymous: true);
  late List<Account> savedModes;
  setUpAll(() async {
    GStorage.regAdapter();
    Accounts.account = await Hive.openBox<LoginAccount>(
      'list-fixture-accounts',
    );
    savedModes = List.of(Accounts.accountMode);
  });
  tearDown(() {
    Accounts.accountMode.setAll(0, savedModes);
  });

  test('list parsing exception releases lock and allows a retry', () async {
    final c = Rows();
    addTearDown(c.onDelete.call);
    c.respond = (_) async =>
        throw const FormatException('fixture parse failure');
    await c.queryData();
    expect(c.isLoading, isFalse);
    expect(c.loadingState.value, isA<Error>());
    expect(c.page, 1);
    c.respond = (_) async => mutableRows(const [7]);
    await c.onRefresh();
    expect(c.loadingState.value.data, [7]);
    expect(c.page, 2);
    expect(c.isLoading, isFalse);
  });

  test(
    'refresh supersedes in-flight pagination and retains correct cursor',
    () async {
      final c = Rows();
      addTearDown(c.onDelete.call);
      c.respond = (_) async => mutableRows(const [1]);
      await c.queryData();
      final old = Completer<LoadingState<List<int>>>();
      final fresh = Completer<LoadingState<List<int>>>();
      c.respond = (page) => page == 2 ? old.future : fresh.future;
      final pending = c.onLoadMore();
      final refreshed = c.onRefresh();
      expect(c.requests, [1, 2, 1]);
      fresh.complete(mutableRows(const [10]));
      await refreshed;
      old.complete(mutableRows(const [2]));
      await pending;
      expect(c.loadingState.value.data, [10]);
      expect(c.page, 2);
      expect(c.responseHooks, 2);
      expect(c.isLoading, isFalse);
    },
  );

  test('late old failure cannot overwrite latest successful refresh', () async {
    final c = Rows();
    addTearDown(c.onDelete.call);
    final old = Completer<LoadingState<List<int>>>();
    c.respond = (_) => old.future;
    final pending = c.queryData();
    c.respond = (_) async => mutableRows(const [9]);
    await c.onReload();
    old.complete(const Error('stale fixture'));
    await pending;
    expect(c.loadingState.value.data, [9]);
    expect(c.responseHooks, 1);
    expect(c.isLoading, isFalse);
    expect(c.page, 2);
  });

  test(
    'after close, delayed list response does not mutate or call hooks',
    () async {
      final c = Rows();
      final gate = Completer<LoadingState<List<int>>>();
      c.respond = (_) => gate.future;
      final pending = c.queryData();
      c.onDelete();
      gate.complete(mutableRows(const [99]));
      await pending;
      expect(c.loadingState.value, isA<Loading>());
      expect(c.responseHooks, 0);
      expect(c.page, 1);
      expect(c.isLoading, isFalse);
    },
  );

  test(
    'old response after actual account mode change cannot render previous data',
    () async {
      final c = Rows();
      addTearDown(c.onDelete.call);
      final gate = Completer<LoadingState<List<int>>>();
      c.respond = (_) => gate.future;
      final pending = c.queryData();
      final account = LoginAccount(
        cookieJar: BiliCookieJar.fromJson({
          'DedeUserID': '87654',
          'SESSDATA': 'fixture-session',
          'bili_jct': 'fixture-csrf',
        }),
        buvid: 'fixture-buvid',
      )..activated = true;
      await Accounts.account.put('87654', account);
      await Accounts.setModes({AccountType.recommend: account});
      gate.complete(mutableRows(const [111]));
      await pending;
      expect(c.loadingState.value, isNot(isA<Success>()));
      expect(c.responseHooks, 0);
      expect(c.isLoading, isFalse);
      c.respond = (_) async => mutableRows(const [222]);
      await c.onRefresh();
      expect(c.loadingState.value.data, [222]);
    },
  );

  test(
    'data controller exceptions allow retry and newer refresh overrides old',
    () async {
      final c = Data();
      addTearDown(c.onDelete.call);
      c.respond = () async =>
          throw const FormatException('fixture parse failure');
      await c.queryData();
      expect(c.isLoading, isFalse);
      expect(c.loadingState.value, isA<Error>());
      final old = Completer<LoadingState<int>>();
      c.respond = () => old.future;
      final pending = c.queryData();
      c.respond = () async => const Success(12);
      await c.onRefresh();
      old.complete(const Success(1));
      await pending;
      expect(c.loadingState.value.data, 12);
      expect(c.isLoading, isFalse);
    },
  );

  test(
    'recommendation cold startup error does not leave an eternal skeleton',
    () async {
      final c = BrokenRcmd()..enableSaveLastData = true;
      addTearDown(c.onDelete.call);
      await c.queryData();
      expect(c.loadingState.value, isA<Error>());
      expect(c.isLoading, isFalse);
      c.loadingState.value = mutableRows(const [7]);
      await c.queryData();
      expect(c.loadingState.value.data, [
        7,
      ], reason: 'real cached data survives refresh error');
    },
  );

  test('ordinary pagination is still serialized', () async {
    final c = Rows();
    addTearDown(c.onDelete.call);
    c.respond = (_) async => mutableRows(const [1]);
    await c.queryData();
    final old = Completer<LoadingState<List<int>>>();
    c.respond = (_) => old.future;
    final pending = c.onLoadMore();
    await c.onLoadMore();
    expect(c.requests, [1, 2]);
    old.complete(mutableRows(const [2]));
    await pending;
    expect(c.loadingState.value.data, [1, 2]);
    expect(c.page, 3);
  });

  test(
    'a history search bound to the old account cannot fetch after role change',
    () async {
      final c = FixtureHistorySearch();
      addTearDown(c.onDelete.call);
      c.editController.text = 'fixture';
      final replacement = LoginAccount(
        cookieJar: BiliCookieJar.fromJson({
          'DedeUserID': '87655',
          'SESSDATA': 'fixture-new-session',
          'bili_jct': 'fixture-csrf',
        }),
        buvid: 'fixture-buvid',
      )..activated = true;
      await Accounts.account.put('87655', replacement);
      await Accounts.setModes({AccountType.heartbeat: replacement});
      await c.onRefresh();
      expect(c.requests, 0);
      expect(c.loadingState.value, isA<Error>());
      expect(c.isLoading, isFalse);
    },
  );

  test('HTTP 200 malformed history response releases lock and real endpoint retries', () async {
    final c = HistorySearchController();
    addTearDown(c.onDelete.call);
    c.editController.text = 'fixture';
    var requests = 0;
    http.respond = (request) {
      expect(request.path, Api.searchHistory);
      requests++;
      return Response(
        requestOptions: request,
        data: requests == 1
            ? '<html>fixture gateway</html>'
            : {
                'code': 0,
                'data': {'list': []},
              },
      );
    };
    await c.onRefresh();
    expect(c.loadingState.value, isA<Error>());
    expect(c.isLoading, isFalse);
    await c.onRefresh();
    expect(c.loadingState.value, isA<Success>());
    expect(c.loadingState.value.data, isEmpty);
    expect(c.isLoading, isFalse);
    expect(requests, 2);
  });

  test('new account pagination restarts at first page and never appends old cached rows', () async {
    final c = Rows();
    addTearDown(c.onDelete.call);
    c.respond = (_) async => mutableRows(const [1]);
    await c.queryData();
    expect(c.page, 2);
    final replacement = LoginAccount(
      cookieJar: BiliCookieJar.fromJson({
        'DedeUserID': '87656',
        'SESSDATA': 'fixture-later-session',
        'bili_jct': 'fixture-csrf',
      }),
      buvid: 'fixture-buvid',
    )..activated = true;
    await Accounts.account.put('87656', replacement);
    await Accounts.setModes({AccountType.recommend: replacement});
    c.respond = (_) async => mutableRows(const [2]);
    await c.onLoadMore();
    expect(c.requests, [1, 1]);
    expect(c.loadingState.value.data, [2]);
    expect(c.page, 2);
  });
}
