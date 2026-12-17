import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:bear_tv_core/bear_tv_core.dart';
import 'package:flutter/foundation.dart';

import '../core/account_controller.dart';
import '../data/settings_store.dart';
import 'invite_link_parser.dart';
import 'watch_room_socket.dart';

typedef WatchRoomApiFactory = WatchRoomApiClient? Function();

class WatchRoomController extends ChangeNotifier {
  WatchRoomController({
    required this.account,
    required this.settings,
    RoomSocketConnector? socketConnector,
    WatchRoomApiFactory? apiFactory,
    DateTime Function()? clock,
  })  : _socketConnector = socketConnector ?? const WebSocketChannelConnector(),
        _apiFactory = apiFactory ?? account.createWatchRoomApiClient,
        _clock = clock ?? DateTime.now;

  final CloudAccountController account;
  final MobileSettingsStore settings;
  final RoomSocketConnector _socketConnector;
  final WatchRoomApiFactory _apiFactory;
  final DateTime Function() _clock;

  static const int _messageLimit = 60;
  static const int _chatWindowMs = 2000;
  static const int _chatWindowLimit = 3;
  static const int _heartbeatSeconds = 30;
  static const int _deadConnectionSeconds = 75;

  String roomId = '';
  String inviteToken = '';
  WatchRoomState? state;
  bool connected = false;
  bool joining = false;
  bool reconnecting = false;
  String error = '';
  int latencyMs = 0;
  int clockOffsetMs = 0;
  List<WatchRoomChatMessage> messages = const [];
  int get unreadCount => _unreadTimestamps.length;

  RoomSocket? _socket;
  StreamSubscription<dynamic>? _socketSubscription;
  Timer? _heartbeatTimer;
  Timer? _retryTimer;
  Timer? _unreadTimer;
  Timer? _chatCooldownTimer;
  int _generation = 0;
  int _attempts = 0;
  int _lastMessageAt = 0;
  bool _leaving = false;
  bool _disposed = false;
  bool _messagesOpen = false;
  WatchRoomCapabilities? _capabilities;
  final List<({int rtt, int offset})> _clockSamples = [];
  final List<int> _unreadTimestamps = [];
  final List<int> _recentChatSentAt = [];

  bool get active => roomId.isNotEmpty;
  bool get isLeader => state?.isLeader == true;
  bool get isFollower => state != null && active && !isLeader;
  List<WatchRoomMember> get memberProfiles => state?.memberProfiles ?? const [];
  String get inviteLink => buildWatchRoomInviteLink(
        publicWebUrl: settings.publicWebUrl,
        roomId: roomId,
        inviteToken: inviteToken,
      );
  String get shareText {
    if (inviteLink.isNotEmpty) return inviteLink;
    return '房间 ID: $roomId\n邀请令牌: $inviteToken';
  }

  int get nowMs => _clock().millisecondsSinceEpoch;

  int get chatCooldownRemainingMs {
    final cutoff = nowMs - _chatWindowMs;
    final active = _recentChatSentAt.where((at) => at > cutoff).toList();
    if (active.length < _chatWindowLimit) return 0;
    return (active.first + _chatWindowMs - nowMs)
        .clamp(0, _chatWindowMs)
        .toInt();
  }

  bool get canSendChat => connected && chatCooldownRemainingMs == 0;

  WatchRoomApiClient _api() {
    final client = _apiFactory();
    if (client == null) {
      throw const CloudApiException(
        401,
        'UNAUTHORIZED',
        '请登录后使用一起看',
      );
    }
    return client;
  }

  Future<void> _ensureCapabilities() async {
    if (_capabilities?.enabled == true) return;
    final api = _api();
    try {
      final value = await api.capabilities();
      if (!value.enabled || value.protocolVersion != 1) {
        throw const CloudApiException(
          503,
          'ROOM_UNSUPPORTED',
          '当前后端不支持一起看或协议版本不兼容',
        );
      }
      _capabilities = value;
    } finally {
      api.close();
    }
  }

  Future<void> create({
    required WatchRoomContent content,
    required WatchRoomPlayback playback,
  }) async {
    if (!account.signedIn) {
      throw const CloudApiException(
        401,
        'UNAUTHORIZED',
        '请登录后创建房间',
      );
    }
    if (active) await leave();
    joining = true;
    error = '';
    notifyListeners();
    WatchRoomApiClient? api;
    try {
      await _ensureCapabilities();
      api = _api();
      final entry = await api.createRoom(content: content, playback: playback);
      roomId = entry.roomId;
      inviteToken = entry.inviteToken;
      messages = const [];
      _clearUnread();
      await _connect(initialTicket: entry.ticket);
    } on CloudApiException catch (cause) {
      error = cause.message;
      if (cause.isUnauthorized) await account.handleWatchRoomUnauthorized();
      rethrow;
    } finally {
      api?.close();
      joining = false;
      notifyListeners();
    }
  }

