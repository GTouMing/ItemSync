import 'dart:io';

import 'package:uuid/uuid.dart';

import '../discovery/lan_discovery.dart';
import '../domain/identities.dart';
import '../domain/models.dart';
import '../management/local_password.dart';
import '../management/management_http_server.dart';
import '../sync/conflict_resolver.dart';
import '../sync/sync_engine.dart';
import '../sync/trigger_config.dart';
import '../sync/version_history_service.dart';
import 'item_sync_node.dart';
import 'node_config.dart';

/// 基于 [ItemSyncNode] 的 [ManagementBackend] 标准实现，供 Flutter 主客户端与 HTTP 管理服务共用。
final class LocalManagementBackend implements ManagementBackend {
  static const Uuid _uuid = Uuid();

  final ItemSyncNode node;
  final Future<String?> Function()? _onPickDirectory;
  final Future<bool> Function(String path)? _onOpenDataDir;

  LocalManagementBackend({
    required this.node,
    Future<String?> Function()? onPickDirectory,
    Future<bool> Function(String path)? onOpenDataDir,
  })  : _onPickDirectory = onPickDirectory,
        _onOpenDataDir = onOpenDataDir;

  @override
  bool get hasLocalPassword {
    final hash = node.config.passwordHash;
    return hash != null && hash.isNotEmpty;
  }

  @override
  Future<void> setLocalPassword(String password) async {
    final encoded = LocalPassword.hash(password);
    await node.configStore.update((cfg) => cfg.copyWith(passwordHash: encoded));
  }

  @override
  Future<bool> verifyLocalPassword(String password) async {
    final hash = node.config.passwordHash;
    if (hash == null || hash.isEmpty) return false;
    return LocalPassword.verify(password, hash);
  }

  @override
  List<ManagementGroupRow> groups() => node.config.groups
      .map((g) => ManagementGroupRow(id: g.id.value, name: g.name, enabled: g.enabled))
      .toList();

  @override
  Future<GroupId> createGroup(String name, String rootPath) async {
    final id = GroupId.random();
    return joinGroup(id, name, rootPath);
  }

  @override
  Future<GroupId> joinGroup(GroupId id, String name, String rootPath) async {
    if (node.configStore.findGroup(id) != null) {
      throw ManagementException(409, 'group already exists: ${id.value}');
    }
    if (node.config.groups.length >= NodeConfigStore.maxGroups) {
      throw const ManagementException(422, 'group limit reached');
    }
    node.configStore.validateRootPath(rootPath);

    final entry = GroupEntryConfig(id: id, name: name, rootPath: rootPath, enabled: true);
    await node.configStore.update((cfg) => cfg.copyWith(groups: [...cfg.groups, entry]));
    await node.mountGroup(entry);
    return id;
  }

  @override
  Future<String> renameGroup(GroupId id, String newName) async {
    final existing = _requireGroup(id);
    final updated = existing.copyWith(name: newName);
    await node.configStore.update(
      (cfg) => cfg.copyWith(
        groups: [for (final g in cfg.groups) g.id == id ? updated : g],
      ),
    );
    final record = node.store.findGroup(id);
    if (record != null) {
      node.store.insertGroup(SyncGroup(
        id: record.id,
        name: newName,
        logicalClock: record.logicalClock,
        createdAt: record.createdAt,
        root: SyncRoot(
          physicalPath: record.root.physicalPath,
          displayName: newName,
          ignoreSnapshot: record.root.ignoreSnapshot,
        ),
      ));
    }
    final runtime = node.runtimeOf(id);
    if (runtime != null) runtime.config = updated;
    return newName;
  }

  @override
  Future<Map<String, Object?>> setGroupEnabled(GroupId id, bool enabled) async {
    final existing = _requireGroup(id);
    final updated = existing.copyWith(enabled: enabled);
    await node.configStore.update(
      (cfg) => cfg.copyWith(
        groups: [for (final g in cfg.groups) g.id == id ? updated : g],
      ),
    );
    if (enabled) {
      await node.mountGroup(updated);
    } else {
      await node.unmountGroup(id);
    }
    return {'group': id.value, 'enabled': enabled, 'appliesOnRestart': false};
  }

