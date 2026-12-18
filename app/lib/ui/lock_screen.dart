import 'package:flutter/material.dart';

import '../state/app_controller.dart';
import 'design_tokens.dart';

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
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 32),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 400),
                        child: _buildForm(context),
                      ),
                    ),
                  ),
                ),
              ],
            )
          : SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _CompactNameplateBar(),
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
    final ctrl = widget.controller;
    final isSetup = ctrl.needsSetup;
    final errorText = _localValidationError ?? ctrl.errorMessage;
    final theme = Theme.of(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            StatusPill(
              label: isSetup ? '首次初始化' : '管理界面已锁定',
              foreground: isSetup ? AppPalette.cobalt : AppPalette.amber,
              background: isSetup ? AppPalette.cobaltSoft : AppPalette.amberSoft,
              showDot: true,
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          isSetup ? '设置本机密码' : '解锁 ItemSync',
          style: theme.textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        Text(
          isSetup ? '首次启动请设置本机管理密码' : '输入本机管理密码以解锁同步控制台',
          style: theme.textTheme.bodyMedium?.copyWith(color: AppPalette.muted),
        ),
        const SizedBox(height: 24),
        TextField(
          key: const Key('lock_password_field'),
          controller: _passwordController,
          obscureText: _obscurePassword,
          autofocus: true,
          decoration: InputDecoration(
            labelText: isSetup ? '本机管理密码' : '本机密码',
            suffixIcon: IconButton(
              tooltip: _obscurePassword ? '显示密码' : '隐藏密码',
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
            decoration: const InputDecoration(
              labelText: '确认本机密码',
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
                : Text(isSetup ? '保存密码并进入' : '解锁控制台'),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          '本机密码仅保护管理界面操作，不中断后台已建立的局域网同步，也不会加密同步目录中的原始文件。',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

final class _NodeNameplatePanel extends StatelessWidget {
  const _NodeNameplatePanel();

  @override
  Widget build(BuildContext context) => Container(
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
                const Text(
                  'ItemSync',
                  style: TextStyle(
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
            const Text(
              '无中心局域网双向同步',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w600,
                color: AppPalette.railInk,
                height: 1.3,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              '文件直接在你的 Windows 与 Android 设备之间流动，不经过第三方云端，每次变更保留可追溯的内容寻址快照。',
              style: TextStyle(
                fontSize: 14,
                color: AppPalette.railMuted,
                height: 1.6,
              ),
            ),
            const SizedBox(height: 28),
            const _SpecBullet(
              icon: Icons.verified_user_outlined,
              title: '成对互信与指纹固定',
              detail: '同组可见不等于自动同步，须由两端分别确认信任',
            ),
            const SizedBox(height: 14),
            const _SpecBullet(
              icon: Icons.history,
              title: '文件级 CAS 版本历史',
              detail: '冲突自动保留副本，误覆盖可随时恢复历史快照',
            ),
            const Spacer(),
            Text(
              'LOCAL-FIRST PEER WORKBENCH',
              style: AppTypography.mono(size: 11, color: AppPalette.railMuted),
            ),
          ],
        ),
      );
}

final class _CompactNameplateBar extends StatelessWidget {
  const _CompactNameplateBar();

  @override
  Widget build(BuildContext context) => Container(
        color: AppPalette.rail,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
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
            const Text(
              'ItemSync',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: AppPalette.railInk,
              ),
            ),
            const Spacer(),
            Text(
              '局域网双向同步',
              style: AppTypography.mono(size: 11.5, color: AppPalette.railMuted),
            ),
          ],
        ),
      );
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

    // 轻量定位十字基准线
    final midY = size.height * 0.5;
    canvas.drawLine(Offset(0, midY), Offset(size.width, midY), gridPaint);

    final leftCenter = Offset(size.width * 0.16, midY);
    final rightCenter = Offset(size.width * 0.84, midY);
    final bridgeCenter = Offset(size.width * 0.5, midY);

    // 双向传输轨道（上行/下行分离细线）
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

    // 节点外框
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

    // 中央互信校验菱形印记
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
