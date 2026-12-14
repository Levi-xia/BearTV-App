import 'dart:async';

import 'package:flutter/material.dart'
    show Icons, TextInputAction, TextInputType, showDialog;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/app_controller.dart';
import '../core/app_scope.dart';
import '../core/theme.dart';
import 'focus_fx.dart';
import 'focusable.dart';
import 'on_screen_keyboard.dart';

Future<void> showAccountEntry(BuildContext context) async {
  final app = AppScope.read(context);
  if (app.cloudAccount.accountApiUrl.trim().isEmpty) {
    final go = await showDialog<bool>(
      context: context,
      barrierColor: const Color(0xCC03060E),
      builder: (_) => const _BackendRequiredPanel(),
    );
    if (go == true) app.openBackendSettings();
    return;
  }
  if (!app.cloudAccount.signedIn) {
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      barrierColor: const Color(0xCC03060E),
      builder: (_) => _CloudLoginPanel(
        initialError: app.cloudAccount.error,
        useSystemIme: app.searchUseSystemIme,
        onLogin: (username, password) async {
          final success = await app.loginCloud(username, password);
          return success
              ? null
              : (app.cloudAccount.error.isEmpty
                  ? '登录失败，请检查账号和网络'
                  : app.cloudAccount.error);
        },
      ),
    );
    if (ok == true) {
      app.showToast('登录成功 · 已切换到云端播放记录');
    }
    return;
  }
  await showDialog<void>(
    context: context,
    barrierColor: const Color(0xCC03060E),
    builder: (_) => _CloudAccountPanel(
      app: app,
      onLogout: () => Navigator.of(context).pop(),
    ),
  );
}

Widget accountAvatar(AppController app, {bool focused = false}) {
  final username =
      app.cloudAccount.signedIn ? app.cloudAccount.user?.username ?? '' : '';
  final initial =
      username.isEmpty ? '' : username.substring(0, 1).toUpperCase();
  return Container(
    width: 56,
    height: 56,
    alignment: Alignment.center,
    decoration: focused
        ? FocusFx.pill(focused, radius: 28)
        : BoxDecoration(
            color: username.isEmpty ? const Color(0x66717A88) : AppColors.glass,
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.hairline),
          ),
    child: initial.isEmpty
        ? const Icon(
            Icons.person_outline,
            size: 30,
            color: Color(0xFFD5D9DF),
          )
        : Text(
            initial,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: AppColors.text,
              fontFamilyFallback: kFontFallback,
            ),
          ),
  );
}

class _DialogPanel extends StatelessWidget {
  const _DialogPanel({required this.width, required this.child});
  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          width: width,
          padding: const EdgeInsets.fromLTRB(32, 30, 32, 26),
          decoration: BoxDecoration(
            color: AppColors.cardBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.hairline),
          ),
          child: child,
        ),
      );
}

class _BackendRequiredPanel extends StatefulWidget {
  const _BackendRequiredPanel();

  @override
  State<_BackendRequiredPanel> createState() => _BackendRequiredPanelState();
}

