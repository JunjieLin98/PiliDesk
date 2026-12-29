import 'dart:convert' show jsonEncode;

import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/sponsor_block_api.dart';
import 'package:PiliPlus/models/common/sponsor_block/post_segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';
import 'package:PiliPlus/models_new/sponsor_block/user_info.dart';
import 'package:PiliPlus/utils/accounts/account.dart' show NoAccount;
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kDebugMode;

/// https://github.com/hanydd/BilibiliSponsorBlock/wiki/API
abstract final class SponsorBlock {
  static String get _blockServer => Pref.blockServer;

  static final _options = Options(
    followRedirects: true,
    extra: const {'account': NoAccount()},
    // https://github.com/hanydd/BilibiliSponsorBlock/wiki/API#1-%E5%85%AC%E7%94%A8%E5%8F%82%E6%95%B0
    headers: kDebugMode
        ? null
        : {
            'origin': Constants.appName,
            'x-ext-version': BuildConfig.versionName,
          },
    validateStatus: (status) => true,
  );

  static Error _getErrMsg(Response res) {
    String statusMessage = switch (res.statusCode) {
      200 => '意料之外的响应',
      400 => '参数错误',
      403 => '被自动审核机制拒绝',
      404 => '未找到数据',
      409 => '重复提交',
      429 => '提交太快（触发速率控制）',
      500 => '服务器无法获取信息',
      -1 => switch (res.data) {
        {'message': final String message} => message,
        _ => '请求失败',
      },
      _ => res.statusMessage ?? res.statusCode.toString(),
    };
    if (res.statusCode != null && res.statusCode != -1) {
      final data = res.data;
      if (res.statusCode == 200 ||
          (data is String && data.isNotEmpty && data.length < 200)) {
        statusMessage = '$statusMessage：$data';
      }
    }
    return Error(statusMessage, code: res.statusCode);
  }

  static String? _api(String api) {
    final Uri? server;
    try {
      server = Uri.tryParse(_blockServer.trim());
    } catch (_) {
      return null;
    }
    if (server == null ||
        !const {'http', 'https'}.contains(server.scheme) ||
        !server.hasAuthority ||
        server.host.isEmpty ||
        server.userInfo.isNotEmpty ||
        server.hasQuery ||
        server.hasFragment) {
      return null;
    }
    return '${server.toString().replaceFirst(RegExp(r'/+$'), '')}/api/$api';
  }

  static Response _invalidServer() => Response(
    requestOptions: RequestOptions(),
    statusCode: -1,
    data: const {'message': '无效的空降助手服务器地址'},
  );

  static Future<Response> _get(
    String api, {
    Map<String, dynamic>? queryParameters,
  }) async {
    final url = _api(api);
    if (url == null) return _invalidServer();
    return Request().get(
      url,
      queryParameters: queryParameters,
      options: _options,
    );
  }

  static Future<Response> _post(
    String api, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    final url = _api(api);
    if (url == null) return _invalidServer();
    return Request().post(
      url,
      data: data,
      queryParameters: queryParameters,
      options: _options,
    );
  }

  static const _invalidPayload = Error('意料之外的响应', code: 200);

  static LoadingState<List<SegmentItemModel>> _segments(Response res) {
    if (res.statusCode != 200) return _getErrMsg(res);
    if (res.data case final List list) {
      try {
        return Success(
          list.map((item) {
            if (item is! Map<String, dynamic>) throw const FormatException();
            final time = item['segment'];
            final duration = item['videoDuration'];
            if (duration != null &&
                (duration is! num || !duration.isFinite || duration < 0)) {
              throw const FormatException();
            }
            if (time is! List ||
                time.length != 2 ||
                time.any((value) => value is! num || !value.isFinite) ||
                (time[0] as num) < 0 ||
                (time[1] as num) < (time[0] as num)) {
              throw const FormatException();
            }
            return SegmentItemModel.fromJson(item);
          }).toList(),
        );
      } catch (_) {
        return _invalidPayload;
      }
    }
    return _invalidPayload;
  }

  static Future<LoadingState<List<SegmentItemModel>>> getSkipSegments({
    required String bvid,
    required int cid,
  }) async {
    final res = await _get(
      SponsorBlockApi.skipSegments,
      queryParameters: {'videoID': bvid, 'cid': cid},
    );

    return _segments(res);
  }

