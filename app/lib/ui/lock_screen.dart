import 'package:flutter/material.dart';

import '../l10n/generated/app_localizations.dart';
import '../state/app_controller.dart';
import '../state/locale_preference.dart';
import 'design_tokens.dart';

enum _LocalLockError { empty, mismatch }

/// 本机密码初始化与解锁界面：
/// 宽屏采用左侧深石板节点铭牌 + 右侧清晰解锁表单的不对称双栏；窄屏收拢为紧凑顶栏 + 表单。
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
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 780;

    return Scaffold(
      backgroundColor: AppPalette.canvas,
      body: isWide
          ? Row(
              children: [
                const Expanded(flex: 5, child: _NodeNameplatePanel()),
                Expanded(
                  flex: 6,
                  child: Column(
                    children: [
                      Align(
                        alignment: Alignment.topRight,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 20, 0),
                          child: _LanguageMenuButton(controller: widget.controller),
                        ),
                      ),
                      Expanded(
                        child: Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 20),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 400),
                              child: _buildForm(context),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            )
          : SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _CompactNameplateBar(controller: widget.controller),
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: BenchSurface(
                            padding: const EdgeInsets.all(24),
                            child: _buildForm(context),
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

  Widget _buildForm(BuildContext context) {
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
    final theme = Theme.of(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            StatusPill(
              label: isSetup ? l10n.lockBadgeSetup : l10n.lockBadgeLocked,
              foreground: isSetup ? AppPalette.cobalt : AppPalette.amber,
              background: isSetup ? AppPalette.cobaltSoft : AppPalette.amberSoft,
              showDot: true,
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          isSetup ? l10n.lockHeadingSetup : l10n.lockHeadingUnlock,
          style: theme.textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        Text(
          isSetup ? l10n.lockSubtitleSetup : l10n.lockSubtitleUnlock,
          style: theme.textTheme.bodyMedium?.copyWith(color: AppPalette.muted),
        ),
        const SizedBox(height: 24),
        TextField(
          key: const Key('lock_password_field'),
          controller: _passwordController,
          obscureText: _obscurePassword,
          autofocus: true,
          decoration: InputDecoration(
            labelText: isSetup ? l10n.lockFieldSetupLabel : l10n.lockFieldUnlockLabel,
            suffixIcon: IconButton(
              tooltip: _obscurePassword
                  ? l10n.lockShowPasswordTooltip
                  : l10n.lockHidePasswordTooltip,
              onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
              icon: Icon(
                _obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                size: 19,
                color: AppPalette.muted,
              ),
            ),
          ),
          onSubmitted: (_) => isSetup ? null : _submit(),
        ),
        if (isSetup) ...[
          const SizedBox(height: 14),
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
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppPalette.crimsonSoft,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: AppPalette.crimson.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                const Icon(Icons.error_outline, size: 17, color: AppPalette.crimson),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    errorText,
                    style: const TextStyle(fontSize: 13, color: AppPalette.crimson),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 22),
        SizedBox(
          height: 44,
          child: FilledButton(
            key: const Key('lock_submit_button'),
            onPressed: ctrl.busy ? null : _submit,
            child: ctrl.busy
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : Text(isSetup ? l10n.lockSubmitSetup : l10n.lockSubmitUnlock),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          l10n.lockSecurityNote,
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

final class _LanguageMenuButton extends StatelessWidget {
  final AppController controller;
  final bool dark;

  const _LanguageMenuButton({required this.controller, this.dark = false});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final currentLabel = switch (controller.language) {
      AppLanguage.system => l10n.langSystem,
      AppLanguage.zh => l10n.langZh,
      AppLanguage.en => l10n.langEn,
    };
    final fg = dark ? AppPalette.railInk : AppPalette.muted;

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
            Icon(Icons.translate, size: 16, color: fg),
            const SizedBox(width: 6),
            Text(
              currentLabel,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: fg),
            ),
          ],
        ),
      ),
    );
  }
}

final class _NodeNameplatePanel extends StatelessWidget {
  const _NodeNameplatePanel();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Container(
      color: AppPalette.rail,
      padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 36),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: AppPalette.cobalt,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(Icons.sync_alt, size: 18, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Text(
                l10n.appTitle,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w600,
                  color: AppPalette.railInk,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
          const Spacer(),
          const SizedBox(
            height: 136,
            width: double.infinity,
            child: CustomPaint(painter: _LanTopologyPainter()),
          ),
          const SizedBox(height: 28),
          Text(
            l10n.brandHeroTitle,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w600,
              color: AppPalette.railInk,
              height: 1.3,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            l10n.brandHeroDescription,
            style: const TextStyle(
              fontSize: 14,
              color: AppPalette.railMuted,
              height: 1.6,
            ),
          ),
          const SizedBox(height: 28),
          _SpecBullet(
            icon: Icons.verified_user_outlined,
            title: l10n.brandSpecTrustTitle,
            detail: l10n.brandSpecTrustDetail,
          ),
          const SizedBox(height: 14),
          _SpecBullet(
            icon: Icons.history,
            title: l10n.brandSpecHistoryTitle,
            detail: l10n.brandSpecHistoryDetail,
          ),
          const Spacer(),
          Text(
            l10n.brandTagline,
            style: AppTypography.mono(size: 11, color: AppPalette.railMuted),
          ),
        ],
      ),
    );
  }
}

