import 'dart:io';

import 'package:flutter/material.dart';

/// ItemSync 极简双层工具台视觉变量。
///
/// 通过克制的明度层级区分「同步组外（本机）」与「同步组内（当前组）」，
/// 避免厚重深色后台栏与重复投影卡片：
/// - 组外/锁屏底面：[rail]（浅冷灰 `#EDF0F3`）
/// - 组内主工作面：[canvas]（纯白 `#FFFFFF`）
/// - 次级微嵌面：[subtle]（极浅灰 `#F5F7F9`）
abstract final class AppPalette {
  /// 组外导航栏与锁屏画布底色
  static const Color rail = Color(0xFFEDF0F3);
  static const Color railHover = Color(0xFFE3E8ED);
  static const Color railActive = Color(0xFFFFFFFF);

  /// 组内工作区主底面与微嵌面
  static const Color canvas = Color(0xFFFFFFFF);
  static const Color subtle = Color(0xFFF5F7F9);

  /// 高对比正文墨色与结构细线
  static const Color ink = Color(0xFF182026);
  static const Color muted = Color(0xFF5C6B77);
  static const Color line = Color(0xFFDCE2E8);
  static const Color lineStrong = Color(0xFFBEC8D2);

  /// 克制的单一强调色：深青灰（仅用于主动作与当前激活指示）
  static const Color accent = Color(0xFF1F6478);
  static const Color accentDark = Color(0xFF164A59);
  static const Color accentSoft = Color(0xFFE8F2F5);

  /// 三态语义色（仅承载真实同步/信任状态，不作装饰）
  static const Color signal = Color(0xFF1E7553);
  static const Color signalSoft = Color(0xFFE9F4EF);
  static const Color amber = Color(0xFF9A5B13);
  static const Color amberSoft = Color(0xFFFBF2E6);
  static const Color crimson = Color(0xFFB43434);
  static const Color crimsonSoft = Color(0xFFFBECEC);
}

/// 等宽字体与表格数字辅助样式：用于 8 位组 ID、路径、端口、字节数与指纹。
abstract final class AppTypography {
  static String get monoFamily => Platform.isWindows ? 'Cascadia Mono' : 'monospace';

  static List<String> get monoFallback => const ['Consolas', 'Courier New', 'monospace'];

  static TextStyle mono({
    double size = 12.5,
    FontWeight weight = FontWeight.w400,
    Color color = AppPalette.ink,
    double? height,
  }) =>
      TextStyle(
        fontFamily: monoFamily,
        fontFamilyFallback: monoFallback,
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: height,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
}

ThemeData buildItemSyncTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppPalette.accent,
    brightness: Brightness.light,
  ).copyWith(
    primary: AppPalette.accent,
    onPrimary: Colors.white,
    primaryContainer: AppPalette.accentSoft,
    onPrimaryContainer: AppPalette.accentDark,
    secondary: AppPalette.muted,
    onSecondary: Colors.white,
    secondaryContainer: AppPalette.subtle,
    onSecondaryContainer: AppPalette.ink,
    tertiary: AppPalette.amber,
    tertiaryContainer: AppPalette.amberSoft,
    error: AppPalette.crimson,
    errorContainer: AppPalette.crimsonSoft,
    surface: AppPalette.canvas,
    onSurface: AppPalette.ink,
    onSurfaceVariant: AppPalette.muted,
    outline: AppPalette.lineStrong,
    outlineVariant: AppPalette.line,
  );

  final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(6));

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppPalette.canvas,
    dividerColor: AppPalette.line,
    dividerTheme: const DividerThemeData(color: AppPalette.line, thickness: 1, space: 1),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppPalette.canvas,
      foregroundColor: AppPalette.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: AppPalette.ink,
      ),
    ),
    cardTheme: CardThemeData(
      color: AppPalette.canvas,
      elevation: 0,
      margin: EdgeInsets.zero,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: AppPalette.line),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppPalette.canvas,
      surfaceTintColor: Colors.transparent,
      elevation: 3,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: AppPalette.line),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: AppPalette.canvas,
      surfaceTintColor: Colors.transparent,
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: AppPalette.line),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppPalette.accent,
        foregroundColor: Colors.white,
        shape: buttonShape,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppPalette.ink,
        side: const BorderSide(color: AppPalette.lineStrong),
        shape: buttonShape,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppPalette.accent,
        shape: buttonShape,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppPalette.canvas,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: const BorderSide(color: AppPalette.lineStrong),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: const BorderSide(color: AppPalette.lineStrong),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: const BorderSide(color: AppPalette.accent, width: 1.6),
      ),
      labelStyle: const TextStyle(color: AppPalette.muted, fontSize: 13),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return Colors.white;
        return AppPalette.muted;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return AppPalette.signal;
        return AppPalette.subtle;
      }),
      trackOutlineColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return AppPalette.signal;
        return AppPalette.lineStrong;
      }),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppPalette.canvas,
      surfaceTintColor: Colors.transparent,
      indicatorColor: AppPalette.accentSoft,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 11.5,
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
          color: states.contains(WidgetState.selected) ? AppPalette.accentDark : AppPalette.muted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 20,
          color: states.contains(WidgetState.selected) ? AppPalette.accent : AppPalette.muted,
        ),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        side: WidgetStateProperty.all(const BorderSide(color: AppPalette.lineStrong)),
        shape: WidgetStateProperty.all(buttonShape),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return AppPalette.accentSoft;
          return AppPalette.canvas;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return AppPalette.accentDark;
          return AppPalette.ink;
        }),
      ),
    ),
    textTheme: const TextTheme(
      headlineSmall: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        color: AppPalette.ink,
        letterSpacing: -0.2,
        height: 1.3,
      ),
      titleLarge: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: AppPalette.ink,
        letterSpacing: -0.15,
      ),
      titleMedium: TextStyle(
        fontSize: 14.5,
        fontWeight: FontWeight.w600,
        color: AppPalette.ink,
      ),
      bodyMedium: TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w400,
        color: AppPalette.ink,
        height: 1.5,
      ),
      bodySmall: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w400,
        color: AppPalette.muted,
        height: 1.45,
      ),
    ),
  );
}

