import 'dart:async';

import 'package:bear_tv_core/bear_tv_core.dart';
import 'package:flutter/material.dart';

import '../../core/mobile_app_controller.dart';
import '../../core/mobile_scope.dart';
import '../../core/theme.dart';
import '../../core/update_controller.dart';
import '../../data/settings_store.dart';
import '../../widgets/secret_text_field.dart';
import '../../widgets/app_toast.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _tmdbKey = TextEditingController();
  final _proxyBase = TextEditingController();
  final _backend = TextEditingController();
  final _publicWebUrl = TextEditingController();
  final _importUrl = TextEditingController();
  MobileAppController? _app;
  bool _loaded = false;
  bool _saving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _app = MobileScope.of(context);
    _tmdbKey.text = _app!.settings.tmdbApiKey;
    _proxyBase.text = _app!.settings.proxyBase;
    _backend.text = _app!.settings.accountApiUrl;
    _publicWebUrl.text = _app!.settings.publicWebUrl;
    _loaded = true;
  }

  @override
  void dispose() {
    _tmdbKey.dispose();
    _proxyBase.dispose();
    _backend.dispose();
    _publicWebUrl.dispose();
    _importUrl.dispose();
    super.dispose();
  }

  Future<void> _saveGeneral() async {
    final app = _app!;
    setState(() => _saving = true);
    try {
      await app.settings.setTmdbApiKey(_tmdbKey.text);
      await app.settings.setProxyBase(_proxyBase.text);
      await app.settings.setPublicWebUrl(_publicWebUrl.text);
      final backendError = await app.account.setApiUrl(_backend.text);
      if (backendError != null) throw FormatException(backendError);
      await app.reloadAfterSettingsChanged();
      if (mounted) {
        showAppToast(context, '设置已保存');
      }
    } catch (error) {
      if (mounted) {
        final message = error is FormatException
            ? error.message
            : error is ArgumentError
                ? '${error.message ?? error}'
                : friendlyNetworkErrorMessage(
                    error,
                    fallback: '保存失败，请稍后重试',
                  );
        showAppToast(context, message, error: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = _app!;
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.tune_rounded, color: AppColors.accent2),
            SizedBox(width: 9),
            Text('设置', style: TextStyle(fontWeight: FontWeight.w800)),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: _saving ? null : _saveGeneral,
              child: _saving
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('保存'),
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              _Section(
                title: '资源配置',
                trailing: IconButton(
                  tooltip: '添加资源',
                  onPressed: () => _editCmsSource(app),
                  icon: const Icon(Icons.add_rounded),
                ),
                child: _CmsSourceList(app: app),
              ),
              const SizedBox(height: 14),
              _Section(
                title: '弹幕',
                trailing: IconButton(
                  tooltip: '添加弹幕源',
                  onPressed: () => _editDanmakuSource(app),
                  icon: const Icon(Icons.add_rounded),
                ),
                child: _DanmakuSourceList(
                  app: app,
                  onChanged: () => setState(() {}),
                ),
              ),
              const SizedBox(height: 14),
              _Section(
                title: 'TMDB',
                child: Column(
                  children: [
                    SecretTextField(
                      controller: _tmdbKey,
                      label: 'API Key',
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          const Expanded(
                            child: Text(
                              '使用反向代理',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                          Switch(
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            value: app.settings.proxyEnabled,
                            onChanged: (value) async {
                              await app.settings.setProxyEnabled(value);
                              await app.reloadAfterSettingsChanged();
                              setState(() {});
                            },
                          ),
                        ],
                      ),
                    ),
                    SecretTextField(
                      controller: _proxyBase,
                      label: '代理 origin',
                      hint: 'https://tmdb-proxy.example.com',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _Section(
                title: '熊熊TV 后端',
                child: Column(
                  children: [
                    SecretTextField(
                      controller: _backend,
                      label: '后端 origin',
                      hint: 'https://api.example.com',
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 10),
                    SecretTextField(
                      controller: _publicWebUrl,
                      label: 'Web 公共地址',
                      hint: 'https://watch.example.com',
                      keyboardType: TextInputType.url,
                    ),
                    if (app.account.signedIn &&
                        _backend.text.trim() != app.settings.accountApiUrl)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '请先退出当前账号，再修改后端地址',
                            style: TextStyle(color: AppColors.gold),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _Section(
                title: '配置导入',
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _importUrl,
                        keyboardType: TextInputType.url,
                        decoration: const InputDecoration(
                          hintText: 'http/https 配置地址',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton(
                      onPressed: () => _import(app),
                      child: const Text('导入'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const _Section(
                title: '版本更新',
                child: _MobileUpdaterSection(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _import(MobileAppController app) async {
    try {
      final count = await app.settings.importConfig(_importUrl.text);
      await app.reloadAfterSettingsChanged();
      _tmdbKey.text = app.settings.tmdbApiKey;
      _proxyBase.text = app.settings.proxyBase;
      _backend.text = app.settings.accountApiUrl;
      _publicWebUrl.text = app.settings.publicWebUrl;
      if (mounted) {
        setState(() {});
        showAppToast(context, '已导入 $count 组配置');
      }
    } catch (error) {
      if (mounted) {
        final message = error is FormatException
            ? error.message
            : friendlyNetworkErrorMessage(
                error,
                fallback: '导入失败，请稍后重试',
              );
        showAppToast(context, message, error: true);
      }
    }
  }

  Future<void> _editCmsSource(
    MobileAppController app, {
    CmsSite? current,
  }) async {
    final id = TextEditingController(text: current?.id);
    final name = TextEditingController(text: current?.name);
    final api = TextEditingController(text: current?.api);
    final detail = TextEditingController(text: current?.detail);
    final result = await showModalBottomSheet<CmsSite>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => Padding(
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
              Text(
                current == null ? '添加资源站' : '编辑资源站',
                style:
                    const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: id,
                enabled: current == null,
                decoration: const InputDecoration(
                  labelText: '唯一 ID',
                  hintText: '例如 my_source',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: '名称'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: api,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(labelText: 'CMS apiv3 接口'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: detail,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: '详情页前缀（可选）',
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () {
                  final normalizedId = normalizeCmsSourceId(id.text);
                  final idError = cmsSourceIdError(normalizedId);
                  if (idError != null || normalizeCmsApi(api.text) == null) {
                    showAppToast(
                      context,
                      idError ?? '请填写有效的 CMS apiv3 接口',
                      error: true,
                    );
                    return;
                  }
                  Navigator.pop(
                    context,
                    CmsSite(
                      id: normalizedId,
                      name: name.text.trim().isEmpty
                          ? normalizedId
                          : name.text.trim(),
                      api: api.text.trim(),
                      detail: detail.text.trim().isEmpty
                          ? null
                          : detail.text.trim(),
                      headers: current?.headers ?? const {},
                    ),
                  );
                },
                child: const Text('保存'),
              ),
            ],
          ),
        ),
      ),
    );
    id.dispose();
    name.dispose();
    api.dispose();
    detail.dispose();
    if (result == null) return;
    final sites = app.settings.cmsSites
        .where((site) => site.id != result.id)
        .toList()
      ..add(result);
    await app.settings.setCmsSites(sites);
    if (!app.settings.selectedSourceIds.contains(result.id)) {
      await app.settings.setSelectedSourceIds([
        ...app.settings.selectedSourceIds,
        result.id,
      ]);
    }
    await app.reloadAfterSettingsChanged();
    if (mounted) setState(() {});
  }

  Future<void> _editDanmakuSource(
    MobileAppController app, {
    DanmakuSource? current,
  }) async {
    final name = TextEditingController(text: current?.name);
    final base = TextEditingController(text: current?.baseUrl);
    final token = TextEditingController(text: current?.token);
    final result = await showModalBottomSheet<DanmakuSource>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              '弹幕源',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: '名称'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: base,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(labelText: '服务地址'),
            ),
            const SizedBox(height: 10),
            SecretTextField(
              controller: token,
              label: 'Token',
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () {
                if (base.text.trim().isEmpty || token.text.trim().isEmpty) {
                  return;
                }
                Navigator.pop(
                  context,
                  DanmakuSource(
                    id: current?.id ??
                        'dm_${DateTime.now().microsecondsSinceEpoch}',
                    name: name.text.trim(),
                    baseUrl: base.text.trim(),
                    token: token.text.trim(),
                  ),
                );
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    base.dispose();
    token.dispose();
    if (result == null) return;
    final sources = app.settings.danmakuSources
        .where((source) => source.id != result.id)
        .toList()
      ..add(result);
    await app.settings.setDanmakuSources(sources);
    if (mounted) setState(() {});
  }
}

class _MobileUpdaterSection extends StatefulWidget {
  const _MobileUpdaterSection();

  @override
  State<_MobileUpdaterSection> createState() => _MobileUpdaterSectionState();
}

class _MobileUpdaterSectionState extends State<_MobileUpdaterSection> {
  late final MobileUpdateController _controller = MobileUpdateController();

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
    unawaited(_controller.check());
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_changed);
    _controller.dispose();
    super.dispose();
  }

  static String _size(int bytes) =>
      '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';

  @override
  Widget build(BuildContext context) {
    final info = _controller.appInfo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          info == null
              ? '当前版本：读取中…'
              : '当前版本：v${info.versionName} · Build ${info.versionCode}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        if (info != null && info.supportedAbis.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            '设备架构：${info.supportedAbis.join(' / ')}',
            style: const TextStyle(color: AppColors.textDim, fontSize: 13),
          ),
        ],
        const SizedBox(height: 12),
        ..._status(context),
      ],
    );
  }

  List<Widget> _status(BuildContext context) {
    final state = _controller.state;
    final release = _controller.release;
    if (state == UpdateState.checking) {
      return const [
        LinearProgressIndicator(),
        SizedBox(height: 8),
        Text('正在检查更新…'),
      ];
    }
    if (state == UpdateState.upToDate) {
      return [
        const Text('已是最新版本'),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            onPressed: _controller.check,
            child: const Text('重新检查'),
          ),
        ),
      ];
    }
    if (state == UpdateState.failed) {
      return [
        Text(
          _controller.error ?? '操作失败，请重试',
          style: const TextStyle(color: Color(0xFFFF8A80)),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            onPressed: _controller.retry,
            child: const Text('重试'),
          ),
        ),
      ];
    }
    if (state == UpdateState.available && release != null) {
      final abi = _controller.abi;
      return [
        Text('发现新版本 v${release.baseVersion}'),
        if (!_controller.androidInstallSupported) ...[
          const SizedBox(height: 4),
          const Text(
            'iOS 版本需要通过发布页更新，应用内不会下载或安装 APK。',
            style: TextStyle(color: AppColors.textDim, fontSize: 13),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: _controller.openReleasePage,
              icon: const Icon(Icons.open_in_new_rounded),
              label: const Text('前往下载最新版本'),
            ),
          ),
        ] else if (abi == null) ...[
          const SizedBox(height: 4),
          const Text(
            '该版本没有提供此设备架构可用的安装包。',
            style: TextStyle(color: AppColors.textDim, fontSize: 13),
          ),
        ] else ...[
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: _controller.download,
              icon: const Icon(Icons.download_rounded),
              label: Text('下载更新（$abi）'),
            ),
          ),
        ],
      ];
    }
    if (state == UpdateState.downloading) {
      return [
        LinearProgressIndicator(
          value: _controller.progress > 0 ? _controller.progress : null,
        ),
        const SizedBox(height: 8),
        Text(
          _controller.progress <= 0
              ? '正在连接…'
              : '下载中 ${(_controller.progress * 100).round()}%',
        ),
      ];
    }
    if (state == UpdateState.downloaded) {
      return [
        Text('更新包已下载（${_size(_controller.apkSize)}）'),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            FilledButton(
              onPressed: _controller.install,
              child: const Text('安装更新'),
            ),
            OutlinedButton(
              onPressed: _controller.download,
              child: const Text('重新下载'),
            ),
          ],
        ),
      ];
    }
    return [
      const Text('检查是否有新版本可用。'),
      const SizedBox(height: 10),
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton(
          onPressed: _controller.check,
          child: const Text('检查更新'),
        ),
      ),
    ];
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child, this.trailing});
  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 3,
                    height: 18,
                    decoration: const BoxDecoration(
                      gradient: AppColors.primaryGradient,
                      borderRadius: BorderRadius.all(Radius.circular(3)),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (trailing != null) trailing!,
                ],
              ),
              const SizedBox(height: 10),
              child,
            ],
          ),
        ),
      );
}

