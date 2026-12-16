import 'package:itemsync_core/itemsync_core.dart';
import 'package:test/test.dart';

void main() {
  group('PathCodec', () {
    test('round-trips ordinary, illegal, trailing, and reserved Windows names', () {
      for (final raw in [
        'docs/readme.md',
        'a:b*c?d<e>f|g"h%i',
        'trailing /dot.',
        'CON.txt',
        'aux',
        'LPT1.log',
      ]) {
        final path = LogicalPath(raw);
        final encoded = PathCodec.encodeWindowsSegments(path);
        expect(PathCodec.decodeWindowsSegments(encoded), path, reason: raw);
      }
      expect(PathCodec.encodeWindowsSegment('CON.txt'), '%43%4F%4E.txt');
      expect(PathCodec.encodeWindowsSegment('a '), 'a%20');
      expect(PathCodec.encodeWindowsSegment('a.'), 'a%2E');
      expect(PathCodec.windowsCaseFoldKey(LogicalPath('Docs/File.TXT')), 'docs/file.txt');
    });

    test('rejects invalid escapes and separators', () {
      expect(() => PathCodec.encodeWindowsSegment('a/b'), throwsArgumentError);
      expect(() => PathCodec.decodeWindowsSegment('a%2'), throwsArgumentError);
      expect(() => PathCodec.decodeWindowsSegment('a%ZZ'), throwsArgumentError);
      expect(() => PathCodec.decodeWindowsSegment('a%2Fb'), throwsArgumentError);
    });
  });

  group('IgnoreRules', () {
    test('handles comments, negations, directory-only, double-star, and protects .isignore', () {
      final rules = IgnoreRules.parse([
        '# comment',
        '*.tmp',
        '!keep.tmp',
        'build/',
        'a/**/z.txt',
        '.isignore',
      ]);

      expect(rules.isIgnored(LogicalPath('.isignore'), isDirectory: false), isFalse);
      expect(rules.isIgnored(LogicalPath('notes/a.tmp'), isDirectory: false), isTrue);
      expect(rules.isIgnored(LogicalPath('notes/keep.tmp'), isDirectory: false), isFalse);
      expect(rules.isIgnored(LogicalPath('build'), isDirectory: false), isFalse);
      expect(rules.isIgnored(LogicalPath('build'), isDirectory: true), isTrue);
      expect(rules.isIgnored(LogicalPath('build/out.bin'), isDirectory: false), isTrue);
      expect(rules.isIgnored(LogicalPath('a/z.txt'), isDirectory: false), isTrue);
      expect(rules.isIgnored(LogicalPath('a/b/c/z.txt'), isDirectory: false), isTrue);
    });
  });
}