class _BackendRequiredPanelState extends State<_BackendRequiredPanel> {
  final _goSettingsFocus = FocusNode(debugLabel: 'backendRequiredGoSettings');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _goSettingsFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _goSettingsFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FocusScope(
        autofocus: true,
        child: _DialogPanel(
          width: 560,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '尚未配置后端地址',
                style: TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.w800,
                  color: AppColors.text,
                  fontFamilyFallback: kFontFallback,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                '请先在设置中填写 BearTV 统一后端地址。前往后会自动定位到后端地址输入框。',
                style: TextStyle(
                  fontSize: 16,
                  height: 1.6,
                  color: AppColors.textDim,
                  fontFamilyFallback: kFontFallback,
                ),
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  _DialogButton(
                    label: '取消',
                    onPressed: () => Navigator.of(context).pop(false),
                  ),
                  const SizedBox(width: 14),
                  _DialogButton(
                    label: '前往设置',
                    primary: true,
                    autofocus: true,
                    focusNode: _goSettingsFocus,
                    onPressed: () => Navigator.of(context).pop(true),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
}

class _CloudLoginPanel extends StatefulWidget {
  const _CloudLoginPanel({
    required this.initialError,
    required this.useSystemIme,
    required this.onLogin,
  });

  final String initialError;
  final bool useSystemIme;
  final Future<String?> Function(String username, String password) onLogin;

  @override
  State<_CloudLoginPanel> createState() => _CloudLoginPanelState();
}

class _CloudLoginPanelState extends State<_CloudLoginPanel> {
  String _username = '';
  String _password = '';
  String _error = '';
  bool _busy = false;

  Future<void> _editUsername() async {
    final value = await showOnScreenKeyboard(
      context,
      title: '输入用户名',
      initial: _username,
      hint: '请输入 BearTV 用户名',
      useSystemIme: widget.useSystemIme,
    );
    if (!mounted || value == null) return;
    setState(() {
      _username = value.trim();
      _error = '';
    });
  }

  Future<void> _editPassword() async {
    final value = await showOnScreenKeyboard(
      context,
      title: '输入密码',
      initial: _password,
      obscure: true,
      hint: '密码只用于本次登录验证，不会保存在本机',
      useSystemIme: widget.useSystemIme,
    );
    if (!mounted || value == null) return;
    setState(() {
      _password = value;
      _error = '';
    });
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_username.trim().isEmpty || _password.isEmpty) {
      setState(() => _error = '请输入用户名和密码');
      return;
    }
    setState(() {
      _busy = true;
      _error = '';
    });
    String error;
    try {
      error = await widget.onLogin(_username.trim(), _password) ?? '';
    } catch (e) {
      error = '登录失败：$e';
    }
    if (!mounted) return;
    if (error.isEmpty) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final detail = _error.isNotEmpty ? _error : widget.initialError;
    return FocusScope(
      autofocus: true,
      child: _DialogPanel(
        width: 640,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '登录 BearTV',
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                color: AppColors.text,
                fontFamilyFallback: kFontFallback,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              '输入框会跟随设置中的输入法配置；登录失败会保留当前输入，可直接修改后重试。',
              style: TextStyle(
                fontSize: 15,
                color: AppColors.textDim,
                fontFamilyFallback: kFontFallback,
              ),
            ),
            const SizedBox(height: 22),
            const _FieldLabel('用户名'),
            const SizedBox(height: 8),
            _AccountCredentialField(
              value: _username,
              hint: '点击输入用户名',
              autofocus: true,
              enabled: !_busy,
              onPressed: () => unawaited(_editUsername()),
            ),
            const SizedBox(height: 16),
            const _FieldLabel('密码'),
            const SizedBox(height: 8),
            _AccountCredentialField(
              value: _password,
              hint: '点击输入密码',
              obscure: true,
              enabled: !_busy,
              onPressed: () => unawaited(_editPassword()),
            ),
            if (detail.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                detail,
                style: const TextStyle(
                  fontSize: 15,
                  height: 1.5,
                  color: Color(0xFFFF8A80),
                  fontFamilyFallback: kFontFallback,
                ),
              ),
            ],
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _DialogButton(
                  label: '取消',
                  onPressed:
                      _busy ? () {} : () => Navigator.of(context).pop(false),
                ),
                const SizedBox(width: 14),
                _DialogButton(
                  label: _busy ? '登录中…' : '登录',
                  primary: true,
                  onPressed: _busy ? () {} : () => unawaited(_submit()),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountCredentialField extends StatelessWidget {
  const _AccountCredentialField({
    required this.value,
    required this.hint,
    required this.enabled,
    required this.onPressed,
    this.obscure = false,
    this.autofocus = false,
  });

  final String value;
  final String hint;
  final bool enabled;
  final VoidCallback onPressed;
  final bool obscure;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final display =
        value.isEmpty ? hint : (obscure ? '•' * value.length : value);
    return Focusable(
      autofocus: autofocus,
      onPressed: enabled ? onPressed : () {},
      ensureVisibleAlignment: 0.5,
      builder: (context, focused) => Container(
        height: 58,
        width: double.infinity,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color: const Color(0x14FFFFFF),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: focused ? AppColors.accent : AppColors.glassBorder,
            width: focused ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                display,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 18,
                  color: value.isEmpty ? AppColors.textDim : AppColors.text,
                  fontFamilyFallback: kFontFallback,
                ),
              ),
            ),
            if (enabled) ...[
              const SizedBox(width: 12),
              Text(
                '修改',
                style: TextStyle(
                  fontSize: 15,
                  color: focused ? AppColors.accent : AppColors.textDim,
                  fontFamilyFallback: kFontFallback,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CloudAccountPanel extends StatefulWidget {
  const _CloudAccountPanel({required this.app, required this.onLogout});
  final AppController app;
  final VoidCallback onLogout;

  @override
  State<_CloudAccountPanel> createState() => _CloudAccountPanelState();
}

class _CloudAccountPanelState extends State<_CloudAccountPanel> {
  bool _busy = false;
  final FocusNode _syncFocus = FocusNode(debugLabel: 'accountSync');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _syncFocus.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _expiry(int value) {
    if (value <= 0) return '有效期未知';
    final date = DateTime.fromMillisecondsSinceEpoch(value);
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')} '
        '${date.hour.toString().padLeft(2, '0')}:'
        '${date.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.app,
      builder: (context, _) {
        final account = widget.app.cloudAccount;
        return FocusScope(
          autofocus: true,
          child: _DialogPanel(
            width: 620,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  account.user?.username ?? 'BearTV 账号',
                  style: const TextStyle(
                    fontSize: 27,
                    fontWeight: FontWeight.w800,
                    color: AppColors.text,
                    fontFamilyFallback: kFontFallback,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  account.syncing ? '正在同步云端记录…' : '云端播放记录已启用',
                  style: const TextStyle(
                    fontSize: 16,
                    color: AppColors.textDim,
                    fontFamilyFallback: kFontFallback,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  account.error.isEmpty
                      ? '会话有效至 ${_expiry(widget.app.settings.accountSessionExpiresAt)}'
                      : account.error,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.5,
                    color: account.error.isEmpty
                        ? AppColors.textDim
                        : const Color(0xFFFF8A80),
                    fontFamilyFallback: kFontFallback,
                  ),
                ),
                if (account.localImportAvailable) ...[
                  const SizedBox(height: 14),
                  const Text(
                    '检测到本机 Hive 播放记录。它们不会自动上传，可按需合并到云端。',
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.5,
                      color: AppColors.textDim,
                      fontFamilyFallback: kFontFallback,
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                Wrap(
                  spacing: 14,
                  runSpacing: 12,
                  children: [
                    _DialogButton(
                      label: account.syncing ? '同步中…' : '立即同步',
                      primary: true,
                      autofocus: true,
                      focusNode: _syncFocus,
                      onPressed: account.syncing
                          ? () {}
                          : () => unawaited(_run(widget.app.syncCloudNow)),
                    ),
                    if (account.localImportAvailable)
                      _DialogButton(
                        label: '导入本机历史',
                        onPressed: _busy
                            ? () {}
                            : () => unawaited(_run(() async {
                                  final ok =
                                      await widget.app.importLocalHistory();
                                  widget.app.showToast(
                                      ok ? '已合并本机历史并开始同步' : '没有可导入的本机历史');
                                })),
                      ),
                    _DialogButton(
                      label: '退出登录',
                      onPressed: _busy
                          ? () {}
                          : () => unawaited(_run(() async {
                                await widget.app.logoutCloud();
                                widget.app.showToast('已退出 · 已恢复本机播放记录');
                                widget.onLogout();
                              })),
                    ),
                    _DialogButton(
                      label: '关闭',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class DirectInputField extends StatefulWidget {
  const DirectInputField({
    super.key,
    required this.hint,
    required this.onChanged,
    this.initialValue = '',
    this.obscure = false,
    this.autofocus = false,
    this.enabled = true,
    this.focusNode,
    this.onSubmitted,
  });

  final String hint;
  final ValueChanged<String> onChanged;
  final String initialValue;
  final bool obscure;
  final bool autofocus;
  final bool enabled;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSubmitted;

  @override
  State<DirectInputField> createState() => _DirectInputFieldState();
}

class _DirectInputFieldState extends State<DirectInputField> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialValue);
  FocusNode? _ownedBoxFocus;
  final _fieldFocus = FocusNode(debugLabel: 'credentialField');
  bool _editing = false;

  FocusNode get _boxFocus =>
      widget.focusNode ??
      (_ownedBoxFocus ??= FocusNode(debugLabel: 'directInputBox'));

  @override
  void initState() {
    super.initState();
    _fieldFocus.onKeyEvent = _handleFieldKey;
  }

  @override
  void didUpdateWidget(covariant DirectInputField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_editing &&
        widget.initialValue != oldWidget.initialValue &&
        _controller.text != widget.initialValue) {
      _controller.text = widget.initialValue;
    }
  }

  KeyEventResult _handleFieldKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.goBack ||
        key == LogicalKeyboardKey.browserBack) {
      _endEdit();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _beginEdit() {
    if (!widget.enabled || _editing) return;
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fieldFocus.requestFocus();
    });
  }

  void _endEdit() {
    if (!_editing) return;
    _fieldFocus.unfocus();
    widget.onSubmitted?.call(_controller.text);
    setState(() => _editing = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _boxFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _ownedBoxFocus?.dispose();
    _fieldFocus.dispose();
    super.dispose();
  }

  Widget _displayBox() {
    final text = _controller.text;
    final display = text.isEmpty
        ? widget.hint
        : (widget.obscure ? '•' * text.length : text);
    return Focusable(
      focusNode: _boxFocus,
      autofocus: widget.autofocus,
      onPressed: widget.enabled ? _beginEdit : () {},
      ensureVisibleAlignment: 0.5,
      builder: (context, focused) => Container(
        height: 58,
        width: double.infinity,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color: const Color(0x14FFFFFF),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: focused ? AppColors.accent : AppColors.glassBorder,
            width: focused ? 2 : 1,
          ),
        ),
        child: Text(
          display,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 18,
            color: text.isEmpty ? AppColors.textDim : AppColors.text,
            fontFamilyFallback: kFontFallback,
          ),
        ),
      ),
    );
  }

  Widget _editableBox() => Container(
        height: 58,
        width: double.infinity,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color: const Color(0x14FFFFFF),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.accent, width: 2),
        ),
        child: EditableText(
          controller: _controller,
          focusNode: _fieldFocus,
          maxLines: 1,
          obscureText: widget.obscure,
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.done,
          onChanged: widget.onChanged,
          onSubmitted: (_) => _endEdit(),
          cursorColor: AppColors.accent,
          backgroundCursorColor: AppColors.textDim,
          style: const TextStyle(
            fontSize: 18,
            color: AppColors.text,
            fontFamilyFallback: kFontFallback,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) =>
      _editing ? _editableBox() : _displayBox();
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: AppColors.text,
          fontFamilyFallback: kFontFallback,
        ),
      );
}

class _DialogButton extends StatelessWidget {
  const _DialogButton({
    required this.label,
    required this.onPressed,
    this.primary = false,
    this.autofocus = false,
    this.focusNode,
  });

  final String label;
  final VoidCallback onPressed;
  final bool primary;
  final bool autofocus;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    return Focusable(
      autofocus: autofocus,
      focusNode: focusNode,
      onPressed: onPressed,
      ensureVisibleAlignment: 0.5,
      builder: (context, focused) => FocusFx.scale(
        focused,
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
          decoration: FocusFx.pill(
            focused,
            radius: 14,
            base: primary
                ? BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(14),
                  )
                : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: focused || primary ? AppColors.focusInk : AppColors.text,
              fontFamilyFallback: kFontFallback,
            ),
          ),
        ),
      ),
    );
  }
}
