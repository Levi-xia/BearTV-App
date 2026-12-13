import 'dart:async';
import 'dart:math';

import 'package:bear_tv_core/bear_tv_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../data/history_store.dart';
import '../data/settings_store.dart';

enum CloudAccountStatus { signedOut, connecting, signedIn, offline }

/// Owns login, the fifteen-day Bearer session, cloud-history mode and periodic
/// playback synchronization. Watch-room HTTP calls reuse this session without
/// exposing the token to page widgets.
class CloudAccountController extends ChangeNotifier {
  CloudAccountController({
    required this.settings,
    required this.history,
    http.Client? httpClient,
    DateTime Function()? clock,
  })  : _httpClient = httpClient,
        _clock = clock ?? DateTime.now {
    history.onChanged = _onHistoryChanged;
  }

  final MobileSettingsStore settings;
  final HistoryStore history;
  final http.Client? _httpClient;
  final DateTime Function() _clock;

  CloudAccountStatus status = CloudAccountStatus.signedOut;
  CloudUser? user;
  String error = '';
  bool syncing = false;
  int lastSyncAt = 0;
  int lastPullAt = 0;

  CloudAccountApiClient? _api;
  String? _token;
  int _expiresAt = 0;
  bool _syncAgain = false;
  bool _disposed = false;
  List<HistoryEntry> _localSnapshot = const [];
  bool _localImportAvailable = false;
  Timer? _syncDebounce;
  Timer? _heartbeat;
  Timer? _pullTimer;
  Timer? _expiryTimer;
  final Random _random = Random.secure();

  bool get signedIn =>
      status == CloudAccountStatus.signedIn && _token?.isNotEmpty == true;
  bool get localImportAvailable =>
      signedIn && _localImportAvailable && _localSnapshot.isNotEmpty;
  String get accountApiUrl => settings.accountApiUrl;

  CloudAccountApiClient _client() {
    final current = _api;
    if (current != null && current.baseUrl == settings.accountApiUrl) {
      return current;
    }
    current?.close();
    final next = CloudAccountApiClient(
      baseUrl: settings.accountApiUrl,
      client: _httpClient,
    );
    _api = next;
    return next;
  }

  /// Room HTTP calls reuse the active Bearer session without exposing the
  /// session token to page widgets or room UI state.
  WatchRoomApiClient? createWatchRoomApiClient({http.Client? client}) {
    if (!signedIn || _token == null) return null;
    return WatchRoomApiClient(
      baseUrl: _client().baseUrl,
      token: _token!,
      client: client ?? _httpClient,
    );
  }

  Future<void> handleWatchRoomUnauthorized() async {
    await _expire();
  }

  Future<void> init() async {
    final token = settings.accountSessionToken;
    if (token.isEmpty) {
      _setStatus(CloudAccountStatus.signedOut);
      return;
    }
    final expiresAt = settings.accountSessionExpiresAt;
    if (expiresAt <= _clock().millisecondsSinceEpoch) {
      await _clearSession();
      return;
    }
    if (settings.accountSessionBackend != settings.accountApiUrl) {
      await _clearSession();
      return;
    }
    user = CloudUser(
      id: settings.accountUserId,
      username: settings.accountUsername,
      role: 'user',
    );
    final savedLocal = history.importableSnapshot;
    _setStatus(CloudAccountStatus.connecting);
    try {
      final result = await _client().me(token);
      _localSnapshot = savedLocal;
      _localImportAvailable = savedLocal.isNotEmpty;
      await _applyCloudSession(
        CloudSession(
          token: token,
          expiresAt: result.expiresAt,
          sessionId: settings.accountSessionId,
          user: result.user,
        ),
        result.state,
      );
    } on CloudApiException catch (e) {
      if (e.isUnauthorized) {
        await _clearSession();
      } else {
        error = e.message;
        _setStatus(CloudAccountStatus.offline);
      }
    } on ArgumentError catch (e) {
      error = e.message?.toString() ?? '后端地址格式错误';
      _setStatus(CloudAccountStatus.offline);
    }
  }

