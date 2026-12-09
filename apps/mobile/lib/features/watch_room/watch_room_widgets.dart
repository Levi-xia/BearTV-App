import 'dart:async';
import 'dart:math' as math;

import 'package:bear_tv_core/bear_tv_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/account_controller.dart';
import '../../core/theme.dart';
import '../../watch_room/watch_room_controller.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/secret_text_field.dart';
import '../settings/settings_page.dart';

Future<bool> ensureWatchRoomLogin(
  BuildContext context,
  CloudAccountController account,
) async {
  if (account.signedIn) return true;
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _WatchRoomLoginSheet(account: account),
  );
  return result == true && account.signedIn;
}

class _WatchRoomLoginSheet extends StatefulWidget {
  const _WatchRoomLoginSheet({required this.account});

  final CloudAccountController account;

  @override
  State<_WatchRoomLoginSheet> createState() => _WatchRoomLoginSheetState();
}

class _WatchRoomLoginSheetState extends State<_WatchRoomLoginSheet> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String _error = '';

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final username = _username.text.trim();
    if (username.isEmpty || _password.text.isEmpty) {
      setState(() => _error = '请输入账号和密码');
      return;
    }
    setState(() {
      _busy = true;
      _error = '';
    });
    final ok = await widget.account.login(username, _password.text);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _busy = false;
      _error = widget.account.error.isEmpty ? '登录失败' : widget.account.error;
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '登录后使用一起看',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _username,
                textInputAction: TextInputAction.next,
                autofocus: true,
                decoration: const InputDecoration(labelText: '账号'),
              ),
              const SizedBox(height: 12),
              SecretTextField(
                controller: _password,
                label: '密码',
                onSubmitted: (_) => unawaited(_submit()),
              ),
              if (_error.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  _error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              if (widget.account.accountApiUrl.isEmpty)
                TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const SettingsPage(),
                    ),
                  ),
                  child: const Text('前往设置后端地址'),
                ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _busy || widget.account.accountApiUrl.isEmpty
                    ? null
                    : _submit,
                child: _busy
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('登录'),
              ),
            ],
          ),
        ),
      );
}

class WatchRoomChatBubbles extends StatefulWidget {
  const WatchRoomChatBubbles({
    super.key,
    required this.room,
    required this.controlsVisible,
    this.bottomInset = 48,
  });

  final WatchRoomController room;
  final bool controlsVisible;
  final double bottomInset;

  @override
  State<WatchRoomChatBubbles> createState() => _WatchRoomChatBubblesState();
}

class _WatchRoomChatBubblesState extends State<WatchRoomChatBubbles> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    widget.room.addListener(_changed);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant WatchRoomChatBubbles oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.room != widget.room) {
      oldWidget.room.removeListener(_changed);
      widget.room.addListener(_changed);
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.room.removeListener(_changed);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now =
        DateTime.now().millisecondsSinceEpoch + widget.room.clockOffsetMs;
    final items = widget.room.messages.where((message) {
      return widget.controlsVisible || now - message.createdAt < 6000;
    }).toList(growable: false);
    final visible = items.length > 5 ? items.sublist(items.length - 5) : items;
    if (visible.isEmpty) return const SizedBox.shrink();
    return IgnorePointer(
      child: SafeArea(
        child: Align(
          alignment: Alignment.bottomRight,
          child: Padding(
            padding: EdgeInsets.fromLTRB(72, 0, 14, widget.bottomInset),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 280),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final message in visible)
                    Container(
                      margin: const EdgeInsets.only(top: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: message.isSystem
                            ? const Color(0x73120D09)
                            : message.memberId == widget.room.state?.memberId
                                ? const Color(0xB8C47D2C)
                                : const Color(0xA8120D09),
                        borderRadius: BorderRadius.only(
                          topLeft: const Radius.circular(12),
                          topRight: const Radius.circular(12),
                          bottomLeft: Radius.circular(
                            message.memberId == widget.room.state?.memberId
                                ? 12
                                : 3,
                          ),
                          bottomRight: Radius.circular(
                            message.memberId == widget.room.state?.memberId
                                ? 3
                                : 12,
                          ),
                        ),
                        border: Border.all(color: const Color(0x29FFFFFF)),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x33000000),
                            blurRadius: 12,
                            offset: Offset(0, 3),
                          ),
                        ],
                      ),
                      child: message.isSystem
                          ? Text(
                              message.text,
                              textAlign: TextAlign.right,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xBFFFFFFF),
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                height: 1.4,
                              ),
                            )
                          : Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: '${message.name}：',
                                    style: const TextStyle(
                                      color: Color(0xFFF1B24A),
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  TextSpan(text: message.text),
                                ],
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xF2FFFFFF),
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                height: 1.45,
                              ),
                            ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class WatchRoomChatButton extends StatelessWidget {
  const WatchRoomChatButton({
    super.key,
    required this.room,
  });

  final WatchRoomController room;

  @override
  Widget build(BuildContext context) => Badge(
        isLabelVisible: room.unreadCount > 0,
        label: Text(room.unreadCount > 9 ? '9+' : '${room.unreadCount}'),
        child: IconButton.filled(
          tooltip: '房间聊天',
          style: IconButton.styleFrom(
            foregroundColor: Colors.white,
            backgroundColor: Colors.black.withValues(alpha: .52),
          ),
          onPressed: () => showWatchRoomChat(context, room),
          icon: const Icon(Icons.chat_bubble_outline_rounded),
        ),
      );
}

