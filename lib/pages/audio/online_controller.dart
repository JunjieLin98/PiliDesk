import 'package:PiliPlus/common/widgets/dialog/simple_dialog_option.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:PiliPlus/grpc/audio.dart';
import 'package:PiliPlus/grpc/bilibili/app/listener/v1.pb.dart'
    show
        DetailItem,
        PlayURLResp,
        PlaylistSource,
        PlaylistResp,
        ListOrder,
        DashItem,
        ResponseUrl;
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/audio/base_controller.dart';
import 'package:PiliPlus/pages/common/common_intro_controller.dart'
    show FavMixin;
import 'package:PiliPlus/pages/dynamics_repost/view.dart';
import 'package:PiliPlus/pages/main_reply/view.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/widgets/triple_mixin.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/connectivity_utils.dart';
import 'package:PiliPlus/utils/extension/context_ext.dart';
import 'package:PiliPlus/utils/extension/iterable_ext.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/share_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:fixnum/fixnum.dart' show Int64;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class OnlineAudioController extends GetxController
    with
        GetTickerProviderStateMixin,
        TripleMixin,
        FavMixin,
        BlockConfigMixin,
        BlockMixin,
        BaseAudioController<DetailItem> {
  late Int64 id;
  late Int64 oid;
  late List<Int64> subId;
  late int itemType;
  Int64? extraId;
  late final PlaylistSource from;
  @override
  bool get isUgc => itemType == 1;

  late int cacheAudioQa;
  int _playUrlEpoch = 0;
  int? _pendingPlayUrlEpoch;

  @override
  late final isLogin = Accounts.main.isLogin;

  String? _prev;
  String? _next;
  int _listEpoch = 0;
  bool _loadingInitialList = false;
  final _pageRequests = <(int, bool, String)>{};

  String? _cursor(String value, {required bool reached}) =>
      reached || value.trim().isEmpty ? null : value;

  bool _sameItem(DetailItem a, DetailItem b) =>
      a.item.oid == b.item.oid &&
      a.item.itemType == b.item.itemType &&
      listEquals(a.item.subId, b.item.subId);

  bool get reachStart => _prev == null;

  ListOrder order = .ORDER_NORMAL;

  @override
  void onInit() {
    super.onInit();
    final args = Get.arguments;
    oid = Int64(args['oid']);
    final id = args['id'];
    this.id = id != null ? Int64(id) : oid;
    subId = (args['subId'] as List<int>?)?.map(Int64.new).toList() ?? [oid];
    itemType = args['itemType'];
    from = args['from'];
    final int? extraId = args['extraId'];
    if (extraId != null) {
      this.extraId = Int64(extraId);
    }

    _queryPlayList(isInit: true);
    cacheAudioQa = Pref.defaultAudioQa;
    final initialEpoch = _playUrlEpoch;

    final String? audioUrl = args['audioUrl'];
    final hasAudioUrl = audioUrl != null;
    if (hasAudioUrl) {
      _querySponsorBlock();
      onOpenMedia(audioUrl, grpc: args['grpc'] ?? false);
    }
    ConnectivityUtils.isWiFi.then((isWiFi) {
      if (isClosed) return;
      cacheAudioQa = isWiFi ? Pref.defaultAudioQa : Pref.defaultAudioQaCellular;
      if (!hasAudioUrl && initialEpoch == _playUrlEpoch) {
        _queryPlayUrl();
      }
    });
  }

  @override
  void updateCurrItem(DetailItem item) {
    super.updateCurrItem(item);
    hasLike.value = item.stat.hasLike_7;
    coinNum.value = item.stat.hasCoin_8 ? 2 : 0;
    hasFav.value = item.stat.hasFav;
    videoPlayerServiceHandler?.onVideoDetailChange(
      item,
      (subId.firstOrNull ?? oid).toInt(),
      hashCode.toString(),
    );
  }

  Future<LoadingState<PlaylistResp>> fetchAudioPlayList({
    required Int64 id,
    Int64? oid,
    List<Int64>? subId,
    int? itemType,
    PlaylistSource? from,
    String? next,
    Int64? extraId,
    required ListOrder order,
  }) => AudioGrpc.audioPlayList(
    id: id,
    oid: oid,
    subId: subId,
    itemType: itemType,
    from: from,
    next: next,
    extraId: extraId,
    order: order,
  );

  Future<void> _queryPlayList({
    bool isInit = false,
    bool isLoadPrev = false,
    bool isLoadNext = false,
  }) async {
    if (isClosed) return;
    if (isInit) {
      ++_listEpoch;
      _loadingInitialList = true;
      _prev = _next = null;
    } else if (_loadingInitialList || playlist == null || index == null) {
      return;
    }
    final epoch = _listEpoch;
    final requestedOrder = order;
    final oldList = playlist;
    final cursor = isLoadPrev
        ? _prev
        : isLoadNext
        ? _next
        : null;
    final requestKey = cursor == null ? null : (epoch, isLoadPrev, cursor);
    if (!isInit && (requestKey == null || !_pageRequests.add(requestKey))) {
      return;
    }
    try {
      final res = await fetchAudioPlayList(
        id: id,
        oid: isInit ? oid : null,
        subId: isInit ? List<Int64>.of(subId) : null,
        itemType: isInit ? itemType : null,
        from: isInit ? from : null,
        next: cursor,
        extraId: extraId,
        order: requestedOrder,
      );
      if (isClosed || epoch != _listEpoch || requestedOrder != order) return;
      if (!isInit &&
          (!identical(playlist, oldList) ||
              cursor != (isLoadPrev ? _prev : _next))) {
        return;
      }
      if (res case Success(:final response)) {
        final pagination = response.paginationReply;
        if (isInit) {
          final selected = response.list.indexWhere(
            (entry) => entry.item.oid == oid && entry.item.itemType == itemType,
          );
          if (selected < 0) return;
          _prev = _cursor(pagination.prev, reached: response.reachStart);
          _next = _cursor(pagination.next, reached: response.reachEnd);
          index = selected;
          playlist = List<DetailItem>.of(response.list);
          updateCurrItem(playlist![selected]);
          if (playlist!.length > 1) updatePlaybackState();
        } else {
          final list = playlist!;
          final incoming = <DetailItem>[];
          for (final entry in response.list) {
            if (!list.any((old) => _sameItem(old, entry)) &&
                !incoming.any((old) => _sameItem(old, entry))) {
              incoming.add(entry);
            }
          }
          if (isLoadPrev) {
            final next = _cursor(pagination.prev, reached: response.reachStart);
            _prev = next == cursor ? null : next;
            if (incoming.isNotEmpty) {
              index += incoming.length;
              list.insertAll(0, incoming);
            }
          } else if (isLoadNext) {
            final next = _cursor(pagination.next, reached: response.reachEnd);
            _next = next == cursor ? null : next;
            if (incoming.isNotEmpty) list.addAll(incoming);
          }
        }
      } else {
        res.toast();
      }
    } finally {
      if (requestKey != null) _pageRequests.remove(requestKey);
      if (isInit && epoch == _listEpoch) _loadingInitialList = false;
    }
  }

  @pragma('vm:notify-debugger-on-exception')
  void _querySponsorBlock() {
    if (isUgc && enableSponsorBlock) {
      try {
        final bvid = IdUtils.av2bv(oid.toInt());
        final cid = subId.first.toInt();
        querySponsorBlock(bvid: bvid, cid: cid);
      } catch (_) {}
    }
  }

  Future<LoadingState<PlayURLResp>> fetchAudioPlayUrl({
    required int itemType,
    required Int64 oid,
    required List<Int64> subId,
  }) => AudioGrpc.audioPlayUrl(itemType: itemType, oid: oid, subId: subId);

  Future<bool> _queryPlayUrl({
    int? requestedType,
    Int64? requestedOid,
    List<Int64>? requestedSubIds,
    bool Function()? stillValid,
    void Function()? onAccepted,
  }) async {
    if (isClosed) return false;
    final epoch = ++_playUrlEpoch;
    _pendingPlayUrlEpoch = epoch;
    final previousType = itemType;
    final previousOid = oid;
    final previousSubIds = List<Int64>.of(subId);
    final targetType = requestedType ?? previousType;
    final targetOid = requestedOid ?? previousOid;
    final targetSubIds = List<Int64>.of(requestedSubIds ?? previousSubIds);
    try {
      final res = await fetchAudioPlayUrl(
        itemType: targetType,
        oid: targetOid,
        subId: targetSubIds,
      );
      if (isClosed ||
          epoch != _playUrlEpoch ||
          itemType != previousType ||
          oid != previousOid ||
          !listEquals(subId, previousSubIds) ||
          stillValid?.call() == false) {
        return false;
      }
      if (res case Success(:final response)) {
        final source = _resolveAudioUrl(response);
        if (source == null) return false;
        // Do not publish a provisional selection before its URL is valid.
        itemType = targetType;
        oid = targetOid;
        subId = targetSubIds;
        onAccepted?.call();
        _querySponsorBlock();
        position.value = 0;
        onOpenMedia(source);
        return true;
      }
      res.toast();
      return false;
    } finally {
      if (_pendingPlayUrlEpoch == epoch) _pendingPlayUrlEpoch = null;
    }
  }

  String? _resolveAudioUrl(PlayURLResp data) {
    final playInfo = data.playerInfo.values.firstOrNull;
    if (playInfo == null) return null;
    Iterable<String> urls;
    if (playInfo.hasPlayDash()) {
      final audios = playInfo.playDash.audio;
      if (audios.isEmpty) return null;
      urls = audios.findTargetMedia((e) => e.id, cacheAudioQa).playUrls;
    } else if (playInfo.hasPlayUrl()) {
      final durls = playInfo.playUrl.durl;
      if (durls.isEmpty) return null;
      urls = durls.first.playUrls;
    } else {
      return null;
    }
    final validUrls = urls.where((url) => url.trim().isNotEmpty).toList();
    if (validUrls.isEmpty) return null;
    final source = VideoUtils.getCdnUrl(validUrls);
    return source.isEmpty ? null : source;
  }

  @override
  Future<void> actionLikeVideo() async {
    if (!isLogin) {
      SmartDialog.showToast('账号未登录');
      return;
    }
    final newVal = !hasLike.value;
    final res = await AudioGrpc.audioThumbUp(
      oid: oid,
      subId: subId,
      itemType: itemType,
      type: newVal ? .LIKE : .CANCEL_LIKE,
    );
    if (res case Success(:final response)) {
      hasLike.value = newVal;
      try {
        audioItem.value!.stat
          ..hasLike_7 = newVal
          ..like += newVal ? 1 : -1;
        audioItem.refresh();
      } catch (_) {}
      SmartDialog.showToast(response.message);
    } else {
      res.toast();
    }
  }

  @override
  Future<void> actionTriple() async {
    if (!isLogin) {
      SmartDialog.showToast('账号未登录');
      return;
    }
    final res = await AudioGrpc.audioTripleLike(
      oid: oid,
      subId: subId,
      itemType: itemType,
    );
    if (res case Success(:final response)) {
      hasLike.value = true;
      if (response.coinOk && !hasCoin) {
        coinNum.value = 2;
        GlobalData().afterCoin(2);
        try {
          audioItem.value!.stat
            ..hasCoin_8 = true
            ..coin += 2;
          audioItem.refresh();
        } catch (_) {}
      }
      hasFav.value = true;
      if (!hasCoin) {
        SmartDialog.showToast('投币失败');
      } else {
        SmartDialog.showToast('三连成功');
      }
    } else {
      res.toast();
    }
  }

  @override
  int get copyright => audioItem.value?.arc.copyright ?? 1;

  @override
  Future<void> onPayCoin(int coin, bool coinWithLike) async {
    final res = await AudioGrpc.audioCoinAdd(
      oid: oid,
      subId: subId,
      itemType: itemType,
      num: coin,
      thumbUp: coinWithLike,
    );
    if (res.isSuccess) {
      final updateLike = !hasLike.value && coinWithLike;
      if (updateLike) {
        hasLike.value = true;
      }
      coinNum.value += coin;
      try {
        final stat = audioItem.value!.stat
          ..hasCoin_8 = true
          ..coin += coin;
        if (updateLike) {
          stat
            ..hasLike_7 = true
            ..like += 1;
        }
        audioItem.refresh();
      } catch (_) {}
      GlobalData().afterCoin(coin);
    } else {
      res.toast();
    }
  }

  @override
  void showFavBottomSheet(BuildContext context, {bool isLongPress = false}) {
    if (!isLogin) {
      SmartDialog.showToast('账号未登录');
      return;
    }
    if (enableQuickFav) {
      if (!isLongPress) {
        actionFavVideo(isQuick: true);
      } else {
        PageUtils.showFavBottomSheet(context: context, ctr: this);
      }
    } else if (!isLongPress) {
      PageUtils.showFavBottomSheet(context: context, ctr: this);
    }
  }

  void showReply() {
    MainReplyPage.toMainReplyPage(
      oid: oid.toInt(),
      replyType: isUgc ? 1 : 14,
    );
  }

  String get audioUrl => isUgc
      ? '${HttpString.baseUrl}/video/${IdUtils.av2bv(oid.toInt())}'
      : '${HttpString.baseUrl}/audio/au$oid';

  void actionShareVideo(BuildContext context) {
    showDialog(
      context: context,
      builder: (_) => SimpleDialog(
        clipBehavior: .hardEdge,
        contentPadding: const .symmetric(vertical: 12),
        children: [
          DialogOption(
            child: const Text('复制链接'),
            onPressed: () {
              Get.back();
              Utils.copyText(audioUrl);
            },
          ),
          DialogOption(
            child: const Text('其它app打开'),
            onPressed: () {
              Get.back();
              PageUtils.launchURL(audioUrl);
            },
          ),
          if (PlatformUtils.isMobile)
            DialogOption(
              onPressed: _onShareUrl,
              child: const Text('分享视频'),
            ),
          DialogOption(
            onPressed: () => _onShareToDyn(context),
            child: const Text('分享至动态'),
          ),
          if (isUgc)
            DialogOption(
              onPressed: () => _onShareToMsg(context),
              child: const Text('分享至消息'),
            ),
        ],
      ),
    );
  }

  void _onShareUrl() {
    Get.back();
    if (audioItem.value case DetailItem(:final arc, :final owner)) {
      ShareUtils.shareText(
        '${arc.title} '
        'UP主: ${owner.name}'
        ' - $audioUrl',
      );
    }
  }

  void _onShareToDyn(BuildContext context) {
    Get.back();
    if (audioItem.value case DetailItem(:final arc, :final owner)) {
      showModalBottomSheet(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (context) => RepostPanel(
          rid: oid.toInt(),
          dynType: isUgc ? 8 : 256,
          pic: arc.cover,
          title: arc.title,
          uname: owner.name,
        ),
      );
    }
  }

  void _onShareToMsg(BuildContext context) {
    Get.back();
    if (audioItem.rawValue case DetailItem(:final arc, :final owner)) {
      try {
        PageUtils.pmShare(
          context,
          content: {
            "id": oid.toString(),
            "title": arc.title,
            "headline": arc.title,
            "source": 5,
            "thumb": arc.cover,
            "author": owner.name,
            "author_id": owner.mid.toString(),
          },
        );
      } catch (e) {
        SmartDialog.showToast(e.toString());
      }
    }
  }

  @override
  bool playPrev() {
    if (index != null && playlist != null && player != null) {
      final prev = index! - 1;
      if (prev >= 0) {
        playIndex(prev);
        return true;
      }
    }
    return false;
  }

  @override
  bool playNext() {
    if (audioItem.rawValue case DetailItem(:final parts)) {
      if (parts.length > 1) {
        final subId = this.subId.firstOrNull;
        final nextIndex = parts.indexWhere((e) => e.subId == subId) + 1;
        if (nextIndex != 0 && nextIndex < parts.length) {
          final nextPart = parts[nextIndex];
          final item = audioItem.rawValue;
          _queryPlayUrl(
            requestedOid: nextPart.oid,
            requestedSubIds: [nextPart.subId],
            stillValid: () => identical(audioItem.rawValue, item),
            onAccepted: () {
              videoDetailController = null;
            },
          );
          return true;
        }
      }
    }
    if (index != null && playlist != null && player != null) {
      final next = index! + 1;
      if (next < playlist!.length) {
        if (next == playlist!.length - 1 && _next != null) {
          _queryPlayList(isLoadNext: true);
        }
        playIndex(next);
        return true;
      }
    }
    return false;
  }

  @override
  void playIndex(int index, {List<Int64>? subId}) {
    if (isClosed) return;
    if (index == this.index && subId == null && player != null) {
      if (_pendingPlayUrlEpoch != null) {
        ++_playUrlEpoch;
        _pendingPlayUrlEpoch = null;
      }
      return;
    }
    final list = playlist;
    if (list == null || index < 0 || index >= list.length) return;
    final audioItem = list[index];
    final item = audioItem.item;
    final nextSubIds =
        subId ??
        (item.subId.isNotEmpty
            ? item.subId
            : audioItem.parts.isNotEmpty
            ? [audioItem.parts.first.subId]
            : const <Int64>[]);
    if (nextSubIds.isEmpty) return;
    int targetIndex() =>
        list.indexWhere((entry) => identical(entry, audioItem));
    _queryPlayUrl(
      requestedType: item.itemType,
      requestedOid: item.oid,
      requestedSubIds: nextSubIds,
      stillValid: () => identical(playlist, list) && targetIndex() >= 0,
      onAccepted: () {
        this.index = targetIndex();
        videoDetailController = null;
        updateCurrItem(audioItem);
      },
    );
  }

  @override
  (Object, int) get getFavRidType => (oid, isUgc ? 2 : 12);

  @override
  void updateFavCount(int count) {
    try {
      audioItem.value!.stat
        ..hasFav = count > 0
        ..favourite += count;
      audioItem.refresh();
    } catch (_) {}
  }

  Future<void> loadPrev(BuildContext context) async {
    final list = playlist;
    if (isClosed || _prev == null || list == null) return;
    final length = list.length;
    await _queryPlayList(isLoadPrev: true);
    if (!isClosed && identical(playlist, list) && length != list.length) {
      // ignore: use_build_context_synchronously
      context.refresh();
    }
  }

  Future<void> loadNext(BuildContext context) async {
    final list = playlist;
    if (isClosed || _next == null || list == null) return;
    final length = list.length;
    await _queryPlayList(isLoadNext: true);
    if (!isClosed && identical(playlist, list) && length != list.length) {
      // ignore: use_build_context_synchronously
      context.refresh();
    }
  }

  void onChangeOrder(ListOrder value) {
    if (order != value) {
      order = value;
      _queryPlayList(isInit: true);
    }
  }
}

extension on DashItem {
  Iterable<String> get playUrls sync* {
    yield baseUrl;
    yield* backupUrl;
  }
}

extension on ResponseUrl {
  Iterable<String> get playUrls sync* {
    yield url;
    yield* backupUrl;
  }
}
