import 'package:flutter/material.dart';

import '../l10n/generated/app_localizations.dart';
import '../state/app_controller.dart';
import '../state/locale_preference.dart';
import 'design_tokens.dart';
import 'window_chrome.dart';

enum _LocalLockError { empty, mismatch }

/// 极简本机密码初始化与解锁卡片（无介绍文案与宣传栏，居中轻量小卡片）。
final class LockScreen extends StatefulWidget {
  final AppController controller;

  const LockScreen({super.key, required this.controller});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

final class _LockScreenState extends State<LockScreen> {
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _obscurePassword = true;
  _LocalLockError? _localValidationError;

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
        setState(() => _localValidationError = _LocalLockError.empty);
        return;
      }
      if (pwd != _confirmController.text) {
        setState(() => _localValidationError = _LocalLockError.mismatch);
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
    final l10n = AppLocalizations.of(context)!;
    final ctrl = widget.controller;
    final isSetup = ctrl.needsSetup;
    final errorText = switch (_localValidationError) {
      _LocalLockError.empty => l10n.lockValidationEmpty,
      _LocalLockError.mismatch => l10n.lockValidationMismatch,
      null => ctrl.feedback != null && ctrl.feedback!.isError
          ? ctrl.feedback!.resolve(l10n)
          : null,
    };

    return Scaffold(
      backgroundColor: AppPalette.rail,
      body: SafeArea(
        child: Column(
          children: [
            SizedBox(
              height: 38,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Expanded(child: WindowDragArea(child: SizedBox.expand())),
                  Center(child: _LanguageMenuButton(controller: ctrl)),
                  const SizedBox(width: 4),
                  const WindowCaptionButtons(height: 38),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 360),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.fromLTRB(26, 26, 26, 24),
                          decoration: BoxDecoration(
                            color: AppPalette.canvas,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppPalette.line),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x0D182026),
                                blurRadius: 18,
                                offset: Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 28,
                                    height: 28,
                                    decoration: BoxDecoration(
                                      color: AppPalette.accentSoft,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Icon(
                                      Icons.sync_alt,
                                      size: 16,
                                      color: AppPalette.accent,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    l10n.appTitle,
                                    style: Theme.of(context).textTheme.titleMedium,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 18),
                              Text(
                                isSetup ? l10n.lockHeadingSetup : l10n.lockHeadingUnlock,
                                style: Theme.of(context).textTheme.headlineSmall,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                isSetup ? l10n.lockSubtitleSetup : l10n.lockSubtitleUnlock,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(height: 18),
                              TextField(
                                key: const Key('lock_password_field'),
                                controller: _passwordController,
                                obscureText: _obscurePassword,
                                autofocus: true,
                                decoration: InputDecoration(
                                  labelText: isSetup
                                      ? l10n.lockFieldSetupLabel
                                      : l10n.lockFieldUnlockLabel,
                                  suffixIcon: IconButton(
                                    tooltip: _obscurePassword
                                        ? l10n.lockShowPasswordTooltip
                                        : l10n.lockHidePasswordTooltip,
                                    onPressed: () =>
                                        setState(() => _obscurePassword = !_obscurePassword),
                                    icon: Icon(
                                      _obscurePassword
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                      size: 18,
                                      color: AppPalette.muted,
                                    ),
                                  ),
                                ),
                                onSubmitted: (_) => isSetup ? null : _submit(),
                              ),
                              if (isSetup) ...[
                                const SizedBox(height: 12),
                                TextField(
                                  key: const Key('lock_confirm_field'),
                                  controller: _confirmController,
                                  obscureText: _obscurePassword,
                                  decoration: InputDecoration(
                                    labelText: l10n.lockFieldConfirmLabel,
                                  ),
                                  onSubmitted: (_) => _submit(),
                                ),
                              ],
                              if (errorText != null) ...[
                                const SizedBox(height: 12),
                                Text(
                                  errorText,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: AppPalette.crimson,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 18),
                              SizedBox(
                                height: 40,
                                child: FilledButton(
                                  key: const Key('lock_submit_button'),
                                  onPressed: ctrl.busy ? null : _submit,
                                  child: ctrl.busy
                                      ? const SizedBox(
                                          height: 16,
                                          width: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white,
                                          ),
                                        )
                                      : Text(
                                          isSetup ? l10n.lockSubmitSetup : l10n.lockSubmitUnlock,
                                        ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          l10n.lockSecurityNote,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 12, color: AppPalette.muted),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final class _LanguageMenuButton extends StatelessWidget {
  final AppController controller;

  const _LanguageMenuButton({required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final currentLabel = switch (controller.language) {
      AppLanguage.system => l10n.langSystem,
      AppLanguage.zh => l10n.langZh,
      AppLanguage.en => l10n.langEn,
    };

    return PopupMenuButton<AppLanguage>(
      key: const Key('lock_language_button'),
      tooltip: l10n.settingsLanguageLabel,
      initialValue: controller.language,
      onSelected: controller.setLanguage,
      itemBuilder: (_) => [
        PopupMenuItem(value: AppLanguage.system, child: Text(l10n.langSystem)),
        PopupMenuItem(value: AppLanguage.zh, child: Text(l10n.langZh)),
        PopupMenuItem(value: AppLanguage.en, child: Text(l10n.langEn)),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.translate, size: 15, color: AppPalette.muted),
            const SizedBox(width: 6),
            Text(
              currentLabel,
              style: const TextStyle(fontSize: 12.5, color: AppPalette.muted),
            ),
          ],
        ),
      ),
    );
  }
}
