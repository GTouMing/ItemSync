import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../discovery/lan_discovery.dart';
import '../domain/identities.dart';
import '../domain/models.dart';
import '../domain/version_vector.dart';
import '../management/management_http_server.dart';
import '../path/physical_path_resolver.dart';
import '../store/blob_store.dart';
import '../store/metadata_store.dart';
import '../sync/conflict_resolver.dart';
import '../sync/local_applier.dart';
import '../sync/local_reconciler.dart';
import '../sync/sync_engine.dart';
import '../sync/trigger_config.dart';
import '../sync/version_history_service.dart';
import '../transport/remote_sync_transport.dart';
import 'node_config.dart';

final class GroupRuntime {
  GroupEntryConfig config;
  final LocalReconciler reconciler;
  final LocalApplier applier;
  final ConflictResolver conflictResolver;
  final VersionHistoryService versionHistory;
  final SyncEngine engine;
  final PresenceTracker presence;

  StreamSubscription<FileSystemEvent>? dirWatchSub;
  Timer? dirDebounce;
  bool syncing = false;
  String? lastError;
  SyncRunResult? lastRun;
  DateTime? lastRunAt;

  GroupRuntime({
    required this.config,
    required this.reconciler,
    required this.applier,
    required this.conflictResolver,
    required this.versionHistory,
    required this.engine,
    required this.presence,
  });

  Future<void> stopWatchers() async {
    dirDebounce?.cancel();
    dirDebounce = null;
    await dirWatchSub?.cancel();
    dirWatchSub = null;
  }
}

/// 纯 Dart ItemSync 本地同步节点：串联配置、SQLite、CAS、同步引擎、传输服务端、局域网发现与触发器。
final class ItemSyncNode {
  static const Uuid _uuid = Uuid();
  static const List<String> _weekdayNames = [
    'MONDAY',
    'TUESDAY',
    'WEDNESDAY',
    'THURSDAY',
    'FRIDAY',
    'SATURDAY',
    'SUNDAY',
  ];

  final Directory dataDir;
  final NodeConfigStore configStore;
  final SqliteMetadataStore store;
  final FileSystemBlobStore blobs;
  final PhysicalPathResolver paths;
  final DateTime Function() _clock;
  final SecurityContext? _clientSecurityContext;
  final bool _verifyPeerFingerprint;

  late final SyncTransportServer _transportServer;
  LanDiscovery? _discovery;
  Timer? _alarmTimer;
  final Map<String, String> _lastAlarmMinute = {};
  final Map<String, GroupRuntime> _runtimes = {};

  bool _started = false;
  bool _closed = false;

  ItemSyncNode._({
    required this.dataDir,
    required this.configStore,
    required this.store,
    required this.blobs,
    required this.paths,
    required DateTime Function() clock,
    SecurityContext? clientSecurityContext,
    bool verifyPeerFingerprint = false,
  })  : _clock = clock,
        _clientSecurityContext = clientSecurityContext,
        _verifyPeerFingerprint = verifyPeerFingerprint {
    _transportServer = SyncTransportServer(
      manifests: _handleManifestRequest,
      blobs: blobs,
      onNotify: _handleIncomingNotify,
    );
  }

  static Future<ItemSyncNode> open({
    required Directory dataDir,
    String? displayName,
    PhysicalPathResolver? paths,
    DateTime Function()? clock,
    SecurityContext? clientSecurityContext,
    bool verifyPeerFingerprint = false,
  }) async {
    await dataDir.create(recursive: true);
    final configStore = await NodeConfigStore.open(dataDir, displayName: displayName);
    final store = SqliteMetadataStore.open(p.join(dataDir.path, 'itemsync.db'));
    final blobs = FileSystemBlobStore(Directory(p.join(dataDir.path, 'blobs')));
    return ItemSyncNode._(
      dataDir: dataDir,
      configStore: configStore,
      store: store,
      blobs: blobs,
      paths: paths ?? PhysicalPathResolver.currentPlatform(),
      clock: clock ?? (() => DateTime.now().toUtc()),
      clientSecurityContext: clientSecurityContext,
      verifyPeerFingerprint: verifyPeerFingerprint,
    );
  }

  NodeConfig get config => configStore.current;

  NodeId get nodeId => config.nodeId;

  DeviceId get deviceId => config.deviceId;

