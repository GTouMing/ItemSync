import 'dart:convert';
import 'dart:io';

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

/// 节点持久化配置快照（身份指纹、密码哈希、同步组列表与按组设备证书指纹固定表）。
final class NodeConfig {
  final NodeId nodeId;
  final DeviceId deviceId;
  final String displayName;
  final String fingerprint;
  final String? passwordHash;
  final List<GroupEntryConfig> groups;

  /// 按组保存的信任设备集合：`groupId -> { deviceId -> pinnedCertFingerprint }`。
  final Map<String, Map<String, String>> trustedPeers;

  NodeConfig({
    required this.nodeId,
    required this.deviceId,
    required this.displayName,
    required this.fingerprint,
    this.passwordHash,
    List<GroupEntryConfig> groups = const [],
    Map<String, Map<String, String>> trustedPeers = const {},
  })  : groups = List.unmodifiable(groups),
        trustedPeers = Map.unmodifiable({
          for (final e in trustedPeers.entries) e.key: Map<String, String>.unmodifiable(e.value),
        });

  /// 兼容视图：按组返回已信任的设备 ID 集合。
  Map<String, Set<String>> get trustedDevices => {
        for (final e in trustedPeers.entries) e.key: e.value.keys.toSet(),
      };

  NodeConfig copyWith({
    String? displayName,
    String? fingerprint,
    String? passwordHash,
    bool clearPasswordHash = false,
    List<GroupEntryConfig>? groups,
    Map<String, Map<String, String>>? trustedPeers,
  }) =>
      NodeConfig(
        nodeId: nodeId,
        deviceId: deviceId,
        displayName: displayName ?? this.displayName,
        fingerprint: fingerprint ?? this.fingerprint,
        passwordHash: clearPasswordHash ? null : (passwordHash ?? this.passwordHash),
        groups: groups ?? this.groups,
        trustedPeers: trustedPeers ?? this.trustedPeers,
      );

  Map<String, Object?> toJson() => {
        'nodeId': nodeId.value,
        'deviceId': deviceId.value,
        'displayName': displayName,
        'fingerprint': fingerprint,
        if (passwordHash != null) 'passwordHash': passwordHash,
        'groups': groups.map((g) => g.toJson()).toList(),
        'trustedPeers': {
          for (final e in trustedPeers.entries) e.key: e.value,
        },
      };

  factory NodeConfig.fromJson(Map<String, dynamic> map) {
    final rawGroups = (map['groups'] as List?) ?? const [];
    final trust = <String, Map<String, String>>{};

    final rawPeers = map['trustedPeers'];
    if (rawPeers is Map) {
      for (final entry in rawPeers.entries) {
        final gid = entry.key as String;
        final val = entry.value;
        if (val is Map) {
          trust[gid] = {
            for (final kv in val.entries)
              kv.key as String: (kv.value as String).trim().toLowerCase(),
          };
        }
      }
    } else if (map['trustedDevices'] is Map) {
      // 兼容旧配置格式：迁移为无指纹占位，待下次开启信任时重新固定证书
      final rawLegacy = map['trustedDevices'] as Map;
      for (final entry in rawLegacy.entries) {
        final gid = entry.key as String;
        final list = (entry.value as List?)?.cast<String>() ?? const <String>[];
        trust[gid] = {for (final devId in list) devId: ''};
      }
    }

    return NodeConfig(
      nodeId: NodeId(map['nodeId'] as String),
      deviceId: DeviceId(map['deviceId'] as String),
      displayName: (map['displayName'] as String?) ?? 'ItemSync',
      fingerprint: (map['fingerprint'] as String? ?? '').toLowerCase(),
      passwordHash: map['passwordHash'] as String?,
      groups: rawGroups
          .cast<Map<String, dynamic>>()
          .map(GroupEntryConfig.fromJson)
          .toList(),
      trustedPeers: trust,
    );
  }
}

/// 基于 `config.json` 的原子化节点配置与按组证书指纹固定存储。
final class NodeConfigStore {
  static const int maxGroups = 5;
  static const Uuid _uuid = Uuid();

  final File _file;
  NodeConfig _current;

  NodeConfigStore._(this._file, this._current);

  static Future<NodeConfigStore> open(
    Directory dataDir, {
    String? displayName,
    required String identityFingerprint,
  }) async {
    await dataDir.create(recursive: true);
    final fp = identityFingerprint.trim().toLowerCase();
    final file = File(p.join(dataDir.path, 'config.json'));
    if (await file.exists()) {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      var parsed = NodeConfig.fromJson(decoded);
      final store = NodeConfigStore._(file, parsed);
      if (parsed.fingerprint != fp) {
        await store.update((cfg) => cfg.copyWith(fingerprint: fp));
      }
      return store;
    }
    final generated = NodeConfig(
      nodeId: NodeId(_uuid.v4()),
      deviceId: DeviceId(_uuid.v4()),
      displayName: displayName ?? _defaultDisplayName(),
      fingerprint: fp,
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
      _current.trustedPeers[groupId.value]?.containsKey(deviceId.value) ?? false;

  String? pinnedFingerprint(GroupId groupId, DeviceId deviceId) {
    final fp = _current.trustedPeers[groupId.value]?[deviceId.value];
    return (fp == null || fp.isEmpty) ? null : fp;
  }

  /// 按 `(groupId, certFingerprint)` 校验入站对端是否受本机信任。
  bool isFingerprintTrusted(GroupId groupId, String certFingerprint) {
    final normalized = certFingerprint.trim().toLowerCase();
    if (normalized.isEmpty) return false;
    final peers = _current.trustedPeers[groupId.value];
    if (peers == null) return false;
    return peers.values.any((pinned) => pinned == normalized);
  }

  Set<String> trustedDeviceIds(GroupId groupId) =>
      _current.trustedPeers[groupId.value]?.keys.toSet() ?? const <String>{};

  Future<void> update(NodeConfig Function(NodeConfig current) transform) async {
    _current = transform(_current);
    await _persist();
  }

  Future<void> setTrusted(
    GroupId groupId,
    DeviceId deviceId,
    bool trusted, {
    String? certFingerprint,
  }) async {
    await update((cfg) {
      final nextTrust = <String, Map<String, String>>{
        for (final e in cfg.trustedPeers.entries) e.key: Map<String, String>.from(e.value),
      };
      final map = nextTrust.putIfAbsent(groupId.value, () => <String, String>{});
      if (trusted) {
        final fp = (certFingerprint ?? map[deviceId.value] ?? '').trim().toLowerCase();
        map[deviceId.value] = fp;
      } else {
        map.remove(deviceId.value);
      }
      return cfg.copyWith(trustedPeers: nextTrust);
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
}
