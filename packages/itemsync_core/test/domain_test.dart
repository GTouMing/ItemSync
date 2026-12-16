import 'dart:convert';

import 'package:itemsync_core/itemsync_core.dart';
import 'package:test/test.dart';

void main() {
  group('GroupId', () {
    test('normalizes case and whitespace and generates 8-char ids', () {
      expect(GroupId.parse('  AB12cd34 ').value, 'ab12cd34');
      expect(RegExp(r'^[0-9a-z]{8}$').hasMatch(GroupId.random().value), isTrue);
      expect(() => GroupId('UPPER123'), throwsArgumentError);
      expect(() => GroupId('short'), throwsArgumentError);
    });
  });

  group('BlobHash', () {
    test('hashes bytes and validates hex', () {
      final hash = BlobHash.ofBytes(utf8.encode('hello'));
      expect(hash.hex.length, BlobHash.length);
      expect(hash.prefix, hash.hex.substring(0, 2));
      expect(BlobHash.parse(hash.hex.toUpperCase()), hash);
      expect(() => BlobHash('not-a-hash'), throwsArgumentError);
    });
  });

  group('LogicalPath', () {
    test('splits segments and rejects invalid shapes', () {
      final path = LogicalPath('docs/中文 目录/a.txt');
      expect(path.segments, ['docs', '中文 目录', 'a.txt']);
      expect(path.name, 'a.txt');
      for (final bad in ['', '/a', 'a/', 'a//b', '.', '..', 'a/../b', r'a\b', 'a\u0000b']) {
        expect(() => LogicalPath(bad), throwsArgumentError, reason: 'should reject "$bad"');
      }
    });
  });

  group('VersionVector & LogicalClock', () {
    final a = NodeId('node-a');
    final b = NodeId('node-b');

    test('compares before, after, equal, and concurrent', () {
      final v1 = VersionVector.empty.increment(a);
      final v2 = v1.increment(a);
      final v3 = v1.increment(b);

      expect(v1.compare(v2), VectorOrder.before);
      expect(v2.compare(v1), VectorOrder.after);
      expect(v1.compare(v1), VectorOrder.equal);
      expect(v2.compare(v3), VectorOrder.concurrent);
      expect(v2.merge(v3), VersionVector.of({a: 2, b: 1}));
      expect(VersionVector.fromJson(v2.merge(v3).toJson()), v2.merge(v3));
    });

    test('logical clock ticks and observes remote', () {
      expect(LogicalClock.zero.tick().value, 1);
      expect(LogicalClock(2).observe(LogicalClock(5)).value, 6);
      expect(LogicalClock(5).observe(LogicalClock(2)).value, 6);
    });
  });
}
