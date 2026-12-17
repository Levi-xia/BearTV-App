import 'dart:convert';

import 'package:http/http.dart' as http;

import '../network_error.dart';

class CloudApiException implements Exception {
  const CloudApiException(this.status, this.code, this.message);

  final int status;
  final String code;
  final String message;

  bool get isUnauthorized => status == 401;

  @override
  String toString() => message;
}

class CloudUser {
  const CloudUser({
    required this.id,
    required this.username,
    required this.role,
  });

  final String id;
  final String username;
  final String role;

  factory CloudUser.fromJson(Map<String, dynamic> json) => CloudUser(
        id: '${json['id'] ?? ''}',
        username: '${json['username'] ?? ''}',
        role: json['role'] == 'admin' ? 'admin' : 'user',
      );
}

class CloudHistoryState {
  const CloudHistoryState({
    this.history = const [],
    this.progress = const {},
    this.historyClearedAt = 0,
  });

  final List<dynamic> history;
  final Map<String, dynamic> progress;
  final int historyClearedAt;

  factory CloudHistoryState.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const CloudHistoryState();
    return CloudHistoryState(
      history: json['history'] is List ? json['history'] as List : const [],
      progress: json['progress'] is Map
          ? Map<String, dynamic>.from(json['progress'] as Map)
          : const {},
      historyClearedAt: (json['historyClearedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

class CloudSession {
  const CloudSession({
    required this.token,
    required this.expiresAt,
    required this.sessionId,
    required this.user,
  });

  final String token;
  final int expiresAt;
  final String sessionId;
  final CloudUser user;
}

class CloudLoginResult {
  const CloudLoginResult({required this.session, required this.state});

  final CloudSession session;
  final CloudHistoryState state;
}

class CloudSyncResult {
  const CloudSyncResult({
    this.acceptedHistory = const [],
    this.acceptedProgress = const [],
    this.acceptedDeletes = const [],
    this.rejected = const [],
  });

  final List<String> acceptedHistory;
  final List<String> acceptedProgress;
  final List<String> acceptedDeletes;
  final List<dynamic> rejected;

  factory CloudSyncResult.fromJson(Map<String, dynamic> json) =>
      CloudSyncResult(
        acceptedHistory: _strings(json['acceptedHistory']),
        acceptedProgress: _strings(json['acceptedProgress']),
        acceptedDeletes: _strings(json['acceptedDeletes']),
        rejected:
            json['rejected'] is List ? json['rejected'] as List : const [],
      );
}

List<String> _strings(dynamic value) => value is List
    ? value.whereType<String>().toList(growable: false)
    : const [];

/// Minimal client for BearTv-Server `/api/v1`. It never embeds a backend URL:
/// callers provide a user-configured or compile-time injected origin.
class CloudAccountApiClient {
  CloudAccountApiClient({
    required String baseUrl,
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
  })  : baseUrl = normalizeCloudApiUrl(baseUrl),
        _client = client ?? http.Client(),
        _owned = client == null;

  final String baseUrl;
  final Duration timeout;
  final http.Client _client;
  final bool _owned;

  void close() {
    if (_owned) _client.close();
  }

  Future<CloudLoginResult> login(String username, String password) async {
    final json = await _post('/auth/login', body: {
      'username': username.trim(),
      'password': password,
    });
    final token = json['token'] as String? ?? '';
    final userJson = json['user'];
    if (token.isEmpty || userJson is! Map) {
      throw const CloudApiException(0, 'BAD_RESPONSE', '后端返回的登录信息不完整');
    }
    return CloudLoginResult(
      session: CloudSession(
        token: token,
        expiresAt: (json['expiresAt'] as num?)?.toInt() ?? 0,
        sessionId: '${json['sessionId'] ?? ''}',
        user: CloudUser.fromJson(Map<String, dynamic>.from(userJson)),
      ),
      state: CloudHistoryState.fromJson(json['state'] is Map
          ? Map<String, dynamic>.from(json['state'] as Map)
          : null),
    );
  }

  Future<({CloudUser user, int expiresAt, CloudHistoryState state})> me(
      String token) async {
    final json = await _get('/auth/me', token: token);
    final userJson = json['user'];
    if (userJson is! Map) {
      throw const CloudApiException(401, 'UNAUTHORIZED', '登录已失效');
    }
    return (
      user: CloudUser.fromJson(Map<String, dynamic>.from(userJson)),
      expiresAt: (json['expiresAt'] as num?)?.toInt() ?? 0,
      state: CloudHistoryState.fromJson(json['state'] is Map
          ? Map<String, dynamic>.from(json['state'] as Map)
          : null),
    );
  }

  Future<void> logout(String token) =>
      _post('/auth/logout', token: token, body: const {});

  Future<CloudHistoryState> pull(String token) async {
    final json = await _get('/playback', token: token);
    return CloudHistoryState.fromJson(json);
  }

  Future<CloudSyncResult> sync(
    String token,
    Map<String, dynamic> payload,
  ) async {
    final json = await _post('/playback/sync', token: token, body: payload);
    return CloudSyncResult.fromJson(json);
  }

  Future<Map<String, dynamic>> _get(String path, {String? token}) =>
      _request('GET', path, token: token);

  Future<Map<String, dynamic>> _post(
    String path, {
    String? token,
    required Map<String, dynamic> body,
  }) =>
      _request('POST', path, token: token, body: body);

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    String? token,
    Map<String, dynamic>? body,
  }) async {
    final uri = Uri.parse('$baseUrl/api/v1$path');
    final headers = <String, String>{
      'Accept': 'application/json',
      if (body != null) 'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
    late http.Response response;
    try {
      response = method == 'GET'
          ? await _client.get(uri, headers: headers).timeout(timeout)
          : await _client
              .post(uri, headers: headers, body: jsonEncode(body ?? const {}))
              .timeout(timeout);
    } catch (error) {
      final detail = error.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
      final lower = detail.toLowerCase();
      final message = lower.contains('certificate_verify_failed') &&
              lower.contains('not yet valid')
          ? '无法连接熊熊TV后端：HTTPS 证书尚未生效。'
              '请检查当前设备或模拟器的日期和时间，并开启“自动设置时间”。'
          : lower.contains('certificate_verify_failed') &&
                  lower.contains('expired')
              ? '无法连接熊熊TV后端：HTTPS 证书已过期，'
                  '请检查设备时间或后端证书。'
              : friendlyNetworkErrorMessage(
                  error,
                  fallback: '无法连接熊熊TV后端，请检查网络和后端配置。',
                  timeoutMessage: '连接熊熊TV后端超时，请检查网络后重试。',
                );
      throw CloudApiException(
        0,
        'NETWORK_ERROR',
        message,
      );
    }
    Map<String, dynamic> payload;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) throw const FormatException();
      payload = Map<String, dynamic>.from(decoded);
    } catch (_) {
      throw CloudApiException(response.statusCode, 'BAD_RESPONSE', '后端返回格式异常');
    }
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        payload['success'] != true) {
      final error =
          payload['error'] is Map ? payload['error'] as Map : const {};
      throw CloudApiException(
        response.statusCode,
        '${error['code'] ?? 'ERROR'}',
        '${error['message'] ?? '请求失败'}',
      );
    }
    final data = payload['data'];
    return data is Map ? Map<String, dynamic>.from(data) : const {};
  }
}

/// Returns a canonical HTTP(S) origin, or throws [ArgumentError].
String normalizeCloudApiUrl(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null ||
      uri.host.isEmpty ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      (uri.path.isNotEmpty && uri.path != '/') ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.userInfo.isNotEmpty) {
    throw ArgumentError('后端地址必须是完整的 http/https origin');
  }
  return uri.origin;
}