/// 精简状态标签：仅承载真实运行或信任状态。
final class StatusPill extends StatelessWidget {
  final String label;
  final Color foreground;
  final Color background;
  final bool showDot;

  const StatusPill({
    super.key,
    required this.label,
    required this.foreground,
    required this.background,
    this.showDot = false,
  });

  const StatusPill.signal(this.label, {super.key, this.showDot = true})
      : foreground = AppPalette.signal,
        background = AppPalette.signalSoft;

  const StatusPill.amber(this.label, {super.key, this.showDot = false})
      : foreground = AppPalette.amber,
        background = AppPalette.amberSoft;

  const StatusPill.crimson(this.label, {super.key, this.showDot = false})
      : foreground = AppPalette.crimson,
        background = AppPalette.crimsonSoft;

  const StatusPill.neutral(this.label, {super.key, this.showDot = false})
      : foreground = AppPalette.muted,
        background = AppPalette.subtle;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showDot) ...[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: foreground, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: foreground,
                height: 1.2,
              ),
            ),
          ],
        ),
      );
}

/// 等宽标识符标签（如 8 位同步组 ID）。
final class MonoTag extends StatelessWidget {
  final String text;

  const MonoTag(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: AppPalette.subtle,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: AppPalette.line),
        ),
        child: Text(
          text,
          style: AppTypography.mono(size: 12, color: AppPalette.muted, weight: FontWeight.w500),
        ),
      );
}

/// 行内轻量反馈条：贴合工作区顶沿，操作完成或报错时提示，可手动关闭。
final class InlineFeedbackBar extends StatelessWidget {
  final String message;
  final bool isError;
  final String closeLabel;
  final VoidCallback onClose;

  const InlineFeedbackBar({
    super.key,
    required this.message,
    required this.isError,
    required this.closeLabel,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final fg = isError ? AppPalette.crimson : AppPalette.signal;
    final bg = isError ? AppPalette.crimsonSoft : AppPalette.signalSoft;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      decoration: BoxDecoration(
        color: bg,
        border: Border(bottom: BorderSide(color: fg.withValues(alpha: 0.2))),
      ),
      child: Row(
        children: [
          Icon(
            isError ? Icons.error_outline : Icons.check_circle_outline,
            size: 16,
            color: fg,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 13, color: fg, fontWeight: FontWeight.w500),
            ),
          ),
          TextButton(
            onPressed: onClose,
            style: TextButton.styleFrom(
              foregroundColor: fg,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(closeLabel),
          ),
        ],
      ),
    );
  }
}

/// 轻边框区块容器：仅在需要清晰分组边界时使用（如表格或双栏列表）。
final class HairlineBox extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const HairlineBox({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: AppPalette.canvas,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppPalette.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: padding, child: child),
      );
}
