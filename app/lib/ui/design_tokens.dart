import 'dart:io';

import 'package:flutter/material.dart';

/// ItemSync 精密局域网工作台视觉变量（严格控制在核心语义色内，无渐变与堆叠阴影）。
abstract final class AppPalette {
  /// 深石板锚定侧栏与节点铭牌底色
  static const Color rail = Color(0xFF14212B);
  static const Color railHover = Color(0xFF1E2F3D);
  static const Color railActive = Color(0xFF233849);
  static const Color railBorder = Color(0xFF263847);
  static const Color railInk = Color(0xFFEAF0F5);
  static const Color railMuted = Color(0xFF93A5B5);

  /// 冷调雾灰工作台底面与纯白主操作面
  static const Color canvas = Color(0xFFF2F5F7);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceSubtle = Color(0xFFF7F9FB);

  /// 高对比正文墨色与结构细线
  static const Color ink = Color(0xFF131C24);
  static const Color muted = Color(0xFF526270);
  static const Color border = Color(0xFFD6DFE6);
  static const Color borderStrong = Color(0xFFB5C4D0);

  /// 精密钴蓝主操作色（仅用于主动作与当前激活指示）
  static const Color cobalt = Color(0xFF1B5E8A);
  static const Color cobaltDark = Color(0xFF144769);
  static const Color cobaltSoft = Color(0xFFE6F0F7);

  /// 三态语义色：信号绿（在线/互信）、琥珀（单向/注意）、绛红（冲突/危险）
  static const Color signal = Color(0xFF1E7A56);
  static const Color signalSoft = Color(0xFFE6F4EE);
  static const Color amber = Color(0xFFB4690E);
  static const Color amberSoft = Color(0xFFFCF3E6);
  static const Color crimson = Color(0xFFB83232);
  static const Color crimsonSoft = Color(0xFFFCECEC);
}

/// 等宽字体与表格数字辅助样式，确保组 ID、端口、路径、时间戳与指纹纵向整齐可核对。
abstract final class AppTypography {
  static String get monoFamily => Platform.isWindows ? 'Cascadia Mono' : 'monospace';

  static List<String> get monoFallback => const ['Consolas', 'Courier New', 'monospace'];

  static TextStyle mono({
    double size = 12.5,
    FontWeight weight = FontWeight.w500,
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
    seedColor: AppPalette.cobalt,
    brightness: Brightness.light,
  ).copyWith(
    primary: AppPalette.cobalt,
    onPrimary: Colors.white,
    primaryContainer: AppPalette.cobaltSoft,
    onPrimaryContainer: AppPalette.cobaltDark,
    secondary: AppPalette.rail,
    onSecondary: AppPalette.railInk,
    secondaryContainer: AppPalette.surfaceSubtle,
    onSecondaryContainer: AppPalette.ink,
    tertiary: AppPalette.amber,
    tertiaryContainer: AppPalette.amberSoft,
    error: AppPalette.crimson,
    errorContainer: AppPalette.crimsonSoft,
    surface: AppPalette.surface,
    onSurface: AppPalette.ink,
    onSurfaceVariant: AppPalette.muted,
    outline: AppPalette.borderStrong,
    outlineVariant: AppPalette.border,
  );

  final borderShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(6));

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppPalette.canvas,
    dividerColor: AppPalette.border,
    dividerTheme: const DividerThemeData(color: AppPalette.border, thickness: 1, space: 1),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppPalette.surface,
      foregroundColor: AppPalette.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: AppPalette.ink,
        letterSpacing: -0.1,
      ),
    ),
    cardTheme: CardThemeData(
      color: AppPalette.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: AppPalette.border),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppPalette.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: AppPalette.border),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppPalette.cobalt,
        foregroundColor: Colors.white,
        shape: borderShape,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppPalette.ink,
        side: const BorderSide(color: AppPalette.borderStrong),
        shape: borderShape,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppPalette.cobalt,
        shape: borderShape,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppPalette.surface,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: const BorderSide(color: AppPalette.borderStrong),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: const BorderSide(color: AppPalette.borderStrong),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: const BorderSide(color: AppPalette.cobalt, width: 1.8),
      ),
      labelStyle: const TextStyle(color: AppPalette.muted, fontSize: 13.5),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return Colors.white;
        return AppPalette.muted;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return AppPalette.signal;
        return AppPalette.surfaceSubtle;
      }),
      trackOutlineColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return AppPalette.signal;
        return AppPalette.borderStrong;
      }),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppPalette.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: AppPalette.cobaltSoft,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 12,
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
          color: states.contains(WidgetState.selected) ? AppPalette.cobaltDark : AppPalette.muted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 20,
          color: states.contains(WidgetState.selected) ? AppPalette.cobalt : AppPalette.muted,
        ),
      ),
    ),
    textTheme: const TextTheme(
      headlineSmall: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w600,
        color: AppPalette.ink,
        letterSpacing: -0.3,
        height: 1.25,
      ),
      titleLarge: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: AppPalette.ink,
        letterSpacing: -0.2,
      ),
      titleMedium: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: AppPalette.ink,
      ),
      bodyMedium: TextStyle(
        fontSize: 14,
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

/// 精简状态胶囊：明确承载语义色，不滥用装饰。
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
        background = AppPalette.surfaceSubtle;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: foreground.withValues(alpha: 0.22)),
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
                fontWeight: FontWeight.w600,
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
  final bool dark;

  const MonoTag(this.text, {super.key, this.dark = false});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: dark ? AppPalette.railActive : AppPalette.surfaceSubtle,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: dark ? AppPalette.railBorder : AppPalette.border),
        ),
        child: Text(
          text,
          style: AppTypography.mono(
            size: 12,
            color: dark ? AppPalette.railInk : AppPalette.ink,
          ),
        ),
      );
}

/// 结构化工作面容器：用 1px 清晰边框与纯白底面界定信息区，避免千篇一律的投影卡片。
final class BenchSurface extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? topAccent;

  const BenchSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.topAccent,
  });

  @override
  Widget build(BuildContext context) {
    final content = Padding(padding: padding, child: child);
    return Container(
      decoration: BoxDecoration(
        color: AppPalette.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppPalette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: topAccent == null
          ? content
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(height: 3, color: topAccent),
                content,
              ],
            ),
    );
  }
}

/// 行内反馈条：取代笨重的全宽 MaterialBanner，保持工作区垂直节奏紧凑。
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
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        border: Border(
          bottom: BorderSide(color: fg.withValues(alpha: 0.25)),
        ),
      ),
      child: Row(
        children: [
          Icon(
            isError ? Icons.error_outline : Icons.check_circle_outline,
            size: 18,
            color: fg,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 13.5, color: fg, fontWeight: FontWeight.w500),
            ),
          ),
          TextButton(
            onPressed: onClose,
            style: TextButton.styleFrom(
              foregroundColor: fg,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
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
