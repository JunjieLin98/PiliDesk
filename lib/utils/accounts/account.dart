// ignore_for_file: non_constant_identifier_names

import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/refresh.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/services/logger.dart' show logger;
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/grpc_headers.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/login_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart' show Options;
import 'package:hive_ce/hive.dart';

sealed class Account {
  Map<String, dynamic>? toJson() => null;

  Future<void>? onChange() => null;

  Set<AccountType> get type => const {};

  bool get activated => false;

  set activated(bool value) => throw UnimplementedError();

  String? get accessKey => throw UnimplementedError();

  DefaultCookieJar get cookieJar => throw UnimplementedError();

  String get csrf => throw UnimplementedError();

  Future<void> delete() => throw UnimplementedError();

  Map<String, String> get headers => throw UnimplementedError();

  Map<String, String> get grpcHeaders => throw UnimplementedError();

  bool get isLogin => throw UnimplementedError();

  int get mid => throw UnimplementedError();

  String? get refresh => throw UnimplementedError();

  set buvid(String value) => throw UnimplementedError();
  String get buvid => throw UnimplementedError();

  int? get _expiresIn => null;
  int? get expiresIn => _expiresIn;

  const Account();
}

@HiveType(typeId: 9)
class LoginAccount extends Account {
  @override
  final bool isLogin = true;
  @override
  @HiveField(0)
  final DefaultCookieJar cookieJar;
  String? _accessKey;
  @override
  @HiveField(1)
  String? get accessKey => _accessKey;
  String? _refresh;
  @override
  @HiveField(2)
  String? get refresh => _refresh;
  @override
  @HiveField(3)
  final Set<AccountType> type;

  late String _buvid = AnonymousAccount()._buvid;
  @override
  @HiveField(4)
  String get buvid => _buvid;
  @override
  set buvid(String value) {
    if (_buvid == value) return;
    _buvid = value;
    _grpcHeaders = null;
    onChange();
  }

  @override
  @HiveField(5)
  int? _expiresIn;

  @override
  bool activated = false;

  @override
  late final int mid = int.parse(_midStr);

  @override
  late final Map<String, String> headers = {
    ...Constants.baseHeaders,
    'x-bili-mid': _midStr,
    'x-bili-aurora-eid': IdUtils.genAuroraEid(mid),
  };

  Map<String, String>? _grpcHeaders;

  @override
  Map<String, String> get grpcHeaders =>
      _grpcHeaders ??= GrpcHeaders.newHeaders(this);

  @override
  String get csrf =>
      cookieJar.domainCookies['bilibili.com']!['/']!['bili_jct']!.cookie.value;

  bool _hasDelete = false;

  bool get isRetired => _hasDelete;

  void retire() {
    _hasDelete = true;
    _accessKey = null;
    _refresh = null;
    _grpcHeaders = null;
  }

  @override
  Future<void> delete() {
    final key = _midStr;
    final isCurrent = identical(_box.get(key), this);
    retire();
    return Future.wait([
      cookieJar.deleteAll(),
      if (isCurrent) _box.delete(key),
    ]);
  }

  @override
  Future<void>? onChange() {
    if (_hasDelete) return null;
    return _box.put(_midStr, this);
  }

  @override
  Map<String, dynamic> toJson() => {
    'cookies': cookieJar.toJson(),
    'accessKey': accessKey,
    'refresh': refresh,
    'buvid': buvid,
    'type': type.map((i) => i.index).toList(),
    'expires_in': ?expiresIn,
  };

  late final String _midStr = cookieJar
      .domainCookies['bilibili.com']!['/']!['DedeUserID']!
      .cookie
      .value;

  late final Box<LoginAccount> _box = Accounts.account;

  LoginAccount({
    required this.cookieJar,
    this._accessKey,
    this._refresh,
    Set<AccountType>? type,
    String? buvid,
    this._expiresIn,
  }) : type = type ?? {} {
    if (buvid != null) _buvid = buvid;
  }

  factory LoginAccount.fromJson(Map json) => LoginAccount(
    cookieJar: BiliCookieJar.fromJson(json['cookies']),
    accessKey: json['accessKey'],
    refresh: json['refresh'],
    type: (json['type'] as Iterable?)
        ?.map((i) => AccountType.values[i])
        .toSet(),
    buvid: json['buvid'],
    expiresIn: json['expires_in'],
  );