class _CmsSourceList extends StatefulWidget {
  const _CmsSourceList({required this.app});
  final MobileAppController app;

  @override
  State<_CmsSourceList> createState() => _CmsSourceListState();
}

class _CmsSourceListState extends State<_CmsSourceList> {
  static const _collapsedCount = 3;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final sites = widget.app.settings.cmsSites;
    if (sites.isEmpty) return const Text('尚未配置资源站');
    final selected = widget.app.settings.selectedSourceIds.toSet();
    final visible =
        _expanded ? sites : sites.take(_collapsedCount).toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final site in visible)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _SourceEntry(
              leading: Switch(
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                value: selected.contains(site.id),
                onChanged: (value) async {
                  final ids = {...selected};
                  value ? ids.add(site.id) : ids.remove(site.id);
                  await widget.app.settings.setSelectedSourceIds(ids.toList());
                  await widget.app.reloadAfterSettingsChanged();
                },
              ),
              title: site.name,
              subtitle: Text(
                '${site.id} · ${site.api}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: PopupMenuButton<String>(
                onSelected: (action) async {
                  if (action == 'delete') {
                    await widget.app.settings.setCmsSites(
                      sites.where((value) => value.id != site.id).toList(),
                    );
                    await widget.app.reloadAfterSettingsChanged();
                    return;
                  }
                  final state =
                      context.findAncestorStateOfType<_SettingsPageState>();
                  await state?._editCmsSource(
                    widget.app,
                    current: site,
                  );
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('编辑')),
                  PopupMenuItem(value: 'delete', child: Text('删除')),
                ],
              ),
            ),
          ),
        if (sites.length > _collapsedCount) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => setState(() => _expanded = !_expanded),
            icon: Icon(
              _expanded
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.keyboard_arrow_down_rounded,
            ),
            label: Text(
              _expanded ? '收起资源' : '展开全部 ${sites.length} 个资源',
            ),
          ),
        ],
      ],
    );
  }
}