  Future<void> join({
    required String id,
    required String invite,
  }) async {
    if (!account.signedIn) {
      throw const CloudApiException(
        401,
        'UNAUTHORIZED',
        '请登录后加入房间',
      );
    }
    final normalized = id.trim().toLowerCase();
    if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(normalized)) {
      throw const FormatException('房间 ID 格式不正确');
    }
    if (invite.trim().isEmpty) {
      throw const FormatException('邀请令牌不能为空');
    }
    if (active) await leave();
    joining = true;
    error = '';
    notifyListeners();
    WatchRoomApiClient? api;
    try {
      await _ensureCapabilities();
      api = _api();
      final entry = await api.joinRoom(normalized, invite.trim());
      roomId = normalized;
      inviteToken = invite.trim();
      messages = const [];
      _clearUnread();
      await _connect(initialTicket: entry.ticket);
    } on CloudApiException catch (cause) {
      error = cause.message;
      if (cause.isUnauthorized) await account.handleWatchRoomUnauthorized();
      rethrow;
    } finally {
      api?.close();
      joining = false;
      notifyListeners();
    }
  }

  Future<void> joinFromLink(String raw) {
    final invite = parseWatchRoomInvite(raw);
    return join(id: invite.roomId, invite: invite.inviteToken);
  }

  Future<void> handleAppForegrounded() async {
    if (!active || joining) return;
    await _connect(reconnectingAttempt: true);
  }

  Future<void> reconnectNow() async {
    if (!active || joining) return;
    await _connect(reconnectingAttempt: true);
  }

  Future<void> _connect({
    WatchRoomTicket? initialTicket,
    bool reconnectingAttempt = false,
  }) async {
    final id = roomId;
    if (id.isEmpty) return;
    final generation = ++_generation;
    _retryTimer?.cancel();
    _heartbeatTimer?.cancel();
    await _socketSubscription?.cancel();
    await _closeSocket();
    if (reconnectingAttempt) {
      reconnecting = true;
      notifyListeners();
    }
    WatchRoomApiClient? api;
    try {
      var ticket = initialTicket;
      if (ticket == null ||
          ticket.ticket.isEmpty ||
          ticket.ticketExpiresAt <= nowMs) {
        api = _api();
        ticket = await api.connectionTicket(id);
      }
      if (generation != _generation) return;
      final base = Uri.parse(api?.baseUrl ?? account.accountApiUrl);
      final uri = base.replace(
        scheme: base.scheme == 'https' ? 'wss' : 'ws',
        path: '/api/v1/watch/rooms/$id/socket',
        queryParameters: {'ticket': ticket.ticket},
      );
      final socket = await _socketConnector.connect(uri);
      if (generation != _generation) {
        await socket.close();
        return;
      }
      _socket = socket;
      _lastMessageAt = nowMs;
      connected = true;
      reconnecting = false;
      _attempts = 0;
      error = '';
      _socketSubscription = socket.messages.listen(
        (raw) => _handleSocketMessage(raw, generation),
        onError: (Object cause) {
          if (generation == _generation) {
            error = friendlyNetworkErrorMessage(
              cause,
              fallback: '房间连接异常，请检查网络后重试',
            );
            notifyListeners();
          }
        },
        onDone: () => _handleSocketClosed(socket, generation),
        cancelOnError: false,
      );
      _heartbeatTimer =
          Timer.periodic(const Duration(seconds: _heartbeatSeconds), (_) {
        if (generation != _generation || !connected) return;
        if ((nowMs - _lastMessageAt) / 1000 > _deadConnectionSeconds) {
          unawaited(socket.close());
          return;
        }
        _sendRaw({'type': 'ping', 'sent': nowMs});
      });
      _sendRaw({'type': 'ping', 'sent': nowMs});
      notifyListeners();
    } on CloudApiException catch (cause) {
      if (generation != _generation) return;
      error = cause.message;
      if (cause.isUnauthorized) {
        await account.handleWatchRoomUnauthorized();
        await disconnect(clearRoom: true, preserveError: true);
        error = cause.message;
        notifyListeners();
      } else if (const {403, 404, 409, 410}.contains(cause.status)) {
        await disconnect(clearRoom: true, preserveError: true);
        error = cause.message;
        notifyListeners();
      } else {
        _scheduleReconnect(generation);
      }
    } catch (cause) {
      if (generation != _generation) return;
      error = friendlyNetworkErrorMessage(
        cause,
        fallback: '连接房间失败，请检查网络后重试',
      );
      _scheduleReconnect(generation);
    } finally {
      api?.close();
    }
  }

  void _scheduleReconnect(int generation) {
    if (_leaving || generation != _generation) return;
    connected = false;
    reconnecting = true;
    notifyListeners();
    final attempt = _attempts++;
    final exponential = min(10000, 500 * pow(2, min(5, attempt)).toInt());
    final jitter = .8 + Random().nextDouble() * .4;
    _retryTimer?.cancel();
    _retryTimer = Timer(
      Duration(milliseconds: (exponential * jitter).round()),
      () {
        if (!_leaving && roomId.isNotEmpty) {
          unawaited(_connect(reconnectingAttempt: true));
        }
      },
    );
  }

  void _handleSocketMessage(dynamic raw, int generation) {
    if (generation != _generation || raw is! String) return;
    _lastMessageAt = nowMs;
    Map<String, dynamic> message;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) throw const FormatException();
      message = Map<String, dynamic>.from(decoded);
    } catch (_) {
      error = '房间消息格式错误';
      notifyListeners();
      return;
    }
    switch (message['type']) {
      case 'room_state':
        try {
          final next = WatchRoomState.fromJson(message);
          if (next.expiresAt > 0 && next.expiresAt <= nowMs) {
            error = '房间已过期';
            unawaited(disconnect(clearRoom: true, preserveError: true));
            break;
          }
          if (_clockSamples.isEmpty) {
            clockOffsetMs = next.serverAt - nowMs;
          }
          state = next;
          error = '';
        } catch (cause) {
          error = '房间状态格式错误：$cause';
        }
        break;
      case 'chat_message':
        final rawMessage = message['message'];
        if (rawMessage is Map) {
          final chat = WatchRoomChatMessage.fromJson(
            Map<String, dynamic>.from(rawMessage),
          );
          if (chat.text.isNotEmpty) {
            final next = [...messages, chat];
            messages = next.length > _messageLimit
                ? next.sublist(next.length - _messageLimit)
                : next;
            if (!_messagesOpen &&
                !chat.isSystem &&
                chat.memberId != state?.memberId) {
              _addUnread(chat.createdAt);
            }
          }
        }
        break;
      case 'pong':
        final sent = (message['sent'] as num?)?.toInt() ?? 0;
        final serverAt = (message['serverAt'] as num?)?.toInt() ?? 0;
        if (sent > 0 && serverAt > 0) {
          final at = nowMs;
          final rtt = at - sent;
          latencyMs = rtt;
          _clockSamples.add((
            rtt: rtt,
            offset: serverAt - ((at + sent) ~/ 2),
          ));
          while (_clockSamples.length > 5) {
            _clockSamples.removeAt(0);
          }
          clockOffsetMs = _clockSamples
              .reduce(
                (a, b) => a.rtt <= b.rtt ? a : b,
              )
              .offset;
        }
        break;
      case 'error':
        error = '${message['message'] ?? '房间操作失败'}';
        break;
    }
    notifyListeners();
  }

  Future<void> _handleSocketClosed(RoomSocket socket, int generation) async {
    if (generation != _generation || !identical(socket, _socket)) return;
    _heartbeatTimer?.cancel();
    connected = false;
    final code = socket.closeCode;
    final reason = socket.closeReason ?? '';
    if (const {4001, 4003, 4004, 1008, 1009}.contains(code)) {
      final message = reason.isNotEmpty ? reason : '房间连接已结束';
      if (code == 4003) await account.handleWatchRoomUnauthorized();
      await disconnect(clearRoom: true, preserveError: true);
      error = message;
      notifyListeners();
      return;
    }
    _scheduleReconnect(generation);
  }

  void _sendRaw(Map<String, dynamic> message) {
    final socket = _socket;
    if (socket == null || !socket.isOpen) return;
    final payload = jsonEncode(message);
    if (utf8.encode(payload).length > 8192) {
      error = '房间消息过大';
      notifyListeners();
      return;
    }
    socket.send(payload);
  }

  void send(Map<String, dynamic> message) {
    _sendRaw({
      ...message,
      if (state != null) 'stateVersion': state!.stateVersion,
    });
  }

  bool sendChat(String text) {
    final value = text.trim();
    if (value.isEmpty || !connected) return false;
    final cutoff = nowMs - _chatWindowMs;
    _recentChatSentAt.removeWhere((at) => at <= cutoff);
    if (_recentChatSentAt.length >= _chatWindowLimit) {
      _scheduleChatCooldown();
      return false;
    }
    send({'type': 'chat', 'text': value});
    _recentChatSentAt.add(nowMs);
    _scheduleChatCooldown();
    notifyListeners();
    return true;
  }

  void _scheduleChatCooldown() {
    _chatCooldownTimer?.cancel();
    final remaining = chatCooldownRemainingMs;
    if (remaining <= 0) {
      _chatCooldownTimer = null;
      return;
    }
    _chatCooldownTimer = Timer(
      Duration(milliseconds: remaining + 20),
      () {
        _chatCooldownTimer = null;
        _recentChatSentAt.removeWhere((at) => at <= nowMs - _chatWindowMs);
        if (!_disposed) notifyListeners();
      },
    );
  }

  void manualSync() => send({'type': 'manual_sync'});

  void publishPlayback(String type, WatchRoomPlayback playback) {
    if (!isLeader) return;
    send({'type': type, 'playback': playback.toJson()});
  }

  void publishEpisode(
    WatchRoomContent content,
    WatchRoomPlayback playback,
  ) {
    if (!isLeader) return;
    send({
      'type': 'change_episode',
      'content': content.toJson(),
      'playback': playback.toJson(),
    });
  }

  void transferLeader(String memberId) {
    if (isLeader) send({'type': 'transfer', 'to': memberId});
  }

  void removeMember(String memberId) {
    if (isLeader && memberId != state?.leaderMemberId) {
      send({'type': 'remove', 'to': memberId});
    }
  }

  Future<void> closeRoom() async {
    if (!isLeader) return;
    final id = roomId;
    if (connected) {
      send({'type': 'close'});
      await Future<void>.delayed(const Duration(milliseconds: 120));
    } else if (id.isNotEmpty) {
      final api = _api();
      try {
        await api.closeRoom(id);
      } finally {
        api.close();
      }
    }
    if (roomId.isNotEmpty) await disconnect(clearRoom: true);
  }

  Future<void> leave() async {
    if (_leaving) return;
    _leaving = true;
    final id = roomId;
    final socket = _socket;
    if (id.isNotEmpty) {
      try {
        if (socket?.isOpen == true) {
          _sendRaw({'type': 'leave', 'stateVersion': state?.stateVersion});
        }
        final api = _api();
        try {
          await api.leave(id);
        } finally {
          api.close();
        }
      } catch (_) {
        // Closing the socket is enough to start the server-side presence
        // timeout when the HTTP leave request cannot be delivered.
      }
    }
    await disconnect(clearRoom: true);
    _leaving = false;
  }

  Future<void> disconnect({
    bool clearRoom = false,
    bool preserveError = false,
  }) async {
    _generation++;
    _heartbeatTimer?.cancel();
    _retryTimer?.cancel();
    _heartbeatTimer = null;
    _retryTimer = null;
    await _socketSubscription?.cancel();
    _socketSubscription = null;
    await _closeSocket();
    connected = false;
    reconnecting = false;
    _attempts = 0;
    if (clearRoom) {
      roomId = '';
      inviteToken = '';
      state = null;
      messages = const [];
      _clearUnread();
      if (!preserveError) error = '';
      latencyMs = 0;
      clockOffsetMs = 0;
      _clockSamples.clear();
      _capabilities = null;
      _recentChatSentAt.clear();
      _chatCooldownTimer?.cancel();
      _chatCooldownTimer = null;
    }
    notifyListeners();
  }

  Future<void> _closeSocket() async {
    final socket = _socket;
    _socket = null;
    if (socket != null) {
      await socket
          .close()
          .timeout(const Duration(seconds: 2), onTimeout: () {});
    }
  }

  void setMessagesOpen(bool value) {
    _messagesOpen = value;
    if (value) _clearUnread(notify: true);
  }

  void _addUnread(int createdAt) {
    _unreadTimestamps.add(createdAt);
    _unreadTimer ??= Timer.periodic(
      const Duration(seconds: 1),
      (_) => _pruneUnread(),
    );
  }

  void _pruneUnread({bool notify = true}) {
    final cutoff = nowMs + clockOffsetMs - 6000;
    final before = _unreadTimestamps.length;
    _unreadTimestamps.removeWhere((createdAt) => createdAt < cutoff);
    if (_unreadTimestamps.isEmpty) {
      _unreadTimer?.cancel();
      _unreadTimer = null;
    }
    if (notify && before != _unreadTimestamps.length) notifyListeners();
  }

  void _clearUnread({bool notify = false}) {
    final changed = _unreadTimestamps.isNotEmpty;
    _unreadTimestamps.clear();
    _unreadTimer?.cancel();
    _chatCooldownTimer?.cancel();
    _unreadTimer = null;
    if (notify && changed) notifyListeners();
  }

  void clearError() {
    if (error.isEmpty) return;
    error = '';
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _heartbeatTimer?.cancel();
    _retryTimer?.cancel();
    _unreadTimer?.cancel();
    unawaited(_socketSubscription?.cancel());
    unawaited(_closeSocket());
    super.dispose();
  }
}