  @override
  Future<Map<String, Object?>> changeGroupRoot(GroupId id, String newRootPath) async {
    final existing = _requireGroup(id);
    node.configStore.validateRootPath(newRootPath, excludingGroup: id);
    final updated = existing.copyWith(rootPath: newRootPath);
    await node.configStore.update(
      (cfg) => cfg.copyWith(
        groups: [for (final g in cfg.groups) g.id == id ? updated : g],
      ),
    );
    await node.reloadGroupRoot(updated);
    return {'group': id.value, 'root': newRootPath, 'appliesOnRestart': false};
  }

  @override
  Future<void> deleteGroup(GroupId id) async {
    _requireGroup(id);
    final runtime = node.runtimeOf(id);
    if (runtime != null && runtime.syncing) {
      throw ManagementException(409, 'group is syncing: ${id.value}');
    }
    await node.unmountGroup(id);
    node.store.deleteGroupCompletely(id);
    await node.gcBlobs();
    await node.configStore.update((cfg) {
      final nextTrust = <String, Map<String, String>>{
        for (final e in cfg.trustedPeers.entries)
          if (e.key != id.value) e.key: Map<String, String>.from(e.value),
      };
      return cfg.copyWith(
        groups: cfg.groups.where((g) => g.id != id).toList(),
        trustedPeers: nextTrust,
      );
    });
  }

  @override
  Future<List<ManagementDeviceRow>> devices(GroupId id) async {
    _requireGroup(id);
    final runtime = node.runtimeOf(id);
    final onlinePresences =
        runtime == null ? const <PeerPresence>[] : runtime.presence.online();
    final onlineById = <String, PeerAnnouncement>{
      for (final p in onlinePresences) p.peer.deviceId.value: p.peer,
    };

    // 并行探测在线设备的远端信任状态（带短缓存）
    final remoteTrustById = <String, String>{};
    if (onlineById.isNotEmpty) {
      final entries = onlineById.entries.toList();
      final statuses = await Future.wait(
        entries.map((e) => node.probeRemoteTrust(id, e.value)),
      );
      for (var i = 0; i < entries.length; i++) {
        remoteTrustById[entries[i].key] = statuses[i];
      }
    }

    final knownDevices = node.store.findDevicesByGroup(id);
    final byId = <String, ManagementDeviceRow>{};

    for (final dev in knownDevices) {
      final devId = dev.deviceId.value;
      final onlinePeer = onlineById[devId];
      byId[devId] = ManagementDeviceRow(
        id: devId,
        name: onlinePeer?.displayName ?? dev.displayName ?? devId,
        presence: runtime == null ? 'NOT_CHECKED' : (onlinePeer != null ? 'ONLINE' : 'OFFLINE'),
        locallyTrusted: node.configStore.isTrusted(id, dev.deviceId),
        remoteTrust: onlinePeer != null ? (remoteTrustById[devId] ?? 'UNKNOWN') : 'UNKNOWN',
      );
    }

    for (final entry in onlineById.entries) {
      if (byId.containsKey(entry.key)) continue;
      byId[entry.key] = ManagementDeviceRow(
        id: entry.key,
        name: entry.value.displayName,
        presence: 'ONLINE',
        locallyTrusted: node.configStore.isTrusted(id, DeviceId(entry.key)),
        remoteTrust: remoteTrustById[entry.key] ?? 'UNKNOWN',
      );
    }

    final list = byId.values.toList()..sort((a, b) => a.id.compareTo(b.id));
    return list;
  }

  @override
  Future<List<ManagementDeviceRow>> setDeviceTrust(
    GroupId id,
    DeviceId deviceId,
    bool trusted,
  ) async {
    _requireGroup(id);
    String? certFingerprint;
    if (trusted) {
      final runtime = node.runtimeOf(id);
      if (runtime != null) {
        for (final p in runtime.presence.online()) {
          if (p.peer.deviceId == deviceId) {
            certFingerprint = p.peer.fingerprint;
            break;
          }
        }
      }
      certFingerprint ??= node.store
          .findDevicesByGroup(id)
          .where((d) => d.deviceId == deviceId)
          .firstOrNull
          ?.certFingerprint;
    }
    await node.configStore.setTrusted(
      id,
      deviceId,
      trusted,
      certFingerprint: certFingerprint,
    );
    node.invalidateRemoteTrustCache(id, deviceId);
    return devices(id);
  }