  static Future<LoadingState<void>> voteOnSponsorTime({
    required String uuid,
    int? type,
    SegmentType? category,
  }) async {
    assert((type == null) != (category == null));
    final res = await _post(
      SponsorBlockApi.voteOnSponsorTime,
      queryParameters: {
        'UUID': uuid,
        'type': ?type,
        'category': ?category?.name,
        'userID': Pref.blockUserID,
      },
    );
    return res.statusCode == 200 ? const Success(null) : _getErrMsg(res);
  }

  static Future<LoadingState<void>> viewedVideoSponsorTime(String uuid) async {
    final res = await _post(
      SponsorBlockApi.viewedVideoSponsorTime,
      data: {'UUID': uuid},
    );
    return res.statusCode == 200 ? const Success(null) : _getErrMsg(res);
  }

  static Future<LoadingState<void>> ready() async {
    final res = await _get(SponsorBlockApi.ready);
    if (res.statusCode == 200) {
      return const Success(null);
    }
    return _getErrMsg(res);
  }

  static Future<LoadingState<UserInfo>> userInfo(
    List<String> query, {
    String? userId,
  }) async {
    final res = await _get(
      SponsorBlockApi.userInfo,
      queryParameters: {
        'userID': userId ?? Pref.blockUserID,
        'values': jsonEncode(query),
      },
    );
    if (res.statusCode == 200) {
      if (res.data case final Map<String, dynamic> data) {
        final minutes = data['minutesSaved'];
        if (minutes is num &&
            minutes.isFinite &&
            data['viewCount'] is int &&
            data['segmentCount'] is int) {
          return Success(UserInfo.fromJson(data));
        }
      }
      return _invalidPayload;
    }
    return _getErrMsg(res);
  }

  static Future<LoadingState<List<SegmentItemModel>>> postSkipSegments({
    required String bvid,
    required int cid,
    required double videoDuration,
    required List<PostSegmentModel> segments,
  }) async {
    final res = await _post(
      SponsorBlockApi.skipSegments,
      data: {
        'videoID': bvid,
        'cid': cid.toString(),
        'userID': Pref.blockUserID,
        'userAgent': kDebugMode
            ? Constants.userAgent
            : '${Constants.appName}/${BuildConfig.versionName}',
        'videoDuration': videoDuration,
        'segments': segments
            .map(
              (item) => {
                'segment': [item.segment.first, item.segment.second],
                'category': item.category.name,
                'actionType': item.actionType.name,
              },
            )
            .toList(),
      },
    );

    return _segments(res);
  }

  /// {
  ///   "bvID": string,     // B站视频BVID
  ///   "cid": string,      // 视频CID
  ///   "ytbID": string,    // YouTube视频ID
  ///   "UUID": string,     // 绑定记录的UUID（不是视频中片段的UUID，是绑定记录本身的UUID）
  ///   "votes": int,       // 绑定记录的投票数
  ///   "locked": int,      // 绑定记录是否锁定
  /// }
  /// TODO: show port video info dialog
  static Future<LoadingState<String>> getPortVideo({
    required String bvid,
    required int cid,
  }) async {
    final res = await _get(
      SponsorBlockApi.portVideo,
      queryParameters: {
        'videoID': bvid,
        'cid': cid.toString(),
      },
    );

    if (res.statusCode == 200) {
      if (res.data case final Map<String, dynamic> data) {
        if (data['ytbID'] case String ytbId) {
          return Success(ytbId);
        }
      }
    }
    return _getErrMsg(res);
  }

  static Future<LoadingState<String>> postPortVideo({
    required String bvid,
    required int cid,
    required String ytbId,
    required int videoDuration,
  }) async {
    final res = await _post(
      SponsorBlockApi.portVideo,
      data: {
        'bvID': bvid,
        'cid': cid.toString(),
        'ytbID': ytbId,
        'userID': Pref.blockUserID,
        'biliDuration': videoDuration,
      },
    );

    if (res.statusCode == 200) {
      if (res.data case final Map<String, dynamic> data) {
        if (data['UUID'] case String uuid) {
          return Success(uuid);
        }
      }
    }
    return _getErrMsg(res);
  }
}
