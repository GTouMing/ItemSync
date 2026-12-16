import '../domain/identities.dart';

/// 跨平台路径编码：将逻辑路径安全映射到 Windows 文件系统段名，并支持可逆解码。
abstract final class PathCodec {
  static const String _illegal = '<>:"|?*';
  static const Set<String> _reserved = {
    'CON', 'PRN', 'AUX', 'NUL',
    'COM1', 'COM2', 'COM3', 'COM4', 'COM5', 'COM6', 'COM7', 'COM8', 'COM9',
    'LPT1', 'LPT2', 'LPT3', 'LPT4', 'LPT5', 'LPT6', 'LPT7', 'LPT8', 'LPT9',
  };

  static List<String> encodeWindowsSegments(LogicalPath path) =>
      List.unmodifiable(path.segments.map(encodeWindowsSegment));

  static LogicalPath decodeWindowsSegments(List<String> segments) {
    if (segments.isEmpty) {
      throw ArgumentError('segments must not be empty');
    }
    return LogicalPath(segments.map(decodeWindowsSegment).join('/'));
  }

  static String encodeWindowsSegment(String segment) {
    if (segment.isEmpty) {
      throw ArgumentError('segment must not be empty');
    }
    if (segment.contains('/') || segment.contains(r'\')) {
      throw ArgumentError('segment must not contain path separators: $segment');
    }

    var trailingStart = segment.length;
    while (trailingStart > 0 && _isTrailingTrimmable(segment.codeUnitAt(trailingStart - 1))) {
      trailingStart--;
    }

    final dot = segment.indexOf('.');
    final base = dot < 0 ? segment : segment.substring(0, dot);
    final isReserved = _reserved.contains(base.toUpperCase());

    final out = StringBuffer();
    for (var i = 0; i < segment.length; i++) {
      final code = segment.codeUnitAt(i);
      final force = (isReserved && i < base.length) || i >= trailingStart;
      if (force || _needsEscape(code)) {
        out.write('%');
        out.write(code.toRadixString(16).toUpperCase().padLeft(2, '0'));
      } else {
        out.writeCharCode(code);
      }
    }
    return out.toString();
  }

  static String decodeWindowsSegment(String encoded) {
    if (encoded.isEmpty) {
      throw ArgumentError('encoded segment must not be empty');
    }
    final out = StringBuffer();
    for (var i = 0; i < encoded.length; i++) {
      final ch = encoded[i];
      if (ch != '%') {
        out.write(ch);
        continue;
      }
      if (i + 2 >= encoded.length) {
        throw ArgumentError('truncated escape in segment: $encoded');
      }
      final hex = encoded.substring(i + 1, i + 3);
      final value = int.tryParse(hex, radix: 16);
      if (value == null || !RegExp(r'^[0-9A-Fa-f]{2}$').hasMatch(hex)) {
        throw ArgumentError('invalid escape in segment: $encoded');
      }
      if (value == 0x2F || value == 0x5C || value == 0x00) {
        throw ArgumentError('encoded segment escapes a forbidden character: $encoded');
      }
      out.writeCharCode(value);
      i += 2;
    }
    return out.toString();
  }

  static String windowsCaseFoldKey(LogicalPath path) =>
      path.segments.map((s) => s.toLowerCase()).join('/');

  static bool _isTrailingTrimmable(int code) => code == 0x20 || code == 0x2E;

  static bool _needsEscape(int code) =>
      code == 0x25 || code < 0x20 || _illegal.contains(String.fromCharCode(code));
}