  static int get _nowInSeconds => DateTime.now().millisecondsSinceEpoch ~/ 1000;

  Future<void>? _refreshInFlight;

  bool get _isStoredAccount =>
      !_hasDelete && identical(_box.get(_midStr), this);

  Future<void> refreshTokenIfNeeded([_]) {
    final current = _refreshInFlight;
    if (current != null) return current;
    final pending = _refreshStoredAccount().whenComplete(() {
      _refreshInFlight = null;
    });
    _refreshInFlight = pending;
    return pending;
  }

  Future<void> _refreshStoredAccount() async {
    try {
      if (!_isStoredAccount ||
          _accessKey?.isNotEmpty != true ||
          _refresh?.isNotEmpty != true) {
        return;
      }
      var expiresIn = _expiresIn;
      if (expiresIn == null) {
        final oauthInfo = await RefreshHttp.oauthInfo(this);
        if (!_isStoredAccount) return;
        if (oauthInfo case Success(:final response)) {
          final lifetime = response['expires_in'];
          if (lifetime is! int || lifetime <= 0) return;
          _expiresIn = expiresIn = _nowInSeconds + lifetime;
          await onChange();
        }
      }
      if (!_isStoredAccount ||
          expiresIn == null ||
          expiresIn - _nowInSeconds >= 5 * Duration.secondsPerDay) {
        return;
      }

      final refreshResult = await RefreshHttp.refreshToken(this);
      if (!_isStoredAccount) return;
      if (refreshResult case Success(:final response)) {
        if (response['status'] != 0) return;
        final cookieInfo = response['cookie_info'];
        final tokenInfo = response['token_info'];
        if (cookieInfo is! Map || tokenInfo is! Map) return;
        final rawCookies = cookieInfo['cookies'];
        final access = tokenInfo['access_token'];
        final refresh = tokenInfo['refresh_token'];
        final lifetime = tokenInfo['expires_in'];
        if (rawCookies is! List ||
            access is! String ||
            access.isEmpty ||
            refresh is! String ||
            refresh.isEmpty ||
            lifetime is! int ||
            lifetime <= 0) {
          return;
        }

        const allowedCookies = {
          'SESSDATA',
          'bili_jct',
          'DedeUserID',
          'DedeUserID__ckMd5',
          'sid',
        };
        final values = <String, String>{};
        for (final raw in rawCookies) {
          if (raw is! Map) return;
          final key = raw['name'];
          if (key is! String || !allowedCookies.contains(key)) continue;
          final value = raw['value'];
          if (values.containsKey(key) || value is! String || value.isEmpty) {
            return;
          }
          values[key] = value;
        }
        final session = values['SESSDATA'];
        if (session == null ||
            values['bili_jct'] == null ||
            (values.containsKey('DedeUserID') &&
                values['DedeUserID'] != _midStr)) {
          return;
        }

        // Construct and validate the complete replacement before confirming.
        // No cookie or token is published from the preliminary response.
        final now = _nowInSeconds;
        values['b_nut'] = now.toString();
        final updatedCookies = {
          for (final entry in values.entries)
            entry.key: SerializableCookie(
              Cookie(entry.key, entry.value)
                ..setBiliDomain()
                ..secure = true
                ..httpOnly = entry.key == 'SESSDATA',
            ),
        };
        if (!_isStoredAccount) return;
        final confirm = await RefreshHttp.confirmRefresh(
          this,
          session: session,
        );
        if (!_isStoredAccount || !confirm.isSuccess) return;

        // Commit together, with no await between token and cookie publication.
        _accessKey = access;
        _refresh = refresh;
        _expiresIn = now + lifetime;
        _grpcHeaders = null;
        ((cookieJar.domainCookies['bilibili.com'] ??= {})['/'] ??= {}).addAll(
          updatedCookies,
        );
        await onChange();

        if (_isStoredAccount && identical(Accounts.main, this)) {
          await LoginUtils.setWebCookie(this);
        }
      }
    } catch (_) {
      // A failing refresh must not surface credentials or abort app startup.
      logger.w('Account refresh did not complete');
    }
  }

