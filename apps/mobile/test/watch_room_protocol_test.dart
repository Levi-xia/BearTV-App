import 'dart:async';
import 'dart:convert';

import 'package:bear_tv_core/bear_tv_core.dart';
import 'package:bear_tv_mobile/core/account_controller.dart';
import 'package:bear_tv_mobile/data/history_store.dart';
import 'package:bear_tv_mobile/data/settings_store.dart';
import 'package:bear_tv_mobile/watch_room/invite_link_parser.dart';
import 'package:bear_tv_mobile/watch_room/watch_room_controller.dart';
import 'package:bear_tv_mobile/watch_room/watch_room_socket.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _ok(Map<String, dynamic> data) => http.Response(
      jsonEncode({'success': true, 'data': data}),
      200,
      headers: {'content-type': 'application/json'},
    );

class _FakeSocket implements RoomSocket {
  final _stream = StreamController<dynamic>.broadcast();
  final List<String> sent = [];
  int? _closeCode;
  String? _closeReason;

  @override
  Stream<dynamic> get messages => _stream.stream;

  @override
  Future<void> get done => _stream.done;

  @override
  bool get isOpen => !_stream.isClosed;

  @override
  int? get closeCode => _closeCode;

  @override
  String? get closeReason => _closeReason;

  void emit(Object value) => _stream.add(value);

  @override
  void send(String message) => sent.add(message);

  @override
  Future<void> close([int code = 1000, String reason = '']) async {
    _closeCode = code;
    _closeReason = reason;
    if (!_stream.isClosed) await _stream.close();
  }
}

class _FakeConnector implements RoomSocketConnector {
  final socket = _FakeSocket();
  Uri? uri;

  @override
  Future<RoomSocket> connect(Uri value) async {
    uri = value;
    return socket;
  }
}