  Future<String?> setApiUrl(String raw) async {
    final value = raw.trim();
    if (signedIn) {
      if (value.isEmpty) return '请先退出当前账号，再修改后端地址';
      String normalized;
      try {
        normalized = normalizeCloudApiUrl(value);
      } on ArgumentError catch (e) {
        return e.message?.toString() ?? '后端地址格式错误';
      }
      return normalized == settings.accountApiUrl ? null : '请先退出当前账号，再修改后端地址';
    }
    if (value.isEmpty) {
      await settings.clearAccountSession();
      await settings.setAccountApiUrl('');
      _api?.close();
      _api = null;
      error = '';
      _setStatus(CloudAccountStatus.signedOut);
      return null;
    }
    try {
      final normalized = normalizeCloudApiUrl(value);
      if (normalized != settings.accountApiUrl &&
          settings.accountSessionToken.isNotEmpty) {
        await settings.clearAccountSession();
      }
      await settings.setAccountApiUrl(normalized);
      _api?.close();
      _api = null;
      error = '';
      notifyListeners();
      return null;
    } on ArgumentError catch (e) {
      return e.message?.toString() ?? '后端地址格式错误';
    }
  }

  Future<bool> login(String username, String password) async {
    if (syncDebounceRunning || status == CloudAccountStatus.connecting) {
      return false;
    }
    error = '';
    _setStatus(CloudAccountStatus.connecting);
    _localSnapshot = history.importableSnapshot;
    _localImportAvailable = _localSnapshot.isNotEmpty;
    try {
      final result = await _client().login(username, password);
      await _applyCloudSession(result.session, result.state);
      return true;
    } on CloudApiException catch (e) {
      error = e.message;
      _setStatus(CloudAccountStatus.signedOut);
      return false;
    } on ArgumentError catch (e) {
      error = e.message?.toString() ?? '后端地址格式错误';
      _setStatus(CloudAccountStatus.signedOut);
      return false;
    }
  }

  bool get syncDebounceRunning => _syncDebounce?.isActive == true;

  Future<void> retry() async {
    error = '';
    _setStatus(CloudAccountStatus.connecting);
    await init();
  }

  Future<void> logout() async {
    final token = _token;
    if (token != null) {
      try {
        await syncNow();
      } catch (_) {
        // Logging out must still restore local history.
      }
      try {
        await _client().logout(token);
      } catch (_) {
        // Session expiry and server-side revocation remain the fallback.
      }
    }
    await _clearSession();
  }

  Future<bool> importLocalHistory() async {
    if (!signedIn || _localSnapshot.isEmpty) return false;
    history.importLocalEntries(_localSnapshot);
    _localImportAvailable = false;
    notifyListeners();
    await syncNow();
    return true;
  }

  Future<void> _applyCloudSession(
    CloudSession session,
    CloudHistoryState state,
  ) async {
    _token = session.token;
    _expiresAt = session.expiresAt;
    user = session.user;
    await settings.saveAccountSession(
      token: session.token,
      expiresAt: session.expiresAt,
      sessionId: session.sessionId,
      backend: _client().baseUrl,
      userId: session.user.id,
      username: session.user.username,
    );
    await history.setCloudMode(true);
    history.replaceCloudState(state.history, state.progress);
    lastPullAt = _clock().millisecondsSinceEpoch;
    lastSyncAt = lastPullAt;
    _setStatus(CloudAccountStatus.signedIn);
    _startTimers();
  }

  Future<void> _clearSession() async {
    _syncDebounce?.cancel();
    _heartbeat?.cancel();
    _pullTimer?.cancel();
    _expiryTimer?.cancel();
    _syncDebounce = null;
    _heartbeat = null;
    _pullTimer = null;
    _expiryTimer = null;
    _token = null;
    _expiresAt = 0;
    user = null;
    _localSnapshot = const [];
    _localImportAvailable = false;
    await settings.clearAccountSession();
    await history.setCloudMode(false);
    _setStatus(CloudAccountStatus.signedOut);
  }

  void _setStatus(CloudAccountStatus value) {
    status = value;
    if (!_disposed) notifyListeners();
  }

