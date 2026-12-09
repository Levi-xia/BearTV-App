import 'package:cached_network_image/cached_network_image.dart';
import 'package:bear_tv_core/bear_tv_core.dart';
import 'package:flutter/material.dart';

import '../../core/account_controller.dart';
import '../../core/format.dart';
import '../../core/mobile_scope.dart';
import '../../core/theme.dart';
import '../../player/player_page.dart';
import '../../widgets/secret_text_field.dart';
import '../../widgets/app_toast.dart';
import '../downloads/downloads_page.dart';
import '../settings/settings_page.dart';
import '../watch_room/watch_room_pages.dart';
import '../watch_room/watch_room_widgets.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = MobileScope.of(context);
    final account = app.account;
    final history = app.history.entries;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: const SizedBox.shrink(),
        actions: [
          IconButton(
            tooltip: '设置',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const SettingsPage(),
              ),
            ),
            icon: const Icon(Icons.settings_outlined),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
              children: [
                _AccountCard(account: account),
                const SizedBox(height: 20),
                if (account.localImportAvailable) ...[
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.cloud_upload_outlined),
                      title: const Text('导入本机记录'),
                      subtitle: const Text('将登录前的本机播放记录上传到云端'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () async {
                        final ok = await account.importLocalHistory();
                        if (context.mounted) {
                          showAppToast(
                            context,
                            ok ? '本机记录已导入' : '没有可导入的记录',
                            error: !ok,
                          );
                        }
                      },
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                _QuickActions(
                  onWatchRoom: () async {
                    final ok = await ensureWatchRoomLogin(context, app.account);
                    if (!ok || !context.mounted) return;
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const WatchRoomJoinPage(),
                      ),
                    );
                  },
                  onDownloads: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                        builder: (_) => const DownloadsPage()),
                  ),
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '最近播放',
                        style: TextStyle(
                            fontSize: 20, fontWeight: FontWeight.w800),
                      ),
                    ),
                    Text(
                      account.signedIn ? '云端记录' : '本机记录',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (history.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 42),
                    child: Center(child: Text('还没有播放记录')),
                  )
                else
                  Card(
                    child: Column(
                      children: [
                        for (var i = 0; i < history.length; i++) ...[
                          if (i > 0) const Divider(height: 1, indent: 16),
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 6,
                            ),
                            leading: _HistoryCover(
                              key: ValueKey(history[i].key),
                              entry: history[i],
                            ),
                            title: Text(
                              history[i].item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${history[i].sourceName.isEmpty ? history[i].sourceId : history[i].sourceName}'
                              ' · ${history[i].episodeTitle.isEmpty ? '第 ${history[i].episodeIndex + 1} 集' : history[i].episodeTitle}'
                              '\n已看 ${formatPlaybackClock(history[i].positionMs)}'
                              ' / ${formatPlaybackClock(history[i].durationMs)}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            isThreeLine: true,
                            trailing: IconButton(
                              tooltip: '删除记录',
                              onPressed: () =>
                                  app.history.remove(history[i].key),
                              icon: const Icon(Icons.close_rounded),
                            ),
                            onTap: () => openHistory(context, history[i]),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HistoryCover extends StatefulWidget {
  const _HistoryCover({super.key, required this.entry});
  final HistoryEntry entry;

  @override
  State<_HistoryCover> createState() => _HistoryCoverState();
}

class _HistoryCoverState extends State<_HistoryCover> {
  bool _requested = false;
  bool _failed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _repair();
  }

  @override
  void didUpdateWidget(covariant _HistoryCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.key != widget.entry.key ||
        oldWidget.entry.item.posterUrl != widget.entry.item.posterUrl) {
      _requested = false;
      _failed = false;
      _repair();
    }
  }

  void _repair({bool force = false}) {
    if (_requested) return;
    final entry = widget.entry;
    final hasImage = entry.item.posterUrl.isNotEmpty ||
        entry.item.cardUrl.isNotEmpty ||
        entry.item.bgUrl.isNotEmpty;
    if (hasImage && !force) return;
    _requested = true;
    final app = MobileScope.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) app.repairHistoryCover(entry, force: force);
    });
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.entry.item.posterUrl.isNotEmpty
        ? widget.entry.item.posterUrl
        : widget.entry.item.cardUrl.isNotEmpty
            ? widget.entry.item.cardUrl
            : widget.entry.item.bgUrl;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: 48,
        height: 66,
        child: url.isEmpty
            ? const ColoredBox(
                color: AppColors.glass,
                child: Icon(Icons.movie_outlined),
              )
            : CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.cover,
                errorWidget: (context, source, error) {
                  if (!_failed) {
                    _failed = true;
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted) return;
                      _requested = false;
                      _repair(force: true);
                    });
                  }
                  return const ColoredBox(
                    color: AppColors.glass,
                    child: Icon(Icons.movie_outlined),
                  );
                },
              ),
      ),
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({required this.account});
  final CloudAccountController account;

  @override
  Widget build(BuildContext context) {
    final username = account.user?.username ?? '';
    final initial =
        username.trim().isEmpty ? '' : username.trim()[0].toUpperCase();
    return GestureDetector(
      onTap: account.signedIn
          ? () => _showAccountActions(context, account)
          : () => showLoginSheet(context, account),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF111B31), AppColors.cardBg],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 30,
                  backgroundColor:
                      account.signedIn ? AppColors.accent : AppColors.textDim,
                  foregroundColor: AppColors.focusInk,
                  child: initial.isEmpty
                      ? const Icon(Icons.person_rounded)
                      : Text(
                          initial,
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        account.signedIn ||
                                account.status == CloudAccountStatus.offline
                            ? username
                            : '未登录',
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        account.error.isNotEmpty
                            ? account.error
                            : account.signedIn
                                ? '云端播放记录已连接'
                                : '登录后可跨设备同步播放记录',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (account.status == CloudAccountStatus.connecting)
                  const SizedBox.square(
                    dimension: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else if (account.status == CloudAccountStatus.offline)
                  OutlinedButton(
                    onPressed: account.retry,
                    child: const Text('重试'),
                  )
                else if (!account.signedIn)
                  FilledButton(
                    onPressed: () => showLoginSheet(context, account),
                    child: const Text('登录'),
                  )
                else
                  const Icon(Icons.chevron_right_rounded),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _showAccountActions(
  BuildContext context,
  CloudAccountController account,
) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.sync_rounded),
              title: const Text('立即同步播放记录'),
              onTap: () async {
                Navigator.pop(sheetContext);
                await account.syncNow();
              },
            ),
            ListTile(
              leading: const Icon(Icons.logout_rounded),
              title: const Text('退出登录'),
              onTap: () async {
                Navigator.pop(sheetContext);
                await account.logout();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

class _QuickActions extends StatelessWidget {
  const _QuickActions({
    required this.onWatchRoom,
    required this.onDownloads,
  });
  final VoidCallback onWatchRoom;
  final VoidCallback onDownloads;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onWatchRoom,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8, vertical: 16),
                  child: Column(
                    children: [
                      Icon(Icons.groups_rounded),
                      SizedBox(height: 6),
                      Text(
                        '一起看',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onDownloads,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8, vertical: 16),
                  child: Column(
                    children: [
                      Icon(Icons.download_done_outlined),
                      SizedBox(height: 6),
                      Text(
                        '下载',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
}

Future<void> showLoginSheet(
  BuildContext context,
  CloudAccountController account,
) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _LoginSheet(account: account),
    );

class _LoginSheet extends StatefulWidget {
  const _LoginSheet({required this.account});
  final CloudAccountController account;

  @override
  State<_LoginSheet> createState() => _LoginSheetState();
}

class _LoginSheetState extends State<_LoginSheet> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool busy = false;
  String error = '';

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (widget.account.accountApiUrl.isEmpty) {
      setState(() => error = '请先在设置中配置熊熊TV 后端地址');
      return;
    }
    setState(() {
      busy = true;
      error = '';
    });
    final ok = await widget.account.login(_username.text, _password.text);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      busy = false;
      error = widget.account.error.isEmpty ? '登录失败' : widget.account.error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final backendConfigured = widget.account.accountApiUrl.isNotEmpty;
    return Padding(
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
              '登录熊熊TV',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              backendConfigured ? '使用设置中已保存的熊熊TV后端登录' : '尚未配置后端地址',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _username,
              autofocus: backendConfigured,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: '账号'),
            ),
            const SizedBox(height: 12),
            SecretTextField(
              controller: _password,
              label: '密码',
              onSubmitted: (_) => _submit(),
            ),
            if (error.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            if (!backendConfigured) ...[
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: () {
                  final navigator = Navigator.of(context, rootNavigator: true);
                  Navigator.pop(context);
                  navigator.push(
                    MaterialPageRoute<void>(
                      builder: (_) => const SettingsPage(),
                    ),
                  );
                },
                icon: const Icon(Icons.settings_outlined),
                label: const Text('前往设置后端地址'),
              ),
            ],
            const SizedBox(height: 18),
            FilledButton(
              onPressed: busy || !backendConfigured ? null : _submit,
              child: busy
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
}