Future<void> showWatchRoomChat(
  BuildContext context,
  WatchRoomController room,
) async {
  room.setMessagesOpen(true);
  await _showRoomRightPanel<void>(
    context,
    (_) => _WatchRoomChatPanel(room: room),
  );
  room.setMessagesOpen(false);
}

class _WatchRoomChatPanel extends StatefulWidget {
  const _WatchRoomChatPanel({required this.room});

  final WatchRoomController room;

  @override
  State<_WatchRoomChatPanel> createState() => _WatchRoomChatPanelState();
}

class _WatchRoomChatPanelState extends State<_WatchRoomChatPanel> {
  final _draft = TextEditingController();
  final _scroll = ScrollController();
  static const _emojis = ['👍', '😂', '❤️', '🎉', '😮', '😢', '🙏', '👏'];

  @override
  void initState() {
    super.initState();
    widget.room.addListener(_changed);
  }

  @override
  void dispose() {
    widget.room.removeListener(_changed);
    _draft.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _send([String? text]) {
    final value = (text ?? _draft.text).trim();
    if (value.isEmpty) return;
    if (!widget.room.connected) {
      showAppToast(context, '房间正在重连，暂时无法发送消息', error: true);
      return;
    }
    if (!widget.room.sendChat(value)) {
      showAppToast(context, '发送太快，请稍后再试', error: true);
      return;
    }
    _draft.clear();
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final cooldown = widget.room.chatCooldownRemainingMs;
    final canSend = widget.room.canSendChat;
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 12, 18, 14 + keyboard),
      child: Column(
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  '房间聊天',
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                    letterSpacing: .2,
                  ),
                ),
              ),
              IconButton(
                tooltip: '关闭聊天',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: widget.room.messages.isEmpty
                ? const Center(child: Text('还没有消息'))
                : ListView.builder(
                    controller: _scroll,
                    itemCount: widget.room.messages.length,
                    itemBuilder: (context, index) {
                      final message = widget.room.messages[index];
                      final own =
                          message.memberId == widget.room.state?.memberId;
                      return Align(
                        alignment: message.isSystem
                            ? Alignment.center
                            : own
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: message.isSystem
                                ? AppColors.glass
                                : own
                                    ? AppColors.accent
                                    : AppColors.cardBg,
                            borderRadius: BorderRadius.only(
                              topLeft: const Radius.circular(13),
                              topRight: const Radius.circular(13),
                              bottomLeft: Radius.circular(own ? 13 : 3),
                              bottomRight: Radius.circular(own ? 3 : 13),
                            ),
                            border: Border.all(color: AppColors.glassBorder),
                          ),
                          child: Text(
                            message.isSystem
                                ? message.text
                                : '${message.name}：${message.text}',
                            style: TextStyle(
                              color: own
                                  ? AppColors.focusInk
                                  : message.isSystem
                                      ? AppColors.textDim
                                      : AppColors.text,
                              height: 1.4,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          const SizedBox(height: 8),
          if (cooldown > 0)
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '发送过快，${(cooldown / 1000).ceil()} 秒后可继续',
                  style: const TextStyle(
                    color: AppColors.textDim,
                    fontSize: 11,
                  ),
                ),
              ),
            ),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final emoji in _emojis)
                SizedBox(
                  width: 36,
                  height: 34,
                  child: TextButton(
                    onPressed: canSend ? () => _send(emoji) : null,
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      backgroundColor: AppColors.glass,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                    child: Text(emoji, style: const TextStyle(fontSize: 18)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _draft,
                  maxLength: 50,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  decoration: const InputDecoration(
                    hintText: '说点什么…',
                    counterText: '',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: canSend ? _send : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(64, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                child: const Text('发送'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<T?> _showRoomRightPanel<T>(
  BuildContext context,
  WidgetBuilder builder, {
  bool barrierDismissible = true,
}) =>
    showGeneralDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierLabel: '关闭房间浮层',
      barrierColor: const Color(0x99000000),
      transitionDuration: const Duration(milliseconds: 230),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        final size = MediaQuery.sizeOf(dialogContext);
        final width = math.min(
          470.0,
          size.width * (size.width >= 700 ? .46 : .88),
        );
        return Align(
          alignment: Alignment.centerRight,
          child: Material(
            color: const Color(0xF70B1020),
            elevation: 18,
            shadowColor: Colors.black,
            child: ClipRRect(
              borderRadius: const BorderRadius.horizontal(
                left: Radius.circular(24),
              ),
              child: SizedBox(
                width: width,
                height: double.infinity,
                child: SafeArea(
                  left: false,
                  child: builder(dialogContext),
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final offset = Tween<Offset>(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).animate(
          CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
        );
        return SlideTransition(position: offset, child: child);
      },
    );

Future<void> showWatchRoomInvite(
  BuildContext context,
  WatchRoomController room,
) =>
    _showRoomRightPanel<void>(
      context,
      (_) => _WatchRoomInvitePanel(room: room),
    );

class _WatchRoomInvitePanel extends StatelessWidget {
  const _WatchRoomInvitePanel({required this.room});

  final WatchRoomController room;

  @override
  Widget build(BuildContext context) {
    final text = room.inviteLink.isNotEmpty ? room.inviteLink : room.shareText;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _RoomPanelHeader(
            title: '邀请一起看',
            subtitle: room.state?.content.title ?? '',
            onClose: () => Navigator.pop(context),
          ),
          const SizedBox(height: 18),
          DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.glass,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.glassBorder),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: SelectableText(
                text,
                style: const TextStyle(height: 1.55, fontSize: 13),
              ),
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              if (!context.mounted) return;
              showAppToast(context, '邀请信息已复制');
            },
            icon: const Icon(Icons.copy_rounded),
            label: const Text('复制邀请'),
          ),
          const Spacer(),
          const _RoomHint('邀请链接只包含当前房间凭据，不包含账号密码。'),
        ],
      ),
    );
  }
}

Future<void> showWatchRoomManagement(
  BuildContext context,
  WatchRoomController room, {
  bool fromSmallPlayer = false,
}) =>
    showWatchRoomPanel(
      context,
      room,
      fromSmallPlayer: fromSmallPlayer,
    );

Future<void> showWatchRoomPanel(
  BuildContext context,
  WatchRoomController room, {
  WatchRoomContent? createContent,
  WatchRoomPlayback? createPlayback,
  bool fromSmallPlayer = false,
}) {
  assert(
    (createContent == null) == (createPlayback == null),
    '创建房间时必须同时提供内容和播放进度',
  );
  Widget buildPanel(bool compact) {
    final content = createContent;
    final playback = createPlayback;
    if (content != null && playback != null) {
      return _WatchRoomEntryPanel(
        room: room,
        content: content,
        playback: playback,
        compact: compact,
      );
    }
    return _WatchRoomManagementPanel(
      room: room,
      compact: compact,
    );
  }

  if (fromSmallPlayer) {
    final size = MediaQuery.sizeOf(context);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: true,
      enableDrag: true,
      showDragHandle: false,
      barrierColor: const Color(0xAA000000),
      backgroundColor: Colors.transparent,
      builder: (_) => _WatchRoomBottomPanelSurface(
        maxHeight: size.height * .9,
        child: buildPanel(true),
      ),
    );
  }
  return _showRoomRightPanel<void>(
    context,
    (_) => buildPanel(false),
    barrierDismissible: true,
  );
}

class _WatchRoomBottomPanelSurface extends StatelessWidget {
  const _WatchRoomBottomPanelSurface({
    required this.maxHeight,
    required this.child,
  });

  final double maxHeight;
  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF111A2B), Color(0xFF080E19)],
              ),
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              border: Border(
                top: BorderSide(color: Color(0x24FFFFFF)),
              ),
            ),
            child: ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(20)),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 8),
                  Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0x66FFFFFF),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Flexible(
                    fit: FlexFit.loose,
                    child: child,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class _WatchRoomEntryPanel extends StatefulWidget {
  const _WatchRoomEntryPanel({
    required this.room,
    required this.content,
    required this.playback,
    required this.compact,
  });

  final WatchRoomController room;
  final WatchRoomContent content;
  final WatchRoomPlayback playback;
  final bool compact;

  @override
  State<_WatchRoomEntryPanel> createState() => _WatchRoomEntryPanelState();
}

class _WatchRoomEntryPanelState extends State<_WatchRoomEntryPanel> {
  bool _creating = false;
  bool _created = false;
  String _error = '';

  Future<void> _create() async {
    if (_creating) return;
    setState(() {
      _creating = true;
      _error = '';
    });
    try {
      await widget.room.create(
        content: widget.content,
        playback: widget.playback,
      );
      if (!mounted) return;
      setState(() {
        _creating = false;
        _created = true;
      });
      showAppToast(context, '房间已创建');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _creating = false;
        _error = switch (error) {
          CloudApiException(:final message) => message,
          FormatException(:final message) => message,
          _ => widget.room.error.isEmpty ? '房间创建失败，请稍后重试' : widget.room.error,
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final child = _created
        ? _WatchRoomManagementPanel(
            room: widget.room,
            compact: widget.compact,
          )
        : _buildCreatePanel();
    return PopScope(canPop: !_creating, child: child);
  }

  Widget _buildCreatePanel() {
    final content = widget.content;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
      child: Column(
        mainAxisSize: widget.compact ? MainAxisSize.min : MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _RoomPanelHeader(
            title: '一起看',
            subtitle: '创建后邀请好友同步观看',
            onClose: _creating ? null : () => Navigator.pop(context),
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0x2EC47D2C), Color(0x121A263A)],
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.glassBorder),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: const BoxDecoration(
                    color: Color(0x26C47D2C),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.groups_rounded,
                    color: AppColors.accent2,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        content.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        [
                          if (content.episodeLabel.isNotEmpty)
                            content.episodeLabel,
                          if (content.sourceName.isNotEmpty) content.sourceName,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textDim,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const _RoomHint('好友加入后会跟随你的播放、暂停、选集和拖动进度。'),
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: const Color(0x24FF6B6B),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0x44FF7777)),
              ),
              child: Text(
                _error,
                style: const TextStyle(
                  color: Color(0xFFFFB4B4),
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _creating ? null : _create,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
            ),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              child: _creating
                  ? const Row(
                      key: ValueKey('creating'),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: 9),
                        Text('正在创建…'),
                      ],
                    )
                  : const Text(
                      '创建一起看房间',
                      key: ValueKey('create'),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WatchRoomManagementPanel extends StatefulWidget {
  const _WatchRoomManagementPanel({
    required this.room,
    this.compact = false,
  });

  final WatchRoomController room;
  final bool compact;

  @override
  State<_WatchRoomManagementPanel> createState() =>
      _WatchRoomManagementPanelState();
}

class _WatchRoomManagementPanelState extends State<_WatchRoomManagementPanel> {
  @override
  void initState() {
    super.initState();
    widget.room.addListener(_changed);
  }

  @override
  void dispose() {
    widget.room.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _copyInvite() async {
    final text = widget.room.inviteLink.isNotEmpty
        ? widget.room.inviteLink
        : widget.room.shareText;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    showAppToast(context, '邀请信息已复制');
  }

  Future<void> _memberAction(
    WatchRoomMember member,
    String action,
  ) async {
    final transfer = action == 'transfer';
    final ok = await _confirmRoomAction(
      context,
      title: transfer ? '转让房主' : '移出成员',
      message: transfer
          ? '将房主转让给 ${member.name} 后，你将切换为跟随模式。'
          : '确认将 ${member.name} 移出当前房间？',
      confirmLabel: transfer ? '确认转让' : '确认移出',
      icon: transfer ? Icons.workspace_premium_rounded : Icons.person_remove,
      danger: !transfer,
    );
    if (!ok) return;
    if (transfer) {
      widget.room.transferLeader(member.id);
    } else {
      widget.room.removeMember(member.id);
    }
  }

  Future<void> _leave() async {
    final room = widget.room;
    final ok = await _confirmRoomAction(
      context,
      title: '离开房间',
      message:
          room.isLeader ? '房主身份会自动转给下一位仍在房间的成员。' : '离开后将停止同步，你可以随时通过邀请重新加入。',
      confirmLabel: '离开',
      icon: Icons.logout_rounded,
      danger: true,
    );
    if (!ok || !mounted) return;
    Navigator.pop(context);
    await room.leave();
  }

  Future<void> _closeRoom() async {
    final ok = await _confirmRoomAction(
      context,
      title: '关闭房间',
      message: '所有成员都会被移出，房间记录和实时连接将立即结束。',
      confirmLabel: '关闭房间',
      icon: Icons.stop_circle_outlined,
      danger: true,
    );
    if (!ok || !mounted) return;
    Navigator.pop(context);
    await widget.room.closeRoom();
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final state = room.state;
    if (state == null) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            _RoomPanelHeader(
              title: '房间管理',
              onClose: () => Navigator.pop(context),
            ),
            const Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(strokeWidth: 2),
                    SizedBox(height: 12),
                    Text('正在连接房间…'),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }
    final invite =
        room.inviteLink.isNotEmpty ? room.inviteLink : room.shareText;
    final items = _contentItems(room, state, invite);
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 10, 0),
      child: _RoomPanelHeader(
        title: '房间管理',
        subtitle: state.content.title,
        onClose: () => Navigator.pop(context),
      ),
    );
    if (widget.compact) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          header,
          Flexible(
            fit: FlexFit.loose,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
              child: Column(children: items),
            ),
          ),
        ],
      );
    }
    return Column(
      children: [
        header,
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
            children: items,
          ),
        ),
      ],
    );
  }

  List<Widget> _contentItems(
    WatchRoomController room,
    WatchRoomState state,
    String invite,
  ) =>
      [
        _RoomStatusCard(room: room),
        const SizedBox(height: 10),
        const _RoomSectionTitle(title: '邀请'),
        const SizedBox(height: 6),
        DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.glass,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.glassBorder),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(11, 5, 5, 5),
            child: Row(
              children: [
                const Icon(
                  Icons.link_rounded,
                  size: 17,
                  color: AppColors.textDim,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    invite,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textDim,
                      fontSize: 11,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: _copyInvite,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  icon: const Icon(Icons.copy_rounded, size: 15),
                  label: const Text('复制', style: TextStyle(fontSize: 11)),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        _RoomSectionTitle(title: '成员 ${room.memberProfiles.length}/8'),
        const SizedBox(height: 6),
        for (final member in room.memberProfiles)
          _RoomMemberRow(
            member: member,
            isMe: member.id == state.memberId,
            isLeader: member.id == state.leaderMemberId,
            canManage:
                room.isLeader && room.connected && member.id != state.memberId,
            onTransfer: () => unawaited(_memberAction(member, 'transfer')),
            onRemove: () => unawaited(_memberAction(member, 'remove')),
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _leave,
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFFFA2A2),
                  side: const BorderSide(color: Color(0x66FF6B6B)),
                  minimumSize: const Size.fromHeight(42),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                icon: const Icon(Icons.logout_rounded, size: 17),
                label: const Text('离开房间'),
              ),
            ),
            if (room.isLeader) ...[
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _closeRoom,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF8D3038),
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(42),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  icon: const Icon(Icons.stop_circle_outlined, size: 17),
                  label: const Text('关闭房间'),
                ),
              ),
            ],
          ],
        ),
      ];
}

