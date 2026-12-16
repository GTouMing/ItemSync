import 'dart:convert';

import 'identities.dart';

enum VectorOrder { before, after, equal, concurrent }

/// 节点维度的逻辑版本向量，用于无中心并发冲突检测。
final class VersionVector {
  static final VersionVector empty = VersionVector._(const {});

  final Map<String, int> _counters;

  VersionVector._(this._counters);

  factory VersionVector.of(Map<NodeId, int> counters) {
    if (counters.isEmpty) return empty;
    final clean = <String, int>{};
    for (final entry in counters.entries) {
      if (entry.value < 0) {
        throw ArgumentError('version vector counter must not be negative: ${entry.value}');
      }
      if (entry.value > 0) {
        clean[entry.key.value] = entry.value;
      }
    }
    return clean.isEmpty ? empty : VersionVector._(Map.unmodifiable(clean));
  }

  factory VersionVector.fromJson(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('version vector json must be an object');
    }
    final map = <NodeId, int>{};
    for (final entry in decoded.entries) {
      final v = entry.value;
      if (v is! int) {
        throw FormatException('version vector counter must be int for ${entry.key}');
      }
      map[NodeId(entry.key)] = v;
    }
    return VersionVector.of(map);
  }

  bool get isEmpty => _counters.isEmpty;

  Iterable<NodeId> get nodes => _counters.keys.map(NodeId.new);

  int counterOf(NodeId node) => _counters[node.value] ?? 0;

  Map<String, int> toMap() => _counters;

  String toJson() => jsonEncode(_counters);

  VersionVector increment(NodeId node) {
    final next = Map<String, int>.from(_counters);
    next[node.value] = (next[node.value] ?? 0) + 1;
    return VersionVector._(Map.unmodifiable(next));
  }

  VersionVector merge(VersionVector other) {
    if (isEmpty) return other;
    if (other.isEmpty) return this;
    final merged = Map<String, int>.from(_counters);
    for (final entry in other._counters.entries) {
      final current = merged[entry.key] ?? 0;
      if (entry.value > current) {
        merged[entry.key] = entry.value;
      }
    }
    return VersionVector._(Map.unmodifiable(merged));
  }

  VectorOrder compare(VersionVector other) {
    var less = false;
    var greater = false;
    final allKeys = <String>{..._counters.keys, ...other._counters.keys};
    for (final key in allKeys) {
      final a = _counters[key] ?? 0;
      final b = other._counters[key] ?? 0;
      if (a < b) less = true;
      if (a > b) greater = true;
      if (less && greater) return VectorOrder.concurrent;
    }
    if (less) return VectorOrder.before;
    if (greater) return VectorOrder.after;
    return VectorOrder.equal;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! VersionVector || other._counters.length != _counters.length) return false;
    for (final entry in _counters.entries) {
      if (other._counters[entry.key] != entry.value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAllUnordered(
        _counters.entries.map((e) => Object.hash(e.key, e.value)),
      );

  @override
  String toString() => _counters.toString();
}

/// 单调递增 Lamport 逻辑时钟。
final class LogicalClock implements Comparable<LogicalClock> {
  static const LogicalClock zero = LogicalClock._(0);

  final int value;

  const LogicalClock._(this.value);

  factory LogicalClock(int value) {
    if (value < 0) throw ArgumentError('logical clock must not be negative: $value');
    return value == 0 ? zero : LogicalClock._(value);
  }

  LogicalClock tick() => LogicalClock._(value + 1);

  LogicalClock observe(LogicalClock remote) =>
      LogicalClock._((value > remote.value ? value : remote.value) + 1);

  @override
  int compareTo(LogicalClock other) => value.compareTo(other.value);

  @override
  bool operator ==(Object other) => other is LogicalClock && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value.toString();
}