  @override
  Future<Map<String, Object?>> nodeStatus() async => {
        'nodeId': node.nodeId.value,
        'deviceId': node.deviceId.value,
        'displayName': node.config.displayName,
        'fingerprint': node.fingerprint,
        'port': node.syncPort,
        'running': node.isStarted,
        'groupCount': node.config.groups.length,
        'enabledGroupCount': node.config.groups.where((g) => g.enabled).length,
      };

  @override
  Future<Map<String, Object?>> groupStatus(GroupId id) async {
    final cfg = _requireGroup(id);
    final runtime = node.runtimeOf(id);
    if (runtime == null || !cfg.enabled) {
      return {
        'running': false,
        'group': id.value,
        'name': cfg.name,
        'root': cfg.rootPath,
      };
    }
    final openConflictCount = node.store.openConflicts(id).length;
    final onlineCount = runtime.presence.online().length;
    final trustedCount = node.configStore.trustedDeviceIds(id).length;
    return {
      'running': true,
      'group': id.value,
      'name': cfg.name,
      'nodeId': node.nodeId.value,
      'fingerprint': node.fingerprint,
      'port': node.syncPort,
      'root': cfg.rootPath,
      'openConflicts': openConflictCount,
      'trustWarning': onlineCount > 0 && trustedCount == 0,
      'lastError': runtime.lastError,
      'lastRun': runtime.lastRun == null
          ? null
          : {
              ...runtime.lastRun!.toJson(),
              'at': runtime.lastRunAt?.toIso8601String(),
            },
    };
  }

  @override
  Future<List<SyncRunResult>> syncGroup(GroupId id) => node.syncGroup(id);

  @override
  Future<List<SyncRunResult>> syncAll() => node.syncAll();

  @override
  List<Map<String, Object?>> openConflicts(GroupId id) {
    final resolver = _conflictResolver(id);
    return resolver
        .open()
        .map((c) => {
              'id': c.id.value,
              'path': c.path.value,
              'detectedAt': c.detectedAt.toIso8601String(),
              'copyPath': c.copyPath?.value,
              'localVersion': c.local == null ? null : _versionSummary(c.local!),
              'remoteVersion': c.remote == null ? null : _versionSummary(c.remote!),
            })
        .toList();
  }

  @override
  Future<List<Map<String, Object?>>> resolveConflict(
    GroupId id,
    ConflictId conflictId,
    ConflictResolution resolution,
  ) async {
    final resolver = _conflictResolver(id);
    try {
      await resolver.resolve(conflictId, resolution);
    } on StateError catch (e) {
      throw ManagementException(404, e.message);
    }
    return openConflicts(id);
  }

  @override
  List<Map<String, Object?>> historyItems(GroupId id) {
    final svc = _versionHistory(id);
    return svc
        .listItems()
        .map((item) => {'id': item.id.value, 'path': item.path.value})
        .toList();
  }

  @override
  List<Map<String, Object?>> versions(GroupId id, ItemId itemId) {
    final svc = _versionHistory(id);
    try {
      return svc
          .versions(itemId)
          .map((v) => {
                'id': v.id.value,
                'size': v.size,
                'mtime': v.mtime.toIso8601String(),
                'createdAt': v.createdAt.toIso8601String(),
              })
          .toList();
    } on ArgumentError catch (e) {
      throw ManagementException(404, e.toString());
    }
  }

  @override
  Future<List<Map<String, Object?>>> restoreVersion(
    GroupId id,
    ItemId itemId,
    VersionId versionId,
  ) async {
    final svc = _versionHistory(id);
    try {
      await svc.restore(itemId, versionId);
    } on ArgumentError catch (e) {
      throw ManagementException(404, e.toString());
    }
    return versions(id, itemId);
  }

  @override
  List<Map<String, Object?>> rules(GroupId id) {
    _requireGroup(id);
    return node.store.findTriggersByGroup(id).map(_formatRule).toList();
  }

