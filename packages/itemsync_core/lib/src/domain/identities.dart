import 'dart:math';

import 'package:crypto/crypto.dart';

/// 8 位小写字母或数字的同步组标识（ADR-0029）。
final class GroupId {
  static final RegExp _pattern = RegExp(r'^[0-9a-z]{8}$');
  static const String _alphabet = '0123456789abcdefghijklmnopqrstuvwxyz';

  final String value;

  GroupId(this.value) {
    if (!_pattern.hasMatch(value)) {
      throw ArgumentError('invalid group id: $value');
    }
  }

  factory GroupId.parse(String raw) => GroupId(raw.trim().toLowerCase());

  factory GroupId.random([Random? random]) {
    final rng = random ?? Random.secure();
    final buf = StringBuffer();
    for (var i = 0; i < 8; i++) {
      buf.write(_alphabet[rng.nextInt(_alphabet.length)]);
    }
    return GroupId(buf.toString());
  }

  @override
  bool operator ==(Object other) => other is GroupId && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}

/// 64 位小写十六进制 SHA-256 内容哈希。
final class BlobHash {
  static const int length = 64;
  static final RegExp _hex = RegExp(r'^[0-9a-f]{64}$');

  final String hex;

  BlobHash(this.hex) {
    if (!_hex.hasMatch(hex)) {
      throw ArgumentError('invalid sha-256 hex: $hex');
    }
  }

  factory BlobHash.parse(String raw) => BlobHash(raw.trim().toLowerCase());

  factory BlobHash.ofBytes(List<int> bytes) => BlobHash(sha256.convert(bytes).toString());

  factory BlobHash.ofDigest(List<int> digestBytes) {
    if (digestBytes.length != 32) {
      throw ArgumentError('sha-256 digest must be 32 bytes, got ${digestBytes.length}');
    }
    final buf = StringBuffer();
    for (final b in digestBytes) {
      buf.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return BlobHash(buf.toString());
  }

  String get prefix => hex.substring(0, 2);

  @override
  bool operator ==(Object other) => other is BlobHash && other.hex == hex;

  @override
  int get hashCode => hex.hashCode;

  @override
  String toString() => hex;
}

/// 跨平台逻辑相对路径：`/` 分隔、非空、无前后斜杠、无 `.`/`..`、无 `\` 或 NUL。
final class LogicalPath implements Comparable<LogicalPath> {
  static const int maxLength = 4096;

  final String value;
  late final List<String> segments = List.unmodifiable(value.split('/'));

  LogicalPath(this.value) {
    if (value.isEmpty || value.length > maxLength) {
      throw ArgumentError('invalid logical path length: ${value.length}');
    }
    if (value.startsWith('/') || value.endsWith('/')) {
      throw ArgumentError('logical path must be relative without leading/trailing slash: $value');
    }
    if (value.contains(r'\') || value.contains('\u0000')) {
      throw ArgumentError('logical path contains illegal character: $value');
    }
    for (final seg in value.split('/')) {
      if (seg.isEmpty || seg == '.' || seg == '..') {
        throw ArgumentError('invalid path segment "$seg" in $value');
      }
    }
  }

  String get name => segments.last;

  @override
  int compareTo(LogicalPath other) => value.compareTo(other.value);

  @override
  bool operator ==(Object other) => other is LogicalPath && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}

extension type const NodeId._(String value) {
  factory NodeId(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) throw ArgumentError('node id must not be blank');
    return NodeId._(trimmed);
  }
}

extension type const DeviceId._(String value) {
  factory DeviceId(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) throw ArgumentError('device id must not be blank');
    return DeviceId._(trimmed);
  }
}

extension type const ItemId._(String value) {
  factory ItemId(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) throw ArgumentError('item id must not be blank');
    return ItemId._(trimmed);
  }
}

extension type const VersionId._(String value) {
  factory VersionId(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) throw ArgumentError('version id must not be blank');
    return VersionId._(trimmed);
  }
}

extension type const ConflictId._(String value) {
  factory ConflictId(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) throw ArgumentError('conflict id must not be blank');
    return ConflictId._(trimmed);
  }
}

extension type const TriggerId._(String value) {
  factory TriggerId(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) throw ArgumentError('trigger id must not be blank');
    return TriggerId._(trimmed);
  }
}

extension type const SyncRunId._(String value) {
  factory SyncRunId(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) throw ArgumentError('sync run id must not be blank');
    return SyncRunId._(trimmed);
  }
}
