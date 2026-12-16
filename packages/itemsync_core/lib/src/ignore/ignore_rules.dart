import '../domain/identities.dart';

/// `.isignore` 忽略规则解析与匹配（ADR-0019）。
final class IgnoreRules {
  static const String fileName = '.isignore';
  static final IgnoreRules empty = IgnoreRules._(const []);

  final List<_Rule> _rules;

  IgnoreRules._(this._rules);

  factory IgnoreRules.parse(List<String> lines) {
    final parsed = <_Rule>[];
    for (final line in lines) {
      final rule = _Rule.parse(line);
      if (rule != null) parsed.add(rule);
    }
    return parsed.isEmpty ? empty : IgnoreRules._(List.unmodifiable(parsed));
  }

  bool get isEmpty => _rules.isEmpty;

  bool isIgnored(LogicalPath path, {required bool isDirectory}) {
    if (path.value == fileName) return false;
    var ignored = false;
    for (final rule in _rules) {
      if (rule.matches(path, isDirectory)) {
        ignored = !rule.negated;
      }
    }
    return ignored;
  }
}

final class _Rule {
  final RegExp pattern;
  final bool negated;
  final bool directoryOnly;
  final bool anchored;

  const _Rule(
    this.pattern, {
    required this.negated,
    required this.directoryOnly,
    required this.anchored,
  });

  static _Rule? parse(String rawLine) {
    var line = _stripUnescapedTrailingSpaces(rawLine);
    if (line.isEmpty || line.startsWith('#')) return null;

    var negated = false;
    if (line.startsWith(r'\!') || line.startsWith(r'\#')) {
      line = line.substring(1);
    } else if (line.startsWith('!')) {
      negated = true;
      line = line.substring(1);
      if (line.isEmpty) return null;
    }

    final directoryOnly = line.endsWith('/') && !line.endsWith(r'\/');
    if (directoryOnly) {
      line = line.substring(0, line.length - 1);
    }

    var anchored = false;
    if (line.startsWith('/')) {
      anchored = true;
      line = line.substring(1);
    } else if (line.contains('/')) {
      anchored = true;
    }

    if (line.isEmpty) return null;
    return _Rule(
      RegExp(_toRegex(line)),
      negated: negated,
      directoryOnly: directoryOnly,
      anchored: anchored,
    );
  }

  bool matches(LogicalPath path, bool isDirectory) {
    final segments = path.segments;
    if (!anchored) {
      final limit = directoryOnly && !isDirectory ? segments.length - 1 : segments.length;
      for (var i = 0; i < limit; i++) {
        if (pattern.hasMatch(segments[i])) return true;
      }
      return false;
    }

    if ((!directoryOnly || isDirectory) && pattern.hasMatch(path.value)) {
      return true;
    }
    final ancestor = StringBuffer();
    for (var i = 0; i < segments.length - 1; i++) {
      if (i > 0) ancestor.write('/');
      ancestor.write(segments[i]);
      if (pattern.hasMatch(ancestor.toString())) return true;
    }
    return false;
  }

  static String _stripUnescapedTrailingSpaces(String line) {
    var end = line.length;
    while (end > 0 && line[end - 1] == ' ') {
      var backslashes = 0;
      var i = end - 2;
      while (i >= 0 && line[i] == r'\') {
        backslashes++;
        i--;
      }
      if (backslashes.isOdd) break;
      end--;
    }
    return line.substring(0, end);
  }

  static String _toRegex(String glob) {
    final out = StringBuffer('^');
    for (var i = 0; i < glob.length; i++) {
      final ch = glob[i];
      switch (ch) {
        case r'\':
          if (i + 1 < glob.length) {
            out.write(RegExp.escape(glob[++i]));
          } else {
            out.write(RegExp.escape(r'\'));
          }
        case '*':
          if (i + 1 < glob.length && glob[i + 1] == '*') {
            final followedBySlash = i + 2 < glob.length && glob[i + 2] == '/';
            if (followedBySlash) {
              out.write('(?:.*/)?');
              i += 2;
            } else {
              out.write('.*');
              i += 1;
            }
          } else {
            out.write('[^/]*');
          }
        case '?':
          out.write('[^/]');
        case '[':
          final end = _findClassEnd(glob, i);
          if (end < 0) {
            out.write(RegExp.escape('['));
          } else {
            out.write(_convertClass(glob.substring(i + 1, end)));
            i = end;
          }
        default:
          out.write(RegExp.escape(ch));
      }
    }
    out.write(r'$');
    return out.toString();
  }

  static int _findClassEnd(String glob, int start) {
    var i = start + 1;
    if (i < glob.length && (glob[i] == '!' || glob[i] == '^')) i++;
    if (i < glob.length && glob[i] == ']') i++;
    for (; i < glob.length; i++) {
      if (glob[i] == r'\') {
        i++;
        continue;
      }
      if (glob[i] == ']') return i;
    }
    return -1;
  }

  static String _convertClass(String body) {
    final out = StringBuffer('[');
    var i = 0;
    if (body.isNotEmpty && (body[0] == '!' || body[0] == '^')) {
      out.write('^');
      i = 1;
    }
    for (; i < body.length; i++) {
      final ch = body[i];
      if (ch == r'\' && i + 1 < body.length) {
        out.write(RegExp.escape(body[++i]));
        continue;
      }
      if (ch == ']' || ch == '[' || ch == '^') {
        out.write(r'\');
      }
      out.write(ch);
    }
    out.write(']');
    return out.toString();
  }
}
