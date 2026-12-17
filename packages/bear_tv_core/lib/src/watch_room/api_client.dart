import 'dart:convert';

import 'package:http/http.dart' as http;

import '../account/account_api_client.dart';
import '../network_error.dart';
import 'models.dart';

class WatchRoomApiClient {
  WatchRoomApiClient({
    required String baseUrl,
    required this.token,
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
  })  : baseUrl = normalizeCloudApiUrl(baseUrl),
        _client = client ?? http.Client(),
        _owned = client == null;

  final String baseUrl;
  final String token;
  final Duration timeout;
  final http.Client _client;
  final bool _owned;

  void close() {
    if (_owned) _client.close();
  }

  Future<WatchRoomCapabilities> capabilities() async {
    final json = await _request('GET', '/capabilities');
    final features = json['features'];
    final room = json['room'];
    return WatchRoomCapabilities(
      enabled: features is Map && features['watchRooms'] == true,
      protocolVersion:
          room is Map ? (room['protocolVersion'] as num?)?.toInt() ?? 0 : 0,
      maxMembers: room is Map ? (room['maxMembers'] as num?)?.toInt() ?? 8 : 8,
      ttlSeconds:
          room is Map ? (room['ttlSeconds'] as num?)?.toInt() ?? 86400 : 86400,
    );
  }

  Future<WatchRoomEntry> createRoom({
    required WatchRoomContent content,
    required WatchRoomPlayback playback,
  }) async {
    if (!RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$').hasMatch(content.sourceId)) {
      throw const CloudApiException(
        400,
        'INVALID_ROOM_CONTENT',
        '当前资源的 sourceId 不符合房间规则',
      );
    }
    if (!RegExp(r'^[\w-]{1,128}$').hasMatch(content.detailId)) {
      throw const CloudApiException(
        400,
        'INVALID_ROOM_CONTENT',
        '当前剧集 ID 包含房间协议不支持的特殊字符',
      );
    }
    if (content.lineIndex < 0 || content.episodeIndex < 0) {
      throw const CloudApiException(
        400,
        'INVALID_ROOM_CONTENT',
        '当前线路或集数编号无效',
      );
    }
    if (!playback.positionSeconds.isFinite ||
        playback.positionSeconds < 0 ||
        !playback.playbackRate.isFinite ||
        playback.playbackRate < .25 ||
        playback.playbackRate > 4) {
      throw const CloudApiException(
        400,
        'INVALID_ROOM_PLAYBACK',
        '当前播放进度或倍速无法用于创建房间',
      );
    }
    final json = await _request('POST', '/watch/rooms', body: {
      'content': content.toJson(),
      'playback': playback.toJson(),
    });
    return WatchRoomEntry.fromJson(json);
  }

  Future<WatchRoomEntry> joinRoom(
    String roomId,
    String inviteToken,
  ) async {
    final json = await _request(
      'POST',
      '/watch/rooms/$roomId/join',
      body: {'invite': inviteToken},
    );
    return WatchRoomEntry(
      roomId: roomId,
      inviteToken: '',
      ticket: WatchRoomTicket.fromJson(json),
      memberId: '${json['memberId'] ?? ''}',
      content: json['content'] is Map
          ? WatchRoomContent.fromJson(
              Map<String, dynamic>.from(json['content'] as Map),
            )
          : null,
    );
  }

  Future<WatchRoomTicket> connectionTicket(String roomId) async {
    final json = await _request(
      'POST',
      '/watch/rooms/$roomId/connection-ticket',
      body: const {},
    );
    return WatchRoomTicket.fromJson(json);
  }

  Future<WatchRoomContent?> info(String roomId) async {
    final json = await _request('GET', '/watch/rooms/$roomId');
    return json['content'] is Map
        ? WatchRoomContent.fromJson(
            Map<String, dynamic>.from(json['content'] as Map),
          )
        : null;
  }

  Future<void> leave(String roomId) async {
    await _request(
      'POST',
      '/watch/rooms/$roomId/leave',
      body: const {},
    );
  }

  Future<void> closeRoom(String roomId) async {
    await _request(
      'POST',
      '/watch/rooms/$roomId/close',
      body: const {},
    );
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final uri = Uri.parse('$baseUrl/api/v1$path');
    final headers = <String, String>{
      'Accept': 'application/json',
      'Authorization': 'Bearer $token',
      if (body != null) 'Content-Type': 'application/json',
    };
    late http.Response response;
    try {
      response = method == 'GET'
          ? await _client.get(uri, headers: headers).timeout(timeout)
          : await _client
              .post(uri, headers: headers, body: jsonEncode(body ?? const {}))
              .timeout(timeout);
    } catch (error) {
      final lower = error.toString().toLowerCase();
      final message = lower.contains('certificate_verify_failed')
          ? '无法连接房间服务，请检查设备时间、网络和 HTTPS 证书。'
          : friendlyNetworkErrorMessage(
              error,
              fallback: '无法连接房间服务，请检查网络和后端配置。',
              timeoutMessage: '连接房间服务超时，请检查网络后重试。',
            );
      throw CloudApiException(0, 'NETWORK_ERROR', message);
    }
    Map<String, dynamic> payload;
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) throw const FormatException();
      payload = Map<String, dynamic>.from(decoded);
    } catch (_) {
      throw CloudApiException(
        response.statusCode,
        'BAD_RESPONSE',
        '房间服务返回格式异常',
      );
    }
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        payload['success'] != true) {
      final error =
          payload['error'] is Map ? payload['error'] as Map : const {};
      final code = '${error['code'] ?? 'ROOM_ERROR'}';
      final rawMessage = '${error['message'] ?? ''}'.trim();
      final requestId = response.headers['x-request-id']?.trim() ?? '';
      final diagnosis = requestId.isEmpty
          ? 'HTTP ${response.statusCode} / $code，缺少 request-id'
          : 'HTTP ${response.statusCode} / $code / $requestId';
      throw CloudApiException(
        response.statusCode,
        code,
        rawMessage.isEmpty ? '房间请求失败（$diagnosis）' : rawMessage,
      );
    }
    final data = payload['data'];
    return data is Map ? Map<String, dynamic>.from(data) : const {};
  }
}