class _DanmakuSourceList extends StatefulWidget {
  const _DanmakuSourceList({required this.app, required this.onChanged});
  final MobileAppController app;
  final VoidCallback onChanged;

  @override
  State<_DanmakuSourceList> createState() => _DanmakuSourceListState();
}

class _DanmakuSourceListState extends State<_DanmakuSourceList> {
  static const _collapsedCount = 3;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final sources = widget.app.settings.danmakuSources;
    if (sources.isEmpty) return const Text('尚未配置弹幕源');
    final defaultId = widget.app.settings.danmakuDefaultSourceId;
    final ordered = [...sources]..sort((a, b) {
        if (a.id == defaultId) return -1;
        if (b.id == defaultId) return 1;
        return 0;
      });
    final visible = _expanded
        ? sources
        : ordered.take(_collapsedCount).toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text(
            '点击弹幕源可设为默认；自动匹配、手动搜索和手动选集都会使用默认源。',
            style: TextStyle(color: AppColors.textDim, fontSize: 13),
          ),
        ),
        for (final source in visible)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _SourceEntry(
              leading: Icon(
                source.id == defaultId
                    ? Icons.check_circle_rounded
                    : Icons.subtitles_rounded,
                color: AppColors.accent2,
              ),
              title: source.id == defaultId
                  ? '${source.label} · 默认'
                  : source.label,
              subtitle: Text(
                source.baseUrl,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () async {
                await widget.app.settings.setDanmakuDefaultSourceId(source.id);
                widget.onChanged();
              },
              trailing: PopupMenuButton<String>(
                onSelected: (action) async {
                  final state =
                      context.findAncestorStateOfType<_SettingsPageState>();
                  if (action == 'default') {
                    await widget.app.settings
                        .setDanmakuDefaultSourceId(source.id);
                    widget.onChanged();
                    return;
                  }
                  if (action == 'edit') {
                    await state?._editDanmakuSource(
                      widget.app,
                      current: source,
                    );
                    return;
                  }
                  await widget.app.settings.setDanmakuSources(
                    sources.where((value) => value.id != source.id).toList(),
                  );
                  widget.onChanged();
                },
                itemBuilder: (_) => [
                  if (source.id != defaultId)
                    const PopupMenuItem(
                      value: 'default',
                      child: Text('设为默认'),
                    ),
                  const PopupMenuItem(value: 'edit', child: Text('编辑')),
                  const PopupMenuItem(value: 'delete', child: Text('删除')),
                ],
              ),
            ),
          ),
        if (sources.length > _collapsedCount) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => setState(() => _expanded = !_expanded),
            icon: Icon(
              _expanded
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.keyboard_arrow_down_rounded,
            ),
            label: Text(
              _expanded ? '收起弹幕源' : '展开全部 ${sources.length} 个弹幕源',
            ),
          ),
        ],
      ],
    );
  }
}

class _SourceEntry extends StatelessWidget {
  const _SourceEntry({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.trailing,
    this.onTap,
  });

  final Widget leading;
  final String title;
  final Widget subtitle;
  final Widget trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.glass,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: AppColors.glassBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 9, 4, 9),
            child: Row(
              children: [
                leading,
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 3),
                      DefaultTextStyle.merge(
                        style: const TextStyle(
                          color: AppColors.textDim,
                          fontSize: 13,
                        ),
                        child: subtitle,
                      ),
                    ],
                  ),
                ),
                trailing,
              ],
            ),
          ),
        ),
      );
}