  @override
  int get hashCode => mid.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is LoginAccount && mid == other.mid);
}

class AnonymousAccount extends Account {
  @override
  final bool isLogin = false;
  @override
  final DefaultCookieJar cookieJar = DefaultCookieJar();
  @override
  final String? accessKey = null;
  @override
  final String? refresh = null;
  @override
  final Set<AccountType> type = {};
  @override
  final int mid = 0;
  @override
  final String csrf = '';
  @override
  final Map<String, String> headers = Constants.baseHeaders;

  @override
  late final Map<String, String> grpcHeaders = GrpcHeaders.newHeaders(this);

  @override
  bool activated = true;

  late String _buvid = Pref.buvid;
  @override
  String get buvid => _buvid;
  @override
  set buvid(String value) {
    if (_buvid == value) return;
    _buvid = value;
    grpcHeaders.addAll(GrpcHeaders.newHeaders(this));
    GStorage.setting.put(SettingBoxKey.buvid, value);
  }

  @override
  Future<void> delete() {
    grpcHeaders['x-bili-fawkes-req-bin'] = GrpcHeaders.fawkes;
    return cookieJar.deleteAll().whenComplete(_getBuvid);
  }

  static final _instance = AnonymousAccount._();

  AnonymousAccount._() {
    _getBuvid();
  }

  Future<void> _getBuvid() async {
    try {
      final res = await Request().get(
        '/x/frontend/finger/spi',
        options: Options(extra: {'account': const NoAccount()}),
      );
      final resData = res.data;
      if (resData['code'] == 0) {
        final data = resData['data'];
        final String b3 = data['b_3'];
        final String b4 = data['b_4'];
        final bnut = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
        (cookieJar.domainCookies['bilibili.com'] ??= {
            '/': {},
          })['/']!
          ..['buvid3'] = SerializableCookie(
            Cookie('buvid3', b3)..setBiliDomain(),
          )
          ..['b_nut'] = SerializableCookie(
            Cookie('b_nut', bnut)..setBiliDomain(),
          )
          ..['buvid4'] = SerializableCookie(
            Cookie('buvid4', b4)..setBiliDomain(),
          );
      } else {
        throw resData;
      }
    } catch (_) {
      cookieJar.setBuvid3();
    }
  }

  factory AnonymousAccount() => _instance;

  @override
  int get hashCode => cookieJar.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AnonymousAccount && cookieJar == other.cookieJar);
}

extension BiliCookie on Cookie {
  void setBiliDomain([String domain = '.bilibili.com']) {
    this.domain = domain;
    httpOnly = false;
    path = '/';
  }
}

extension BiliCookieJar on DefaultCookieJar {
  Map<String, String> toJson() {
    final cookies = domainCookies['bilibili.com']?['/'] ?? const {};
    return {for (final i in cookies.values) i.cookie.name: i.cookie.value};
  }

  List<Cookie> toList() =>
      domainCookies['bilibili.com']?['/']?.entries
          .map((i) => i.value.cookie)
          .toList() ??
      [];

  void setBuvid3() {
    (domainCookies['bilibili.com'] ??= {
      '/': {},
    })['/']!['buvid3'] ??= SerializableCookie(
      Cookie('buvid3', IdUtils.genBuvid3())..setBiliDomain(),
    );
  }

  static DefaultCookieJar fromJson(Map json) =>
      DefaultCookieJar(ignoreExpires: true)
        ..domainCookies['bilibili.com'] = {
          '/': {
            for (final i in json.entries)
              i.key: SerializableCookie(
                Cookie(i.key, i.value)..setBiliDomain(),
              ),
          },
        };

  static DefaultCookieJar fromList(List cookies) =>
      DefaultCookieJar(ignoreExpires: true)
        ..domainCookies['bilibili.com'] = {
          '/': {
            for (final i in cookies)
              i['name']!: SerializableCookie(
                Cookie(i['name']!, i['value']!)..setBiliDomain(),
              ),
          },
        };
}

final class NoAccount extends Account {
  const NoAccount();
}
