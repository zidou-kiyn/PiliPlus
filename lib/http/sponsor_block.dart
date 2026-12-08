import 'dart:convert';

import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/sponsor_block_api.dart';
import 'package:PiliPlus/models/common/sponsor_block/post_segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/server_item.dart';
import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';
import 'package:PiliPlus/models_new/sponsor_block/user_info.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kDebugMode;

/// https://github.com/hanydd/BilibiliSponsorBlock/wiki/API
abstract final class SponsorBlock {
  /// Address selected when the settings hold no usable value.
  static String get blockServer => Pref.blockServer;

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
      preferred: _sessionServer ?? blockServer,
    );
    // a manually configured self-hosted server may not be in the list
    final configured = blockServer;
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

  /// Runs [request] against the candidate servers until one answers.
  ///
  /// [request] receives a base url and returns `null` when the response means
  /// the node is unusable (network error, 5xx, 404 for a node that should know
  /// the video) or the parsed value when it worked.
  static Future<T?> _withFailover<T>(
    Future<T?> Function(String baseUrl) request,
  ) async {
    final candidates = _candidates;
    for (var i = 0; i < candidates.length && i < _maxAttempts; i++) {
      final baseUrl = candidates[i];
      try {
        final result = await request(baseUrl);
        if (result != null) {
          _sessionServer = baseUrl;
          return result;
        }
      } catch (_) {
        // try the next node
      }
    }
    return null;
  }

  /// Called when the user picks a server, so the choice is used even if a
  /// failover already selected another node in this session.
  static void resetSessionServer() => _sessionServer = null;

  /// Hosts of the known servers, cached because [isBlockServer] runs for every
  /// response cookie.
  static Set<String>? _knownHosts;

  /// Whether [url] belongs to the sponsor block feature, whatever node of the
  /// list it is aimed at. Used to keep Bilibili cookies away from it.
  static bool isBlockServer(String url) {
    final host = Uri.tryParse(url)?.host;
    if (host == null || host.isEmpty) return false;
    if (host == Uri.tryParse(blockServer)?.host) return true;
    final knownHosts = _knownHosts ??= servers
        .map((server) => Uri.tryParse(server.url)?.host)
        .whereType<String>()
        .where((i) => i.isNotEmpty)
        .toSet();
    return knownHosts.contains(host);
  }

  static Options get options => Options(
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

  static Error getErrMsg(Response res) {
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

  static String _api(String baseUrl, String url) => '$baseUrl/api/$url';

  /// Whether a failed call is worth retrying on another server. A 404 means
  /// the server is reachable but has no segments for the video, and a 409/429
  /// comes from the write endpoints, so neither is a reason to fail over.
  static bool _shouldFailover(Response res) {
    final status = res.statusCode ?? -1;
    return status == -1 || status >= 500;
  }

  /// Pulls the community server list and stores it for the next requests.
  /// Returns `false` when the list could not be fetched, in which case the
  /// bundled snapshot stays in use.
  static Future<bool> refreshServers() async {
    try {
      final res = await Request().get(
        HttpString.sponsorBlockServerListUrl,
        options: Options(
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
        _knownHosts = null;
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
    final result = await _withFailover<LoadingState<List<SegmentItemModel>>>(
      (baseUrl) async {
        final res = await Request().get(
          _api(baseUrl, SponsorBlockApi.skipSegments),
          queryParameters: {
            'videoID': bvid,
            'cid': cid,
          },
          options: options,
        );

        if (res.statusCode == 200) {
          if (res.data case final List list) {
            return Success(
              list.map((i) => SegmentItemModel.fromJson(i)).toList(),
            );
          }
        }
        // 404 for a video nobody annotated is a real answer: the video has no
        // segments, so another node cannot do better.
        return _shouldFailover(res) ? null : getErrMsg(res);
      },
    );
    return result ?? const Error('空降助手服务器均不可用');
  }

  static Future<LoadingState<void>> voteOnSponsorTime({
    required String uuid,
    int? type,
    SegmentType? category,
  }) async {
    assert((type == null) != (category == null));
    final result = await _withFailover<LoadingState<void>>((baseUrl) async {
      final res = await Request().post(
        _api(baseUrl, SponsorBlockApi.voteOnSponsorTime),
        queryParameters: {
          'UUID': uuid,
          'type': ?type,
          'category': ?category?.name,
          'userID': Pref.blockUserID,
        },
        options: options,
      );
      return res.statusCode == 200
          ? const Success(null)
          : (_shouldFailover(res) ? null : getErrMsg(res));
    });
    return result ?? const Error('空降助手服务器均不可用');
  }

  static Future<LoadingState<void>> viewedVideoSponsorTime(String uuid) async {
    final result = await _withFailover<LoadingState<void>>((baseUrl) async {
      final res = await Request().post(
        _api(baseUrl, SponsorBlockApi.viewedVideoSponsorTime),
        data: {'UUID': uuid},
        options: options,
      );
      return res.statusCode == 200
          ? const Success(null)
          : (_shouldFailover(res) ? null : getErrMsg(res));
    });
    return result ?? const Error('空降助手服务器均不可用');
  }

  static Future<LoadingState<void>> uptimeStatus() async {
    final result = await _withFailover<LoadingState<void>>((baseUrl) async {
      final res = await Request().get(
        _api(baseUrl, SponsorBlockApi.uptimeStatus),
        options: options,
      );
      if (res.statusCode == 200 &&
          res.data is String &&
          Utils.isStringNumeric(res.data)) {
        return const Success(null);
      }
      return _shouldFailover(res) ? null : getErrMsg(res);
    });
    return result ?? const Error('空降助手服务器均不可用');
  }

  static Future<LoadingState<UserInfo>> userInfo(
    List<String> query, {
    String? userId,
  }) async {
    final result = await _withFailover<LoadingState<UserInfo>>((baseUrl) async {
      final res = await Request().get(
        _api(baseUrl, SponsorBlockApi.userInfo),
        queryParameters: {
          'userID': userId ?? Pref.blockUserID,
          'values': jsonEncode(query),
        },
        options: options,
      );
      if (res.statusCode == 200) {
        return Success(UserInfo.fromJson(res.data));
      }
      return _shouldFailover(res) ? null : getErrMsg(res);
    });
    return result ?? const Error('空降助手服务器均不可用');
  }

  static Future<LoadingState<List<SegmentItemModel>>> postSkipSegments({
    required String bvid,
    required int cid,
    required double videoDuration,
    required List<PostSegmentModel> segments,
  }) async {
    final result = await _withFailover<LoadingState<List<SegmentItemModel>>>(
      (baseUrl) async {
        final res = await Request().post(
          _api(baseUrl, SponsorBlockApi.skipSegments),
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
          options: options,
        );

        if (res.statusCode == 200) {
          if (res.data case final List list) {
            return Success(
              list.map((i) => SegmentItemModel.fromJson(i)).toList(),
            );
          }
        }
        return _shouldFailover(res) ? null : getErrMsg(res);
      },
    );
    return result ?? const Error('空降助手服务器均不可用');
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
    final result = await _withFailover<LoadingState<String>>((baseUrl) async {
      final res = await Request().get(
        _api(baseUrl, SponsorBlockApi.portVideo),
        queryParameters: {
          'videoID': bvid,
          'cid': cid.toString(),
        },
        options: options,
      );

      if (res.statusCode == 200) {
        if (res.data case final Map<String, dynamic> data) {
          if (data['ytbID'] case String ytbId) {
            return Success(ytbId);
          }
        }
      }
      return _shouldFailover(res) ? null : getErrMsg(res);
    });
    return result ?? const Error('空降助手服务器均不可用');
  }

  static Future<LoadingState<String>> postPortVideo({
    required String bvid,
    required int cid,
    required String ytbId,
    required int videoDuration,
  }) async {
    final result = await _withFailover<LoadingState<String>>((baseUrl) async {
      final res = await Request().post(
        _api(baseUrl, SponsorBlockApi.portVideo),
        data: {
          'bvID': bvid,
          'cid': cid.toString(),
          'ytbID': ytbId,
          'userID': Pref.blockUserID,
          'biliDuration': videoDuration,
        },
        options: options,
      );

      if (res.statusCode == 200) {
        if (res.data case final Map<String, dynamic> data) {
          if (data['UUID'] case String uuid) {
            return Success(uuid);
          }
        }
      }
      return _shouldFailover(res) ? null : getErrMsg(res);
    });
    return result ?? const Error('空降助手服务器均不可用');
  }
}