  @override
  Future<List<Map<String, Object?>>> addRule(GroupId id, TriggerConfig config) async {
    _requireGroup(id);
    final trigger = Trigger(
      id: TriggerId(_uuid.v4()),
      groupId: id,
      type: config.triggerType,
      configJson: config.encode(),
      enabled: true,
    );
    node.store.upsertTrigger(trigger);
    await node.refreshWatchers(id);
    return rules(id);
  }

  @override
  Future<List<Map<String, Object?>>> setRuleEnabled(
    GroupId id,
    TriggerId ruleId,
    bool enabled,
  ) async {
    _requireGroup(id);
    final existing = node.store
        .findTriggersByGroup(id)
        .where((t) => t.id == ruleId)
        .firstOrNull;
    if (existing == null) {
      throw ManagementException(404, 'rule not found: ${ruleId.value}');
    }
    node.store.upsertTrigger(Trigger(
      id: existing.id,
      groupId: existing.groupId,
      type: existing.type,
      configJson: existing.configJson,
      enabled: enabled,
      nextFireAt: existing.nextFireAt,
    ));
    await node.refreshWatchers(id);
    return rules(id);
  }

  @override
  Future<List<Map<String, Object?>>> deleteRule(GroupId id, TriggerId ruleId) async {
    _requireGroup(id);
    final existing = node.store
        .findTriggersByGroup(id)
        .where((t) => t.id == ruleId)
        .firstOrNull;
    if (existing == null) {
      throw ManagementException(404, 'rule not found: ${ruleId.value}');
    }
    node.store.deleteTrigger(ruleId);
    await node.refreshWatchers(id);
    return rules(id);
  }

  @override
  String get dataDirPath => node.dataDir.path;

  @override
  Future<bool> openDataDir() async {
    if (_onOpenDataDir != null) return _onOpenDataDir(dataDirPath);
    if (Platform.isWindows) {
      await Process.start('explorer', [dataDirPath]);
      return true;
    }
    return false;
  }

  @override
  Future<String?> pickDirectory() async =>
      _onPickDirectory == null ? null : _onPickDirectory();

  GroupEntryConfig _requireGroup(GroupId id) {
    final cfg = node.configStore.findGroup(id);
    if (cfg == null) {
      throw ManagementException(404, 'group not found: ${id.value}');
    }
    return cfg;
  }

  ConflictResolver _conflictResolver(GroupId id) {
    final runtime = node.runtimeOf(id);
    if (runtime != null) return runtime.conflictResolver;
    final cfg = _requireGroup(id);
    return ConflictResolver(
      syncRoot: Directory(cfg.rootPath),
      store: node.store,
      blobs: node.blobs,
      groupId: id,
      localNode: node.nodeId,
      paths: node.paths,
    );
  }

  VersionHistoryService _versionHistory(GroupId id) {
    final runtime = node.runtimeOf(id);
    if (runtime != null) return runtime.versionHistory;
    final cfg = _requireGroup(id);
    return VersionHistoryService(
      syncRoot: Directory(cfg.rootPath),
      store: node.store,
      blobs: node.blobs,
      groupId: id,
      localNode: node.nodeId,
      paths: node.paths,
    );
  }

  static Map<String, Object?> _versionSummary(FileVersion v) => {
        'id': v.id.value,
        'size': v.size,
        'mtime': v.mtime.toIso8601String(),
      };

  static Map<String, Object?> _formatRule(Trigger trigger) {
    final decoded = TriggerConfig.decode(trigger.configJson);
    final String kind;
    final String readable;
    switch (decoded) {
      case DirectoryTriggerConfig():
        kind = 'directory';
        readable = '目录内容变化时自动同步';
      case AlarmTriggerConfig(:final days, :final time, :final zone):
        kind = 'alarm';
        final sortedDays = days.toList()..sort();
        readable = '每周 ${sortedDays.join(', ')} $time ($zone)';
    }
    return {
      'id': trigger.id.value,
      'enabled': trigger.enabled,
      'kind': kind,
      'config': decoded.toJson(),
      'readable': readable,
    };
  }
}
