import 'dart:async';
import 'dart:collection';

import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models_new/history/recent_playback.dart';
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/login_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:hive_ce/hive.dart';

/// A role's authorization identity at the moment an operation starts.
final class AccountRoleScope {
  AccountRoleScope(this.role)
    : account = Accounts.get(role),
      revision = Accounts.roleRevision(role);

  final AccountType role;
  final Account account;
  final int revision;

  bool get current =>
      revision == Accounts.roleRevision(role) &&
      identical(account, Accounts.get(role)) &&
      !(account is LoginAccount && (account as LoginAccount).isRetired);
}

abstract final class Accounts {
  static late final Box<LoginAccount> account;
  // This scalar is lazy and independent of the guest account/network setup.
  // ListBase intercepts every actual role replacement, including direct callers.
  static int _requestRevision = 0;
  static int _anonymityToken = 0;
  static int get requestRevision => _requestRevision;
  // Separate roles must not invalidate unrelated work, and an ABA switch
  // must never restore the authority of an in-flight request.
  static final _roleRevisions = List.filled(AccountType.values.length, 0);
  static final _roleChanges = StreamController<AccountType>.broadcast(
    sync: true,
  );
  static int roleRevision(AccountType role) => _roleRevisions[role.index];
  static Stream<AccountType> get roleChanges => _roleChanges.stream;
  static final List<Account> accountMode = _AccountModes(
    List.filled(AccountType.values.length, AnonymousAccount()),
  );
  static final _identity = Expando<Object>();
  static (Object, Object, Object)? _recentOwner;
  static RecentPlayback? _recent;

  static void clearRecentPlayback() {
    _recentOwner = null;
    _recent = null;
  }

  static RecentPlayback? get recentPlayback {
    if (!main.isLogin || !heartbeat.isLogin || Pref.historyPause) {
      clearRecentPlayback();
      return null;
    }
    // Account equality compares UIDs. An actual new login with the same UID
    // must receive a new, empty bucket. Expando does not retain account objects.
    Object identity(Account account) => _identity[account] ??= Object();
    final owner = (identity(main), identity(heartbeat), identity(video));
    if (_recentOwner != owner) {
      _recentOwner = owner;
      _recent = RecentPlayback();
    }
    return _recent;
  }

  static bool get isMainVip {
    final cached = Pref.userInfoCache;
    return main.isLogin && cached?.mid == main.mid && cached?.vipStatus == 1;
  }

  static bool get isVideoVip => main == video ? isMainVip : true;
  static Account get main => accountMode[AccountType.main.index];
  static Account get video => accountMode[AccountType.video.index];
  static Account get heartbeat => accountMode[AccountType.heartbeat.index];
  static Account get history {
    final heartbeat = Accounts.heartbeat;
    if (heartbeat is AnonymousAccount) {
      return Accounts.main;
    }
    return heartbeat;
  }
  // static set main(Account account) => set(AccountType.main, account);

  static Future<void> init() async {
    account = await Hive.openBox(
      'account',
      compactionStrategy: (int entries, int deletedEntries) {
        return deletedEntries > 2;
      },
    );
  }

  static void _restoreModes(Iterable<LoginAccount> stored) {
    accountMode.fillRange(0, accountMode.length, AnonymousAccount());
    for (final a in stored) {
      for (final t in a.type) {
        accountMode[t.index] = a;
      }
    }
  }

  static Future<void> _activateSelected() => Future.wait(
    (accountMode.toSet()..removeWhere((i) => i.activated)).map(
      Request.buvidActive,
    ),
  );

  static Future<void> refresh() {
    _restoreModes(account.values);
    return _activateSelected();
  }

  static Future<void> clear() async {
    clearRecentPlayback();
    for (final stored in [
      ...account.values,
      ...accountMode.whereType<LoginAccount>(),
    ]) {
      stored.retire();
    }
    accountMode.fillRange(0, accountMode.length, AnonymousAccount());
    final logout = LoginUtils.onLogoutMain(main);
    await Future.wait([account.clear(), logout]);
    await AnonymousAccount().delete();
    Request.buvidActive(AnonymousAccount());
  }

  static Future<void> deleteAll(Set<Account> accounts) async {
    clearRecentPlayback();
    final previousMain = main;
    for (int i = 0; i < AccountType.values.length; i++) {
      if (accounts.any((candidate) => identical(candidate, accountMode[i]))) {
        accountMode[i] = AnonymousAccount();
      }
    }
    final logout = !identical(previousMain, main)
        ? LoginUtils.onLogoutMain(main)
        : null;
    await Future.wait([
      ?logout,
      ...accounts.map((candidate) => candidate.delete()),
    ]);
  }

  // Login is an identity replacement, not merely another Hive write. Preserve
  // assigned roles of the same UID and retire previous instances before any
  // delayed response has a chance to persist them back into the box.
  static Future<void> installLogin(LoginAccount replacement) async {
    final key = replacement.mid.toString();
    final old = account.get(key);
    if (identical(old, replacement)) return;
    old?.retire();
    replacement.type.clear();
    var replacesMain = false;
    for (final role in AccountType.values) {
      final previous = accountMode[role.index];
      if (previous is LoginAccount && previous.mid == replacement.mid) {
        previous.retire();
        replacement.type.add(role);
        accountMode[role.index] = replacement;
        if (role == AccountType.main) replacesMain = true;
      }
    }
    if (replacement.type.isNotEmpty) clearRecentPlayback();
    final synchronization = replacesMain
        ? LoginUtils.prepareMainAccount(replacement)
        : null;
    await Future.wait([account.put(key, replacement), ?synchronization]);
    if (replacesMain && identical(main, replacement)) {
      await LoginUtils.onLoginMain(replacement, false);
    }
  }

