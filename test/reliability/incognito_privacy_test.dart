import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';

import 'offline_http.dart';
import 'account_switch_races_test.dart' show fixture;

void main() {
  OfflineHttp(anonymous: true);
  late List<Account> savedModes;
  late LoginAccount owner, heartbeat;
  setUpAll(() async {
    GStorage.regAdapter();
    Accounts.account = await Hive.openBox<LoginAccount>('account');
    savedModes = List.of(Accounts.accountMode);
    AnonymousAccount().activated = true;
  });
  setUp(() async {
    await Accounts.account.clear();
    owner = fixture(111)..activated = true;
    heartbeat = fixture(222)..activated = true;
    owner.type.add(AccountType.main);
    heartbeat.type.add(AccountType.heartbeat);
    await Accounts.account.putAll({'111': owner, '222': heartbeat});
    Accounts.accountMode[AccountType.main.index] = owner;
    Accounts.accountMode[AccountType.heartbeat.index] = heartbeat;
    MineController.anonymity.value = false;
  });
  tearDown(() {
    Accounts.accountMode.setAll(0, savedModes);
    MineController.anonymity.value = false;
  });
  testWidgets('incognito is effective immediately before any dialog answer', (
    tester,
  ) async {
    await tester.pumpWidget(
      GetMaterialApp(
        builder: FlutterSmartDialog.init(),
        home: const Scaffold(body: Text('fixture')),
      ),
    );
    await tester.pumpAndSettle();
    MineController.onChangeAnonymity();
    final immediate = Accounts.heartbeat.isLogin;
    final shown = MineController.anonymity.value;
    SmartDialog.dismiss(result: false);
    await tester.pumpAndSettle();
    expect(shown, isTrue);
    expect(immediate, isFalse);
  });
  test('persisting temporary anonymous role removes old stored heartbeat assignment', () async {
    Accounts.accountMode[AccountType.heartbeat.index] = AnonymousAccount();
    await Accounts.set(AccountType.heartbeat, AnonymousAccount());
    expect(heartbeat.type.contains(AccountType.heartbeat), isFalse);
    expect(
      Accounts.account.values.where(
        (a) => a.type.contains(AccountType.heartbeat),
      ),
      isEmpty,
    );
  });
  test('exiting temporary anonymous role does not leave multiple stored heartbeats', () async {
    Accounts.accountMode[AccountType.heartbeat.index] = AnonymousAccount();
    await Accounts.set(AccountType.heartbeat, owner);
    expect(Accounts.heartbeat, same(owner));
    expect(heartbeat.type.contains(AccountType.heartbeat), isFalse);
    expect(
      Accounts.account.values.where(
        (a) => a.type.contains(AccountType.heartbeat),
      ),
      [owner],
    );
  });

  test(
    'stale permanent-mode answer cannot persist a newer temporary entry',
    () async {
      final stale = Accounts.enterTemporaryAnonymity();
      await Accounts.exitAnonymity();
      final current = Accounts.enterTemporaryAnonymity();
      await Accounts.commitPermanentAnonymity(stale);
      expect(Accounts.heartbeat.isLogin, false);
      expect(owner.type.contains(AccountType.heartbeat), isTrue);
      await Accounts.commitPermanentAnonymity(current);
      expect(owner.type.contains(AccountType.heartbeat), isFalse);
      expect(
        Accounts.account.values.where(
          (a) => a.type.contains(AccountType.heartbeat),
        ),
        isEmpty,
      );
    },
  );

  test(
    'direct heartbeat account replacement invalidates old permission token',
    () async {
      final stale = Accounts.enterTemporaryAnonymity();
      await Accounts.set(AccountType.heartbeat, owner);
      await Accounts.commitPermanentAnonymity(stale);
      expect(Accounts.heartbeat, same(owner));
      expect(owner.type.contains(AccountType.heartbeat), isTrue);
    },
  );
}
