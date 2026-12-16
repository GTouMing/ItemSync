import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../domain/identities.dart';

/// 单个同步组的持久化配置。
final class GroupEntryConfig {
  final GroupId id;
  final String name;
  final String rootPath;
  final bool enabled;

  const GroupEntryConfig({
    required this.id,
    required this.name,
    required this.rootPath,
    this.enabled = true,
  });

  GroupEntryConfig copyWith({
    String? name,
    String? rootPath,
    bool? enabled,
  }) =>
      GroupEntryConfig(
        id: id,
        name: name ?? this.name,
        rootPath: rootPath ?? this.rootPath,
        enabled: enabled ?? this.enabled,
      );

  Map<String, Object?> toJson() => {
        'id': id.value,
        'name': name,
        'rootPath': rootPath,
        'enabled': enabled,
      };

  factory GroupEntryConfig.fromJson(Map<String, dynamic> map) => GroupEntryConfig(
        id: GroupId.parse(map['id'] as String),
        name: map['name'] as String,
        rootPath: map['rootPath'] as String,
        enabled: (map['enabled'] as bool?) ?? true,
      );
}

/// 节点持久化配置快照（身份、密码哈希、同步组列表与按组设备信任集合）。
final class NodeConfig {
  final NodeId nodeId;
  final DeviceId deviceId;
  final String displayName;
  final String fingerprint;
  final String? passwordHash;
  final List<GroupEntryConfig> groups;
  final Map<String, Set<String>> trustedDevices;

  NodeConfig({
    required this.nodeId,
    required this.deviceId,
    required this.displayName,
    required this.fingerprint,
    this.passwordHash,
    List<GroupEntryConfig> groups = const [],
    Map<String, Set<String>> trustedDevices = const {},
  })  : groups = List.unmodifiable(groups),
        trustedDevices = Map.unmodifiable({
          for (final e in trustedDevices.entries) e.key: Set<String>.unmodifiable(e.value),
        });

  NodeConfig copyWith({
    String? displayName,
    String? fingerprint,
    String? passwordHash,
    bool clearPasswordHash = false,
    List<GroupEntryConfig>? groups,
    Map<String, Set<String>>? trustedDevices,
  }) =>
      NodeConfig(
        nodeId: nodeId,
        deviceId: deviceId,
        displayName: displayName ?? this.displayName,
        fingerprint: fingerprint ?? this.fingerprint,
        passwordHash: clearPasswordHash ? null : (passwordHash ?? this.passwordHash),
        groups: groups ?? this.groups,
        trustedDevices: trustedDevices ?? this.trustedDevices,
      );

  Map<String, Object?> toJson() => {
        'nodeId': nodeId.value,
        'deviceId': deviceId.value,
        'displayName': displayName,
        'fingerprint': fingerprint,
        if (passwordHash != null) 'passwordHash': passwordHash,
        'groups': groups.map((g) => g.toJson()).toList(),
        'trustedDevices': {
          for (final e in trustedDevices.entries) e.key: (e.value.toList()..sort()),
        },
      };

  factory NodeConfig.fromJson(Map<String, dynamic> map) {
    final rawGroups = (map['groups'] as List?) ?? const [];
    final rawTrust = (map['trustedDevices'] as Map?) ?? const {};
    final trust = <String, Set<String>>{};
    for (final entry in rawTrust.entries) {
      final key = entry.key as String;
      final list = (entry.value as List?)?.cast<String>() ?? const <String>[];
      trust[key] = list.toSet();
    }
    return NodeConfig(
      nodeId: NodeId(map['nodeId'] as String),
      deviceId: DeviceId(map['deviceId'] as String),
      displayName: (map['displayName'] as String?) ?? 'ItemSync',
      fingerprint: map['fingerprint'] as String,
      passwordHash: map['passwordHash'] as String?,
      groups: rawGroups
          .cast<Map<String, dynamic>>()
          .map(GroupEntryConfig.fromJson)
          .toList(),
      trustedDevices: trust,
    );
  }
}

/// 基于 `config.json` 的原子化节点配置与信任存储。
final class NodeConfigStore {
  static const int maxGroups = 5;
  static const Uuid _uuid = Uuid();

  final File _file;
  NodeConfig _current;

  NodeConfigStore._(this._file, this._current);

  static Future<NodeConfigStore> open(Directory dataDir, {String? displayName}) async {
    await dataDir.create(recursive: true);
    final file = File(p.join(dataDir.path, 'config.json'));
    if (await file.exists()) {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return NodeConfigStore._(file, NodeConfig.fromJson(decoded));
    }
    final generated = NodeConfig(
      nodeId: NodeId(_uuid.v4()),
      deviceId: DeviceId(_uuid.v4()),
      displayName: displayName ?? _defaultDisplayName(),
      fingerprint: _randomHex(32),
    );
    final store = NodeConfigStore._(file, generated);
    await store._persist();
    return store;
  }

  NodeConfig get current => _current;

  GroupEntryConfig? findGroup(GroupId id) {
    for (final g in _current.groups) {
      if (g.id == id) return g;
    }
    return null;
  }

  bool isTrusted(GroupId groupId, DeviceId deviceId) =>
      _current.trustedDevices[groupId.value]?.contains(deviceId.value) ?? false;

  Set<String> trustedDeviceIds(GroupId groupId) =>
      _current.trustedDevices[groupId.value] ?? const <String>{};

  Future<void> update(NodeConfig Function(NodeConfig current) transform) async {
    _current = transform(_current);
    await _persist();
  }

  Future<void> setTrusted(GroupId groupId, DeviceId deviceId, bool trusted) async {
    await update((cfg) {
      final nextTrust = <String, Set<String>>{
        for (final e in cfg.trustedDevices.entries) e.key: Set<String>.from(e.value),
      };
      final set = nextTrust.putIfAbsent(groupId.value, () => <String>{});
      if (trusted) {
        set.add(deviceId.value);
      } else {
        set.remove(deviceId.value);
      }
      return cfg.copyWith(trustedDevices: nextTrust);
    });
  }

  /// 校验新同步根目录是否与已有同步组目录重复或存在父子嵌套关系。
  void validateRootPath(String rootPath, {GroupId? excludingGroup}) {
    final candidate = _normalizeForCompare(rootPath);
    if (candidate.isEmpty) {
      throw ArgumentError('rootPath must not be empty');
    }
    for (final existing in _current.groups) {
      if (excludingGroup != null && existing.id == excludingGroup) continue;
      final other = _normalizeForCompare(existing.rootPath);
      if (candidate == other || p.isWithin(other, candidate) || p.isWithin(candidate, other)) {
        throw ArgumentError('root path overlaps with group ${existing.id.value}');
      }
    }
  }

  Future<void> _persist() async {
    final temp = File('${_file.path}.tmp.${_uuid.v4()}');
    final encoded = const JsonEncoder.withIndent('  ').convert(_current.toJson());
    await temp.writeAsString(encoded, flush: true);
    if (await _file.exists()) {
      await _file.delete();
    }
    await temp.rename(_file.path);
  }

  static String _normalizeForCompare(String raw) {
    final normalized = p.normalize(p.absolute(raw));
    return Platform.isWindows ? normalized.toLowerCase() : normalized;
  }

  static String _defaultDisplayName() {
    try {
      final host = Platform.localHostname.trim();
      if (host.isNotEmpty) return host;
    } catch (_) {}
    return 'ItemSync';
  }

  static String _randomHex(int byteCount) {
    final rng = Random.secure();
    final buf = StringBuffer();
    for (var i = 0; i < byteCount; i++) {
      buf.write(rng.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buf.toString();
  }
}