final class _CompactNameplateBar extends StatelessWidget {
  final AppController controller;

  const _CompactNameplateBar({required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Container(
      color: AppPalette.rail,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: AppPalette.cobalt,
              borderRadius: BorderRadius.circular(5),
            ),
            child: const Icon(Icons.sync_alt, size: 16, color: Colors.white),
          ),
          const SizedBox(width: 10),
          Text(
            l10n.appTitle,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: AppPalette.railInk,
            ),
          ),
          const Spacer(),
          _LanguageMenuButton(controller: controller, dark: true),
        ],
      ),
    );
  }
}

final class _SpecBullet extends StatelessWidget {
  final IconData icon;
  final String title;
  final String detail;

  const _SpecBullet({
    required this.icon,
    required this.title,
    required this.detail,
  });

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 17, color: const Color(0xFF6BB2DF)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppPalette.railInk,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: const TextStyle(fontSize: 12.5, color: AppPalette.railMuted, height: 1.4),
                ),
              ],
            ),
          ),
        ],
      );
}

/// 静态几何拓扑图：以极简仪器制图语言表达双节点局域网直连与互信校验桥。
final class _LanTopologyPainter extends CustomPainter {
  const _LanTopologyPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = AppPalette.railBorder.withValues(alpha: 0.7)
      ..strokeWidth = 1;

    final midY = size.height * 0.5;
    canvas.drawLine(Offset(0, midY), Offset(size.width, midY), gridPaint);

    final leftCenter = Offset(size.width * 0.16, midY);
    final rightCenter = Offset(size.width * 0.84, midY);
    final bridgeCenter = Offset(size.width * 0.5, midY);

    final trackPaint = Paint()
      ..color = const Color(0xFF4D94C4)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;
    canvas.drawLine(
      Offset(leftCenter.dx + 28, midY - 12),
      Offset(rightCenter.dx - 28, midY - 12),
      trackPaint,
    );
    canvas.drawLine(
      Offset(leftCenter.dx + 28, midY + 12),
      Offset(rightCenter.dx - 28, midY + 12),
      trackPaint..color = const Color(0xFF39A67A),
    );

    final nodeFill = Paint()..color = AppPalette.railActive;
    final nodeStroke = Paint()
      ..color = const Color(0xFF6BB2DF)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    for (final center in [leftCenter, rightCenter]) {
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: center, width: 52, height: 52),
        const Radius.circular(8),
      );
      canvas.drawRRect(rect, nodeFill);
      canvas.drawRRect(rect, nodeStroke);
      canvas.drawCircle(center, 5, Paint()..color = const Color(0xFF6BB2DF));
    }

    final diamond = Path()
      ..moveTo(bridgeCenter.dx, bridgeCenter.dy - 16)
      ..lineTo(bridgeCenter.dx + 16, bridgeCenter.dy)
      ..lineTo(bridgeCenter.dx, bridgeCenter.dy + 16)
      ..lineTo(bridgeCenter.dx - 16, bridgeCenter.dy)
      ..close();
    canvas.drawPath(diamond, Paint()..color = AppPalette.rail);
    canvas.drawPath(
      diamond,
      Paint()
        ..color = const Color(0xFF39A67A)
        ..strokeWidth = 1.6
        ..style = PaintingStyle.stroke,
    );
    canvas.drawCircle(bridgeCenter, 3.5, Paint()..color = const Color(0xFF39A67A));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