  /// Privacy mode is effective before any delayed dialog or network work.
  /// Do not persist the temporary role until the user explicitly requests it.
  static int enterTemporaryAnonymity() {
    final guest = AnonymousAccount();
    accountMode[AccountType.heartbeat.index] = guest;
    final token = ++_anonymityToken;
    clearRecentPlayback();
    MineController.anonymity.value = true;
    if (!guest.activated) Request.buvidActive(guest);
    return token;
  }

  static Future<void> commitPermanentAnonymity(int token) {
    if (token != _anonymityToken ||
        heartbeat.isLogin ||
        !MineController.anonymity.value) {
      return Future.value();
    }
    return setModes({AccountType.heartbeat: heartbeat});
  }

  static Future<void> exitAnonymity() {
    _anonymityToken++;
    return setModes({AccountType.heartbeat: main});
  }

  static Future<void> set(AccountType key, Account account) =>
      setModes({key: account});

  static Future<void> setModes(Map<AccountType, Account> selection) async {
    final changed = <AccountType, Account>{};
    final affected = Set<Account>.identity();

    // Resolve and publish all roles synchronously before any disk or network
    // await. A second dialog cannot interleave a stale half of the first.
    for (final entry in selection.entries) {
      final role = entry.key;
      var target = entry.value;
      if (target is LoginAccount) {
        final stored = account.get(target.mid.toString());
        if (stored == null) continue;
        target = stored;
      }
      final previous = accountMode[role.index];
      var repairedHeartbeat = false;
      if (role == AccountType.heartbeat) {
        // A temporary anonymous override intentionally leaves the persisted
        // login role unchanged. A permanent switch must reconcile all stored
        // owners, not only the currently active (possibly anonymous) owner.
        for (final stored in account.values) {
          if (!identical(stored, target) && stored.type.remove(role)) {
            affected.add(stored);
            repairedHeartbeat = true;
          }
        }
      }
      if (identical(previous, target)) {
        if (role == AccountType.heartbeat &&
            (target.type.add(role) || repairedHeartbeat)) {
          changed[role] = target;
          affected.add(target);
        }
        continue;
      }
      previous.type.remove(role);
      accountMode[role.index] = target..type.add(role);
      changed[role] = target;
      affected
        ..add(previous)
        ..add(target);
    }
    if (changed.isEmpty) return;
    if (changed.keys.any((role) => role != AccountType.recommend)) {
      clearRecentPlayback();
    }
    final selectedMain = changed[AccountType.main];
    final selectedHeartbeat = changed[AccountType.heartbeat];
    if (selectedHeartbeat != null) {
      MineController.anonymity.value = !selectedHeartbeat.isLogin;
    }
    final synchronization = selectedMain == null
        ? null
        : LoginUtils.prepareMainAccount(selectedMain);
    await Future.wait([
      for (final owner in affected) ?owner.onChange(),
      ?synchronization,
    ]);
    final active = Set<Account>.identity();
    for (final entry in changed.entries) {
      if (identical(accountMode[entry.key.index], entry.value)) {
        active.add(entry.value);
      }
    }
    await Future.wait(
      active.where((owner) => !owner.activated).map(Request.buvidActive),
    );
    if (selectedMain != null &&
        selectedMain.isLogin &&
        identical(main, selectedMain)) {
      await LoginUtils.onLoginMain(selectedMain, false);
    }
  }

  @pragma("vm:prefer-inline")
  static Account get(AccountType key) {
    return accountMode[key.index];
  }

  static Future<void> importJsonAccount(Map<String, dynamic> json) async {
    final replacements = json.map(
      (key, value) => MapEntry(key, LoginAccount.fromJson(value)),
    );
    for (final entry in replacements.entries) {
      if (entry.key != entry.value.mid.toString()) {
        throw const FormatException('Account key does not match UID');
      }
    }
    final previousMain = main;
    for (final key in replacements.keys) {
      account.get(key)?.retire();
    }
    final merged = {
      for (final stored in account.values) stored.mid.toString(): stored,
      ...replacements,
    };
    final writing = account.putAll(replacements);
    _restoreModes(merged.values);
    final refreshing = _activateSelected();
    clearRecentPlayback();
    final selected = main;
    final synchronization = !identical(previousMain, selected)
        ? LoginUtils.prepareMainAccount(selected)
        : null;
    await Future.wait([writing, refreshing, ?synchronization]);
    MineController.anonymity.value = !Accounts.heartbeat.isLogin;
    if (selected.isLogin && identical(main, selected)) {
      await LoginUtils.onLoginMain(selected, false);
    }
  }
}

/// Preserve `List<Account>` semantics while detecting same-UID instance changes.
class _AccountModes extends ListBase<Account> {
  _AccountModes(this._items);
  final List<Account> _items;

  @override
  int get length => _items.length;

  @override
  set length(int value) => _items.length = value;

  @override
  Account operator [](int index) => _items[index];

  @override
  void operator []=(int index, Account value) {
    if (identical(_items[index], value)) return;
    _items[index] = value;
    Accounts._requestRevision++;
    Accounts._roleRevisions[index]++;
    if (index == AccountType.heartbeat.index) Accounts._anonymityToken++;
    Accounts._roleChanges.add(AccountType.values[index]);
  }
}