void main() {
  test('Web 邀请链接可以转换为 Mobile 房间凭据', () {
    const roomId = '0123456789abcdef0123456789abcdef';
    const token = 'invite-token-value';
    final link = buildWatchRoomInviteLink(
      publicWebUrl: 'https://watch.example.com/',
      roomId: roomId,
      inviteToken: token,
    );
    expect(link, 'https://watch.example.com/watch-room/$roomId#$token');
    final invite = parseWatchRoomInvite(link);
    expect(invite.roomId, roomId);
    expect(invite.inviteToken, token);
  });

  test('房间状态和同步规则与 Web 协议字段一致', () {
    final state = WatchRoomState.fromJson({
      'roomId': '0123456789abcdef0123456789abcdef',
      'status': 'active',
      'content': {
        'sourceId': 'demo',
        'sourceName': '示例源',
        'detailId': '42',
        'title': '测试剧',
        'episodeLabel': '第2集',
        'lineIndex': 0,
        'episodeIndex': 1,
      },
      'playback': {
        'state': 'playing',
        'position': 30,
        'playbackRate': 1.5,
        'effectiveAt': 1000,
      },
      'leaderMemberId': 'u1',
      'members': ['u1', 'u2'],
      'memberProfiles': [
        {'id': 'u1', 'name': '房主', 'lastSeenAt': 1000},
        {'id': 'u2', 'name': '成员', 'lastSeenAt': 1000},
      ],
      'stateVersion': 3,
      'expiresAt': 9000,
      'memberId': 'u2',
      'serverAt': 5000,
    });
    expect(state.content.episodeIndex, 1);
    expect(state.playback.playing, isTrue);
    expect(state.isLeader, isFalse);
    expect(
      computeRoomTargetPosition(
        state.playback,
        3000,
        clockOffsetMs: 1000,
      ),
      34.5,
    );
    expect(
      shouldSeekRoom(
        driftSeconds: 2,
        now: 10000,
        lastSeekAt: 5000,
        ready: true,
        paused: false,
      ),
      isTrue,
    );
    expect(
      correctedRoomPlaybackRate(
        playback: state.playback,
        driftSeconds: -2,
      ),
      closeTo(1.46, .0001),
    );
  });

  test('Mobile 使用 Bearer 加入房间、一次性票据和相同 WebSocket 协议', () async {
    SharedPreferences.setMockInitialValues({});
    const roomId = '0123456789abcdef0123456789abcdef';
    const ticket = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    final settings = MobileSettingsStore();
    await settings.init();
    await settings.setAccountApiUrl('https://api.example');
    final history = HistoryStore();
    await history.init();
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/auth/login')) {
        return _ok({
          'token': ticket,
          'expiresAt': DateTime.now()
              .add(const Duration(days: 7))
              .millisecondsSinceEpoch,
          'sessionId': 'session-1',
          'user': {'id': 'u2', 'username': '成员', 'role': 'user'},
          'state': {'history': [], 'progress': {}},
        });
      }
      if (request.url.path.endsWith('/capabilities')) {
        return _ok({
          'service': 'beartv-server',
          'apiVersion': 1,
          'initialized': true,
          'features': {'accounts': true, 'watchRooms': true},
          'room': {
            'protocolVersion': 1,
            'maxMembers': 8,
            'ttlSeconds': 86400,
          },
        });
      }
      if (request.url.path.endsWith('/watch/rooms/$roomId/join')) {
        expect(
          request.headers['authorization'],
          'Bearer $ticket',
        );
        return _ok({
          'memberId': 'u2',
          'ticket': ticket,
          'ticketExpiresAt': DateTime.now()
              .add(const Duration(minutes: 1))
              .millisecondsSinceEpoch,
          'content': {
            'sourceId': 'demo',
            'sourceName': '示例源',
            'detailId': '42',
            'title': '测试剧',
            'episodeLabel': '第2集',
            'lineIndex': 0,
            'episodeIndex': 1,
          },
        });
      }
      return _ok({});
    });
    final account = CloudAccountController(
      settings: settings,
      history: history,
      httpClient: client,
    );
    expect(await account.login('成员', 'password'), isTrue);
    final connector = _FakeConnector();
    final room = WatchRoomController(
      account: account,
      settings: settings,
      socketConnector: connector,
    );
    addTearDown(() async {
      room.dispose();
      account.dispose();
    });

    await room.join(id: roomId, invite: 'invite-token-value');
    expect(room.connected, isTrue);
    expect(connector.uri?.scheme, 'wss');
    expect(connector.uri?.path, '/api/v1/watch/rooms/$roomId/socket');
    expect(connector.uri?.queryParameters['ticket'], ticket);

    connector.socket.emit(jsonEncode({
      'type': 'room_state',
      'roomId': roomId,
      'status': 'active',
      'content': {
        'sourceId': 'demo',
        'sourceName': '示例源',
        'detailId': '42',
        'title': '测试剧',
        'episodeLabel': '第2集',
        'lineIndex': 0,
        'episodeIndex': 1,
      },
      'playback': {
        'state': 'playing',
        'position': 30,
        'playbackRate': 1,
        'effectiveAt': DateTime.now().millisecondsSinceEpoch,
      },
      'leaderMemberId': 'u1',
      'members': ['u1', 'u2'],
      'memberProfiles': [
        {'id': 'u1', 'name': '房主'},
        {'id': 'u2', 'name': '成员'},
      ],
      'stateVersion': 1,
      'expiresAt':
          DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
      'memberId': 'u2',
      'serverAt': DateTime.now().millisecondsSinceEpoch,
    }));
    await Future<void>.delayed(Duration.zero);
    expect(room.state?.content.detailId, '42');
    expect(room.isFollower, isTrue);

    expect(room.sendChat('你好'), isTrue);
    final sent = jsonDecode(connector.socket.sent.last) as Map<String, dynamic>;
    expect(sent, {'type': 'chat', 'text': '你好', 'stateVersion': 1});
    expect(room.sendChat('第二条'), isTrue);
    expect(room.sendChat('第三条'), isTrue);
    expect(room.sendChat('第四条'), isFalse);
    expect(room.chatCooldownRemainingMs, greaterThan(0));

    final now = DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < 61; i++) {
      connector.socket.emit(jsonEncode({
        'type': 'chat_message',
        'message': {
          'kind': 'chat',
          'memberId': 'u1',
          'name': '房主',
          'text': '$i',
          'createdAt': now,
        },
      }));
    }
    await Future<void>.delayed(Duration.zero);
    expect(room.messages, hasLength(60));
    expect(room.messages.first.text, '1');
    expect(room.messages.last.text, '60');
    expect(room.unreadCount, 60);
    room.setMessagesOpen(true);
    expect(room.unreadCount, 0);

    await connector.socket.close(4004, '房间已关闭');
    await Future<void>.delayed(Duration.zero);
    expect(room.active, isFalse);
    expect(room.error, '房间已关闭');
  });
}