Future<bool> _confirmRoomAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  required IconData icon,
  bool danger = false,
}) async =>
    await showGeneralDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '取消房间操作',
      barrierColor: const Color(0xAA000000),
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (dialogContext, animation, secondaryAnimation) => Center(
        child: Material(
          color: Colors.transparent,
          elevation: 20,
          shadowColor: Colors.black,
          child: Container(
            width: math.min(360, MediaQuery.sizeOf(dialogContext).width * .86),
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF172238), Color(0xFF0A111E)],
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: danger ? const Color(0x55FF7777) : AppColors.glassBorder,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x99000000),
                  blurRadius: 30,
                  offset: Offset(0, 12),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: danger
                        ? const Color(0x25FF6B6B)
                        : const Color(0x25C47D2C),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    icon,
                    color: danger ? const Color(0xFFFF9292) : AppColors.accent2,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppColors.textDim,
                    fontSize: 13,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: const Text('取消'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => Navigator.pop(dialogContext, true),
                        style: danger
                            ? FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF9C3540),
                                foregroundColor: Colors.white,
                              )
                            : null,
                        child: Text(confirmLabel),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
      transitionBuilder: (context, animation, secondaryAnimation, child) =>
          FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween(begin: .96, end: 1.0).animate(
            CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
          ),
          child: child,
        ),
      ),
    ) ==
    true;

