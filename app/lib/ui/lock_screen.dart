import 'package:flutter/material.dart';

import '../state/app_controller.dart';

/// 本机密码初始化与解锁界面（对齐管理接口 `setup` / `locked` 语义）。
final class LockScreen extends StatefulWidget {
  final AppController controller;

  const LockScreen({super.key, required this.controller});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

final class _LockScreenState extends State<LockScreen> {
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  String? _localValidationError;

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final pwd = _passwordController.text;
    if (widget.controller.needsSetup) {
      if (pwd.isEmpty) {
        setState(() => _localValidationError = '请输入初始密码');
        return;
      }
      if (pwd != _confirmController.text) {
        setState(() => _localValidationError = '两次输入的密码不一致');
        return;
      }
      setState(() => _localValidationError = null);
      await widget.controller.setupPassword(pwd);
    } else {
      setState(() => _localValidationError = null);
      await widget.controller.unlock(pwd);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final isSetup = ctrl.needsSetup;
    final errorText = _localValidationError ?? ctrl.errorMessage;
    final theme = Theme.of(context);

    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Card(
            margin: const EdgeInsets.all(24),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(Icons.sync_lock, size: 44, color: theme.colorScheme.primary),
                  const SizedBox(height: 12),
                  Text(
                    'ItemSync',
                    style: theme.textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isSetup ? '首次启动请设置本机管理密码' : '输入本机管理密码以解锁同步控制台',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    key: const Key('lock_password_field'),
                    controller: _passwordController,
                    obscureText: true,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: isSetup ? '设置本机密码' : '本机密码',
                      border: const OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => isSetup ? null : _submit(),
                  ),
                  if (isSetup) ...[
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('lock_confirm_field'),
                      controller: _confirmController,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: '确认本机密码',
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _submit(),
                    ),
                  ],
                  if (errorText != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      errorText,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    key: const Key('lock_submit_button'),
                    onPressed: ctrl.busy ? null : _submit,
                    child: ctrl.busy
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(isSetup ? '设置并进入' : '解锁'),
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