  void _startTimers() {
    _heartbeat?.cancel();
    _pullTimer?.cancel();
    _expiryTimer?.cancel();
    _heartbeat = Timer.periodic(const Duration(seconds: 30), (_) {
      unawaited(syncNow());
    });
    _pullTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      unawaited(pullNow());
    });
    final remaining = _expiresAt - _clock().millisecondsSinceEpoch;
    _expiryTimer = Timer(Duration(milliseconds: max(0, remaining)), () {
      unawaited(_expire());
    });
  }

  Future<void> _expire() async {
    error = '登录已过期，请重新登录';
    await _clearSession();
  }

  void _onHistoryChanged() {
    if (!signedIn) return;
    _syncDebounce?.cancel();
    final sinceSync = _clock().millisecondsSinceEpoch - lastSyncAt;
    final delay = sinceSync >= 30000
        ? const Duration(seconds: 2)
        : Duration(milliseconds: 30000 - sinceSync);
    _syncDebounce = Timer(delay, () {
      _syncDebounce = null;
      unawaited(syncNow());
    });
  }

  Future<void> syncNow() async {
    if (!signedIn) return;
    if (syncing) {
      _syncAgain = true;
      return;
    }
    final token = _token!;
    syncing = true;
    error = '';
    notifyListeners();
    try {
      for (var round = 0; round < 8 && signedIn; round++) {
        final payload = <String, dynamic>{
          'mutationId': _mutationId(),
        };
        final deletes = history.pendingDeletes.take(10).toList();
        if (deletes.isNotEmpty) {
          payload['deletedHistory'] = deletes;
        } else {
          final entries = history.pendingHistory();
          final progress = history.pendingProgress();
          if (entries.isNotEmpty) {
            payload['history'] = [
              for (final e in entries) e.toCloudJson(client: 'mobile'),
            ];
          }
          if (progress.isNotEmpty) {
            payload['progress'] = {
              for (final e in progress.entries) e.key: e.value.toJson(),
            };
          }
        }
        if (payload.length == 1) break;
        final result = await _client().sync(token, payload);
        final terminalRejected = result.rejected
            .whereType<Map>()
            .where((item) => item['code'] != 'BATCH_LIMIT')
            .map((item) => '${item['key'] ?? ''}')
            .where((key) => key.isNotEmpty);
        history.acknowledge(
          history: [
            ...result.acceptedHistory,
            ...terminalRejected,
          ],
          progress: [
            ...result.acceptedProgress,
            ...terminalRejected,
          ],
          deletes: [
            ...result.acceptedDeletes,
            ...terminalRejected,
          ],
        );
        if (result.rejected.isNotEmpty) {
          error = '部分播放记录格式无效，未同步';
        }
        if (result.acceptedHistory.isEmpty &&
            result.acceptedProgress.isEmpty &&
            result.acceptedDeletes.isEmpty) {
          break;
        }
      }
      lastSyncAt = _clock().millisecondsSinceEpoch;
    } on CloudApiException catch (e) {
      if (e.isUnauthorized) {
        await _expire();
        return;
      }
      error = e.message;
    } finally {
      syncing = false;
      if (!_disposed) notifyListeners();
    }
    if (_syncAgain && signedIn) {
      _syncAgain = false;
      unawaited(syncNow());
    }
  }

  Future<void> pullNow() async {
    if (!signedIn) return;
    try {
      final state = await _client().pull(_token!);
      if (history.hasPendingChanges) {
        history.mergeCloudState(state.history, state.progress);
      } else {
        history.replaceCloudState(state.history, state.progress);
      }
      lastPullAt = _clock().millisecondsSinceEpoch;
      if (!_disposed) notifyListeners();
    } on CloudApiException catch (e) {
      if (e.isUnauthorized) {
        await _expire();
      } else {
        error = e.message;
        if (!_disposed) notifyListeners();
      }
    }
  }

  Future<void> handleAppBackgrounded() async {
    if (signedIn) await syncNow();
  }

  Future<void> handleAppForegrounded() async {
    if (!signedIn) return;
    await syncNow();
    if (_clock().millisecondsSinceEpoch - lastPullAt >= 60000) {
      await pullNow();
    }
  }

  String _mutationId() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
  }

  @override
  void dispose() {
    _disposed = true;
    history.onChanged = null;
    _syncDebounce?.cancel();
    _heartbeat?.cancel();
    _pullTimer?.cancel();
    _expiryTimer?.cancel();
    _api?.close();
    super.dispose();
  }
}