  String get fingerprint => config.fingerprint;

  int get syncPort => _transportServer.port;

  bool get isStarted => _started;

  GroupRuntime? runtimeOf(GroupId groupId) => _runtimes[groupId.value];

  Future<void> start({
    InternetAddress? bindAddress,
    int syncPort = 0,
    SecurityContext? serverSecurityContext,
    bool requireClientCertificate = false,
    bool enableDiscovery = true,
    int discoveryPort = LanDiscovery.defaultPort,
  }) async {
    if (_started) return;
    await _transportServer.start(
      address: bindAddress ?? InternetAddress.anyIPv4,
      port: syncPort,
      securityContext: serverSecurityContext,
      requireClientCertificate: requireClientCertificate,
    );

    for (final group in config.groups) {
      _ensureGroupRecord(group);
      if (group.enabled) {
        await _mountRuntime(group);
      }
    }

    if (enableDiscovery) {
      _discovery = LanDiscovery(port: discoveryPort, onPeer: observePeer);
      await _discovery!.start(_buildAnnouncement());
    }

    _alarmTimer = Timer.periodic(const Duration(seconds: 30), (_) => _checkAlarms());
    _started = true;
  }

  /// 注入或处理局域网发现到的远端节点通告。
  void observePeer(PeerAnnouncement peer) {
    if (peer.nodeId == nodeId) return;
    final now = _clock().toUtc();
    for (final groupId in peer.groupIds) {
      final runtime = _runtimes[groupId.value];
      if (runtime != null) {
        runtime.presence.observe(peer);
      }
      if (configStore.findGroup(groupId) != null) {
        final existing = store
            .findDevicesByGroup(groupId)
            .where((d) => d.deviceId == peer.deviceId)
            .firstOrNull;
        store.upsertDevice(GroupDevice(
          groupId: groupId,
          deviceId: peer.deviceId,
          displayName: peer.displayName,
          certFingerprint: peer.fingerprint,
          lastSeenAt: now,
          knownAt: existing?.knownAt ?? now,
        ));
      }
    }
  }

  /// 生成当前节点广播通告（无启用组时返回 null）。
  PeerAnnouncement? currentAnnouncement({String host = '127.0.0.1'}) {
    final enabledIds = config.groups.where((g) => g.enabled).map((g) => g.id).toSet();
    if (enabledIds.isEmpty || syncPort <= 0) return null;
    return PeerAnnouncement(
      nodeId: nodeId,
      deviceId: deviceId,
      displayName: config.displayName,
      groupIds: enabledIds,
      fingerprint: fingerprint,
      syncPort: syncPort,
      host: host,
    );
  }

  /// 手动或触发器驱动执行单个同步组的双向同步。
  Future<List<SyncRunResult>> syncGroup(GroupId groupId, {TriggerId? triggerId}) async {
    final cfg = configStore.findGroup(groupId);
    if (cfg == null) {
      throw ManagementException(404, 'group not found: ${groupId.value}');
    }
    final runtime = _runtimes[groupId.value];
    if (runtime == null || !cfg.enabled) {
      throw ManagementException(409, 'group is disabled: ${groupId.value}');
    }
    if (runtime.syncing) {
      throw ManagementException(409, 'group is already syncing: ${groupId.value}');
    }

    runtime.syncing = true;
    final results = <SyncRunResult>[];
    try {
      final onlineTrusted = runtime.presence
          .online()
          .where((p) => configStore.isTrusted(groupId, p.peer.deviceId))
          .toList();

      if (onlineTrusted.isEmpty) {
        // 即使当前无在线互信节点，也刷新本地索引以保持版本历史与清单最新
        await runtime.reconciler.reconcile();
        return results;
      }

      for (final presence in onlineTrusted) {
        final peer = presence.peer;
        final runId = SyncRunId(_uuid.v4());
        final startedAt = _clock().toUtc();
        store.insertSyncRun(SyncRun(
          id: runId,
          groupId: groupId,
          triggerId: triggerId,
          sourceNodeId: nodeId,
          state: SyncRunState.running,
          startedAt: startedAt,
        ));

        SocketRemotePeer? remote;
        try {
          remote = await SocketRemotePeer.connect(
            host: peer.host,
            port: peer.syncPort,
            remoteNodeId: peer.nodeId,
            securityContext: _clientSecurityContext,
            expectedServerFingerprint: _verifyPeerFingerprint ? peer.fingerprint : null,
          );
          final result = await runtime.engine.pullOnce(remote);
          results.add(result);
          runtime.lastRun = result;
          runtime.lastRunAt = _clock().toUtc();
          runtime.lastError = null;

          final groupRecord = store.findGroup(groupId);
          final nextClock = (groupRecord?.logicalClock ?? 0) + 1;
          store.updateGroupLogicalClock(groupId, nextClock);

          if (result.pendingPush > 0) {
            await remote.sendNotify(groupId, runId, LogicalClock(nextClock));
          }

          store.insertSyncRun(SyncRun(
            id: runId,
            groupId: groupId,
            triggerId: triggerId,
            sourceNodeId: nodeId,
            state: SyncRunState.completed,
            startedAt: startedAt,
            endedAt: _clock().toUtc(),
            statsJson: jsonEncode(result.toJson()),
          ));
        } catch (err) {
          runtime.lastError = err.toString();
          store.insertSyncRun(SyncRun(
            id: runId,
            groupId: groupId,
            triggerId: triggerId,
            sourceNodeId: nodeId,
            state: SyncRunState.failed,
            startedAt: startedAt,
            endedAt: _clock().toUtc(),
            errorCode: ErrorCode.transferFailed,
          ));
        } finally {
          await remote?.close();
        }
      }
      return results;
    } finally {
      runtime.syncing = false;
    }
  }