class _RoomPanelHeader extends StatelessWidget {
  const _RoomPanelHeader({
    required this.title,
    required this.onClose,
    this.subtitle = '',
  });

  final String title;
  final String subtitle;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                    letterSpacing: .2,
                  ),
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textDim,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            tooltip: '关闭',
            onPressed: onClose,
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      );
}

class _RoomHint extends StatelessWidget {
  const _RoomHint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.info_outline_rounded,
            size: 15,
            color: AppColors.textDim,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: AppColors.textDim,
                fontSize: 11,
                height: 1.45,
              ),
            ),
          ),
        ],
      );
}

class _RoomStatusCard extends StatelessWidget {
  const _RoomStatusCard({required this.room});

  final WatchRoomController room;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0x2EC47D2C), Color(0x101A263A)],
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.glassBorder),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: const BoxDecoration(
                color: Color(0x26C47D2C),
                shape: BoxShape.circle,
              ),
              child: Icon(
                room.connected ? Icons.cloud_done_rounded : Icons.sync_rounded,
                color: AppColors.accent2,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    room.connected ? '房间已连接' : '正在连接房间',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    room.connected
                        ? '${room.memberProfiles.length} 人 · 延迟 ${room.latencyMs} ms'
                        : room.reconnecting
                            ? '连接中断，正在重试'
                            : '等待连接',
                    style: const TextStyle(
                      color: AppColors.textDim,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color:
                    room.isLeader ? const Color(0x33C47D2C) : AppColors.glass,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                room.isLeader ? '房主' : '跟随',
                style: TextStyle(
                  color: room.isLeader ? AppColors.accent2 : AppColors.textDim,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      );
}

class _RoomSectionTitle extends StatelessWidget {
  const _RoomSectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Text(
        title,
        style: const TextStyle(
          color: AppColors.textDim,
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      );
}

class _RoomMemberRow extends StatelessWidget {
  const _RoomMemberRow({
    required this.member,
    required this.isMe,
    required this.isLeader,
    required this.canManage,
    required this.onTransfer,
    required this.onRemove,
  });

  final WatchRoomMember member;
  final bool isMe;
  final bool isLeader;
  final bool canManage;
  final VoidCallback onTransfer;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 5),
        padding: const EdgeInsets.fromLTRB(9, 7, 6, 7),
        decoration: BoxDecoration(
          color: AppColors.glass,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.glassBorder),
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 16,
              backgroundColor:
                  isLeader ? AppColors.accent : const Color(0xFF29364A),
              foregroundColor: isLeader ? AppColors.focusInk : AppColors.text,
              child: Text(
                member.name.trim().isEmpty
                    ? '?'
                    : member.name.trim()[0].toUpperCase(),
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${member.name}${isMe ? '（我）' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isLeader ? '房主' : '成员',
                    style: const TextStyle(
                      color: AppColors.textDim,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            if (canManage) ...[
              TextButton(
                onPressed: onTransfer,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 30),
                ),
                child: const Text('转让', style: TextStyle(fontSize: 11)),
              ),
              TextButton(
                onPressed: onRemove,
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFFFF9A9A),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 30),
                ),
                child: const Text('移出', style: TextStyle(fontSize: 11)),
              ),
            ],
          ],
        ),
      );
}
