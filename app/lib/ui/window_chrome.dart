import 'package:flutter/material.dart';

import '../l10n/generated/app_localizations.dart';
import '../platform/desktop_window_bridge.dart';
import 'design_tokens.dart';

/// 窗口拖动热区：包裹顶栏空白或标题区域，拖动移动窗口、双击切换最大化/还原。
final class WindowDragArea extends StatelessWidget {
  final Widget child;

  const WindowDragArea({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    if (!DesktopWindowBridge.isSupported) return child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: (_) => DesktopWindowBridge.startDrag(),
      onDoubleTap: DesktopWindowBridge.toggleMaximize,
      child: child,
    );
  }
}

/// Windows 一体化标题栏右侧控制按钮（最小化 / 最大化或还原 / 关闭）。
/// 仅在 Windows 桌面端渲染，Android 端返回零占位组件。
final class WindowCaptionButtons extends StatelessWidget {
  final double height;

  const WindowCaptionButtons({super.key, this.height = 36});

  @override
  Widget build(BuildContext context) {
    if (!DesktopWindowBridge.isSupported) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;

    return ValueListenableBuilder<bool>(
      valueListenable: DesktopWindowBridge.isMaximized,
      builder: (context, maximized, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _CaptionButton(
            key: const Key('window_minimize_button'),
            tooltip: l10n.windowMinimize,
            height: height,
            onPressed: DesktopWindowBridge.minimize,
            icon: Icons.remove,
          ),
          _CaptionButton(
            key: const Key('window_maximize_button'),
            tooltip: maximized ? l10n.windowRestore : l10n.windowMaximize,
            height: height,
            onPressed: DesktopWindowBridge.toggleMaximize,
            icon: maximized ? Icons.filter_none : Icons.crop_square,
            iconSize: maximized ? 13 : 14,
          ),
          _CaptionButton(
            key: const Key('window_close_button'),
            tooltip: l10n.actionClose,
            height: height,
            isClose: true,
            onPressed: DesktopWindowBridge.close,
            icon: Icons.close,
            iconSize: 16,
          ),
        ],
      ),
    );
  }
}

final class _CaptionButton extends StatefulWidget {
  final String tooltip;
  final double height;
  final IconData icon;
  final double iconSize;
  final bool isClose;
  final VoidCallback onPressed;

  const _CaptionButton({
    super.key,
    required this.tooltip,
    required this.height,
    required this.icon,
    this.iconSize = 15,
    this.isClose = false,
    required this.onPressed,
  });

  @override
  State<_CaptionButton> createState() => _CaptionButtonState();
}

final class _CaptionButtonState extends State<_CaptionButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bg = _hovered
        ? (widget.isClose ? const Color(0xFFC42B1C) : AppPalette.railHover)
        : Colors.transparent;
    final fg = _hovered && widget.isClose ? Colors.white : AppPalette.ink;

    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: Container(
            width: 44,
            height: widget.height,
            color: bg,
            alignment: Alignment.center,
            child: Icon(widget.icon, size: widget.iconSize, color: fg),
          ),
        ),
      ),
    );
  }
}