  /// 同步所有已启用的同步组。
  Future<List<SyncRunResult>> syncAll() async {
    final all = <SyncRunResult>[];
    for (final group in config.groups) {
      if (!group.enabled) continue;
      final runtime = _runtimes[group.id.value];
      if (runtime == null || runtime.syncing) continue;
      final runs = await syncGroup(group.id);
      all.addAll(runs);
    }
    return all;
  }

  /// 创建新同步组或加入既有同步组后立即挂载运行时并刷新广播。
  Future<void> mountGroup(GroupEntryConfig group) async {
    _ensureGroupRecord(group);
    if (group.enabled) {
      await _mountRuntime(group);
    }
    _refreshDiscovery();
  }

  /// 刷新指定同步组的目录监听（规则增删改后调用）。
  Future<void> refreshWatchers(GroupId groupId) async {
    final runtime = _runtimes[groupId.value];
    if (runtime == null) return;
    await _configureDirectoryWatch(runtime);
  }

  /// 卸载并清理单个同步组的运行时（停用或删除时调用）。
  Future<void> unmountGroup(GroupId groupId) async {
    final runtime = _runtimes.remove(groupId.value);
    if (runtime != null) {
      await runtime.stopWatchers();
    }
    _refreshDiscovery();
  }

  /// 变更根目录后重载运行时并清空该组旧元数据。
  Future<void> reloadGroupRoot(GroupEntryConfig updated) async {
    store.resetGroupSyncState(
      updated.id,
      newRoot: SyncRoot(physicalPath: updated.rootPath, displayName: updated.name),
    );
    await unmountGroup(updated.id);
    if (updated.enabled) {
      await _mountRuntime(updated);
    }
    _refreshDiscovery();
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _alarmTimer?.cancel();
    _alarmTimer = null;
    for (final runtime in _runtimes.values) {
      await runtime.stopWatchers();
    }
    _runtimes.clear();
    await _discovery?.close();
    _discovery = null;
    await _transportServer.close();
    store.close();
  }

  Future<List<ManifestEntry>> _handleManifestRequest(GroupId groupId) async {
    final runtime = _runtimes[groupId.value];
    if (runtime == null) {
      throw StateError('group not active: ${groupId.value}');
    }
    return runtime.reconciler.reconcile();
  }

  void _handleIncomingNotify(GroupId groupId, SyncRunId runId, LogicalClock clock) {
    if (_closed) return;
    final runtime = _runtimes[groupId.value];
    if (runtime == null || runtime.syncing) return;
    unawaited(syncGroup(groupId).catchError((_) => const <SyncRunResult>[]));
  }

