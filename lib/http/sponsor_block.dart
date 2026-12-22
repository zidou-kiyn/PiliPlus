import 'dart:convert' show jsonDecode, jsonEncode;

import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/sponsor_block_api.dart';
import 'package:PiliPlus/models/common/sponsor_block/post_segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/server_item.dart';
import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';
import 'package:PiliPlus/models_new/sponsor_block/user_info.dart';
import 'package:PiliPlus/utils/accounts/account.dart' show NoAccount;
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kDebugMode;

/// https://github.com/hanydd/BilibiliSponsorBlock/wiki/API
abstract final class SponsorBlock {
  /// Address selected when the settings hold no usable value.
  static String get _blockServer => Pref.blockServer;

  /// Node that answered during this session. Failover picks it before the
  /// default so a flaky primary does not cost a timeout on every request, but
  /// it is not persisted: the next launch starts from the configured server
  /// again and lets failover re-decide.
  static String? _sessionServer;

  /// Servers of the last refresh, or the bundled snapshot before then.
  static List<SponsorBlockServer> get servers =>
      Pref.blockServerList ?? SponsorBlockServer.bundled;

  /// Candidates in the order requests should try them.
  static List<String> get _candidates {
    final order = SponsorBlockServer.defaultOrder(
      servers: servers,
      preferred: _sessionServer ?? _blockServer,
    );
    // a manually configured self-hosted server may not be in the list
    final configured = _blockServer;
    if (configured.isNotEmpty && !order.contains(configured)) {
      order.insert(order.isEmpty ? 0 : 1, configured);
    }
    return order;
  }

  /// Per-request timeout while failing over. Kept below the global one so three
  /// attempts still finish quickly.
  static const _failoverTimeout = Duration(seconds: 5);

  /// How many servers one call may try before giving up.
  static const _maxAttempts = 3;

  /// Called when the user picks a server, so the choice is used even if a
  /// failover already selected another node in this session.
  static void resetSessionServer() => _sessionServer = null;

  static final _options = Options(
    extra: const {'account': NoAccount()},
    followRedirects: true,
    sendTimeout: _failoverTimeout,
    receiveTimeout: _failoverTimeout,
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
      -1 => res.data['message'].toString(), // DioException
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

  static Future<Response> _get(
    String api, {
    Map<String, dynamic>? queryParameters,
  }) async {
    final candidates = _candidates;
    late Response res;
    for (final baseUrl in candidates.take(_maxAttempts)) {
      res = await Request().get(
        '$baseUrl/api/$api',
        queryParameters: queryParameters,
        options: _options,
      );
      final status = res.statusCode ?? -1;
      if (status == -1 || status >= 500) continue;
      if (status == 200) _sessionServer = baseUrl;
      return res;
    }
    return res;
  }

  static Future<Response> _post(
    String api, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) => Request().post(
    '${_candidates.first}/api/$api',
    data: data,
    queryParameters: queryParameters,
    options: _options,
  );

  /// Pulls the community server list and stores it for the next requests.
  /// Returns `false` when the list could not be fetched, in which case the
  /// bundled snapshot stays in use.
  static Future<bool> refreshServers() async {
    try {
      final res = await Request().get(
        SponsorBlockApi.serverListUrl,
        options: Options(
          extra: const {'account': NoAccount()},
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
          validateStatus: (status) => true,
        ),
      );
      if (res.statusCode != 200) return false;
      final data = res.data is String ? jsonDecode(res.data) : res.data;
      if (data case {'servers': final List list}) {
        final servers = list
            .whereType<Map<String, dynamic>>()
            .map(SponsorBlockServer.fromJson)
            .where((i) => i.url.startsWith('https://'))
            .toList();
        if (servers.isEmpty) return false;
        Pref.blockServerList = servers;
        _sessionServer = null;
        return true;
      }
    } catch (_) {
      // keep the previous list
    }
    return false;
  }

  static Future<LoadingState<List<SegmentItemModel>>> getSkipSegments({
    required String bvid,
    required int cid,
  }) async {
    final res = await _get(
      SponsorBlockApi.skipSegments,
      queryParameters: {'videoID': bvid, 'cid': cid},
    );

    if (res.statusCode == 200) {
      if (res.data case final List list) {
        return Success(list.map((i) => SegmentItemModel.fromJson(i)).toList());
      }
    }
    return _getErrMsg(res);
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
      return Success(UserInfo.fromJson(res.data));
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

    if (res.statusCode == 200) {
      if (res.data case final List list) {
        return Success(list.map((i) => SegmentItemModel.fromJson(i)).toList());
      }
    }
    return _getErrMsg(res);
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
