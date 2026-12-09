import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/mobile_scope.dart';
import '../../player/player_page.dart';
import '../../watch_room/invite_link_parser.dart';
import '../../watch_room/watch_room_controller.dart';
import 'watch_room_widgets.dart';

class WatchRoomJoinPage extends StatefulWidget {
  const WatchRoomJoinPage({super.key});

  @override
  State<WatchRoomJoinPage> createState() => _WatchRoomJoinPageState();
}

class _WatchRoomJoinPageState extends State<WatchRoomJoinPage> {
  final _link = TextEditingController();
  final _roomId = TextEditingController();
  final _invite = TextEditingController();
  WatchRoomController? _room;
  bool _joining = false;
  String _error = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _room ??= MobileScope.of(context).watchRoom;
  }

  @override
  void dispose() {
    _link.dispose();
    _roomId.dispose();
    _invite.dispose();
    super.dispose();
  }

  void _parseLink() {
    if (_link.text.trim().isEmpty) return;
    try {
      final invite = parseWatchRoomInvite(_link.text);
      _roomId.text = invite.roomId;
      _invite.text = invite.inviteToken;
      setState(() => _error = '');
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  Future<void> _join() async {
    final app = MobileScope.of(context);
    final room = _room!;
    if (_joining) return;
    if (!await ensureWatchRoomLogin(context, app.account)) return;
    _parseLink();
    if (!mounted) return;
    if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(
      _roomId.text.trim().toLowerCase(),
    )) {
      setState(() => _error = '请输入有效的房间 ID');
      return;
    }
    if (_invite.text.trim().isEmpty) {
      setState(() => _error = '请输入邀请令牌');
      return;
    }
    setState(() {
      _joining = true;
      _error = '';
    });
    try {
      await room.join(id: _roomId.text, invite: _invite.text);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const WatchRoomLobbyPage(),
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error is FormatException ? error.message : '$error';
        });
      }
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = MobileScope.of(context);
    final room = app.watchRoom;
    return Scaffold(
      appBar: AppBar(title: const Text('一起看')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 32),
            children: [
              if (room.active)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.meeting_room_rounded),
                    title: Text(
                        '当前房间 ${room.state?.content.title ?? room.roomId}'),
                    subtitle: Text(
                      room.connected
                          ? '已连接 ${room.memberProfiles.length} 人'
                          : '正在连接',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const WatchRoomLobbyPage(),
                      ),
                    ),
                  ),
                ),
              if (room.active) const SizedBox(height: 14),
              Text(
                app.account.signedIn
                    ? '使用 ${app.account.user?.username ?? ''} 加入'
                    : '创建和加入房间需要先登录',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              if (!app.account.signedIn) ...[
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () async {
                    final ok = await ensureWatchRoomLogin(context, app.account);
                    if (ok && mounted) setState(() {});
                  },
                  child: const Text('登录'),
                ),
              ],
              const SizedBox(height: 18),
              TextField(
                controller: _link,
                keyboardType: TextInputType.url,
                onChanged: (_) => _parseLink(),
                onSubmitted: (_) => _parseLink(),
                decoration: const InputDecoration(
                  labelText: '邀请链接',
                  hintText: 'https://…/watch-room/…',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _roomId,
                autocorrect: false,
                decoration: const InputDecoration(labelText: '房间 ID'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _invite,
                autocorrect: false,
                decoration: const InputDecoration(labelText: '邀请令牌'),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () {
                    _link.clear();
                    _roomId.clear();
                    _invite.clear();
                    setState(() => _error = '');
                  },
                  child: const Text('清空'),
                ),
              ),
              if (_error.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  _error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _joining ? null : _join,
                icon: _joining
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.login_rounded),
                label: Text(_joining ? '正在加入…' : '进入房间'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class WatchRoomLobbyPage extends StatefulWidget {
  const WatchRoomLobbyPage({super.key});

  @override
  State<WatchRoomLobbyPage> createState() => _WatchRoomLobbyPageState();
}

class _WatchRoomLobbyPageState extends State<WatchRoomLobbyPage> {
  WatchRoomController? _room;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = MobileScope.of(context).watchRoom;
    if (identical(next, _room)) return;
    _room?.removeListener(_changed);
    _room = next..addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _room?.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final room = _room!;
    final state = room.state;
    final closed = !room.active;
    return Scaffold(
      appBar: AppBar(
        title: const Text('一起看房间'),
        actions: [
          IconButton(
            tooltip: '房间管理',
            onPressed: state == null
                ? null
                : () => showWatchRoomManagement(context, room),
            icon: const Icon(Icons.groups_rounded),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 32),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        closed ? '房间已结束' : state?.content.title ?? '正在连接房间…',
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        closed
                            ? room.error.isEmpty
                                ? '房间已关闭或离开'
                                : room.error
                            : state == null
                                ? room.error
                                : '${state.content.sourceName} · ${state.content.episodeLabel}',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          Chip(
                            avatar: Icon(
                              room.connected
                                  ? Icons.cloud_done_rounded
                                  : Icons.cloud_sync_rounded,
                            ),
                            label: Text(
                              room.connected
                                  ? '已连接 · ${room.latencyMs} ms'
                                  : room.reconnecting
                                      ? '正在重连'
                                      : '未连接',
                            ),
                          ),
                          Chip(
                            avatar: const Icon(Icons.people_alt_rounded),
                            label: Text('${room.memberProfiles.length} 人'),
                          ),
                          Chip(
                            avatar: Icon(
                              room.isLeader
                                  ? Icons.workspace_premium_rounded
                                  : Icons.visibility_rounded,
                            ),
                            label: Text(room.isLeader ? '我是房主' : '跟随房主'),
                          ),
                        ],
                      ),
                      if (room.error.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          room.error,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              if (room.memberProfiles.isNotEmpty)
                Card(
                  child: Column(
                    children: [
                      for (var i = 0; i < room.memberProfiles.length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        ListTile(
                          leading: CircleAvatar(
                            child: Text(
                              room.memberProfiles[i].name.isEmpty
                                  ? '?'
                                  : room.memberProfiles[i].name
                                      .trim()[0]
                                      .toUpperCase(),
                            ),
                          ),
                          title: Text(room.memberProfiles[i].name),
                          subtitle: Text(
                            room.memberProfiles[i].id == state?.leaderMemberId
                                ? '房主'
                                : '成员',
                          ),
                          trailing: room.memberProfiles[i].id == state?.memberId
                              ? const Chip(label: Text('我'))
                              : null,
                        ),
                      ],
                    ],
                  ),
                ),
              const SizedBox(height: 16),
              if (closed)
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('返回'),
                )
              else ...[
                OutlinedButton.icon(
                  onPressed: () => showWatchRoomInvite(context, room),
                  icon: const Icon(Icons.person_add_alt_1_rounded),
                  label: const Text('邀请好友'),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: state == null
                      ? null
                      : () => openRoomPlayback(context, state.content),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('进入房间播放'),
                ),
              ],
              if (!closed && !room.joining && !room.connected) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => unawaited(room.reconnectNow()),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('重新连接'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