  void _ensureGroupRecord(GroupEntryConfig group) {
    final existing = store.findGroup(group.id);
    if (existing == null) {
      store.insertGroup(SyncGroup(
        id: group.id,
        name: group.name,
        logicalClock: 0,
        createdAt: _clock().toUtc(),
        root: SyncRoot(physicalPath: group.rootPath, displayName: group.name),
      ));
    }
  }

  Future<void> _mountRuntime(GroupEntryConfig group) async {
    final old = _runtimes.remove(group.id.value);
    if (old != null) await old.stopWatchers();

    final rootDir = Directory(group.rootPath);
    await rootDir.create(recursive: true);

    final reconciler = LocalReconciler(
      syncRoot: rootDir,
      store: store,
      blobs: blobs,
      groupId: group.id,
      localNode: nodeId,
      paths: paths,
      clock: _clock,
    );
    final applier = LocalApplier(
      syncRoot: rootDir,
      store: store,
      blobs: blobs,
      groupId: group.id,
      localNode: nodeId,
      localDevice: deviceId,
      paths: paths,
      clock: _clock,
    );
    final conflictResolver = ConflictResolver(
      syncRoot: rootDir,
      store: store,
      blobs: blobs,
      groupId: group.id,
      localNode: nodeId,
      paths: paths,
      clock: _clock,
    );
    final versionHistory = VersionHistoryService(
      syncRoot: rootDir,
      store: store,
      blobs: blobs,
      groupId: group.id,
      localNode: nodeId,
      paths: paths,
      clock: _clock,
    );
    final engine = SyncEngine(reconciler: reconciler, applier: applier);
    final presence = PresenceTracker(
      groupId: group.id,
      localNodeId: nodeId,
      clock: _clock,
    );

    final runtime = GroupRuntime(
      config: group,
      reconciler: reconciler,
      applier: applier,
      conflictResolver: conflictResolver,
      versionHistory: versionHistory,
      engine: engine,
      presence: presence,
    );
    _runtimes[group.id.value] = runtime;
    await _configureDirectoryWatch(runtime);
  }

  Future<void> _configureDirectoryWatch(GroupRuntime runtime) async {
    await runtime.stopWatchers();
    final triggers = store.findTriggersByGroup(runtime.config.id);
    final hasDirTrigger = triggers.any((t) => t.enabled && t.type == TriggerType.condition);
    if (!hasDirTrigger) return;

    final dir = Directory(runtime.config.rootPath);
    if (!await dir.exists()) return;
    try {
      runtime.dirWatchSub = dir.watch(recursive: true).listen(
        (_) {
          runtime.dirDebounce?.cancel();
          runtime.dirDebounce = Timer(const Duration(milliseconds: 500), () {
            if (_closed || runtime.syncing) return;
            unawaited(syncGroup(runtime.config.id).catchError((_) => const <SyncRunResult>[]));
          });
        },
        onError: (_) {},
      );
    } on FileSystemException {
      // 不支持目录监听的文件系统静默跳过
    }
  }

  void _checkAlarms() {
    if (_closed) return;
    final nowLocal = DateTime.now();
    final dayName = _weekdayNames[nowLocal.weekday - 1];
    final hhmm = '${nowLocal.hour.toString().padLeft(2, '0')}:${nowLocal.minute.toString().padLeft(2, '0')}';
    final minuteKey = '${nowLocal.year}-${nowLocal.month}-${nowLocal.day} $hhmm';

    for (final runtime in _runtimes.values) {
      if (runtime.syncing) continue;
      final triggers = store.findTriggersByGroup(runtime.config.id);
      for (final trigger in triggers) {
        if (!trigger.enabled || trigger.type != TriggerType.alarm) continue;
        try {
          final parsed = TriggerConfig.decode(trigger.configJson);
          if (parsed is! AlarmTriggerConfig) continue;
          if (!parsed.days.contains(dayName) || parsed.time != hhmm) continue;
          if (_lastAlarmMinute[trigger.id.value] == minuteKey) continue;
          _lastAlarmMinute[trigger.id.value] = minuteKey;
          unawaited(
            syncGroup(runtime.config.id, triggerId: trigger.id)
                .catchError((_) => const <SyncRunResult>[]),
          );
        } catch (_) {}
      }
    }
  }

  PeerAnnouncement? _buildAnnouncement() => currentAnnouncement();

  void _refreshDiscovery() {
    _discovery?.updateAnnouncement(_buildAnnouncement());
  }
}
