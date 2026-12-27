import 'package:sqlite3/sqlite3.dart';

import '../domain/identities.dart';
import '../domain/models.dart';
import '../domain/version_vector.dart';

final class ItemPage {
  final List<Item> items;
  final String? nextCursor;

  const ItemPage(this.items, this.nextCursor);
}

/// 基于精简后 9 表 Schema 的 SQLite 元数据存储（对齐 001_init.sql）。
final class SqliteMetadataStore {
  static const List<String> _schemaStatements = [
    '''
    CREATE TABLE IF NOT EXISTS sync_group (
      id              TEXT PRIMARY KEY,
      name            TEXT,
      logical_clock   INTEGER NOT NULL DEFAULT 0,
      created_at      INTEGER NOT NULL,
      physical_path   TEXT NOT NULL DEFAULT '',
      display_name    TEXT,
      ignore_snapshot TEXT
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS group_device (
      group_id         TEXT NOT NULL,
      device_id        TEXT NOT NULL,
      display_name     TEXT,
      cert_fingerprint TEXT NOT NULL,
      last_seen_at     INTEGER,
      known_at         INTEGER NOT NULL,
      PRIMARY KEY (group_id, device_id)
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS item (
      id                 TEXT PRIMARY KEY,
      group_id           TEXT NOT NULL,
      logical_path       TEXT NOT NULL,
      kind               TEXT NOT NULL,
      current_version_id TEXT,
      deleted_at         INTEGER,
      UNIQUE (group_id, logical_path)
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS item_vector (
      group_id     TEXT NOT NULL,
      logical_path TEXT NOT NULL,
      node_id      TEXT NOT NULL,
      counter      INTEGER NOT NULL,
      PRIMARY KEY (group_id, logical_path, node_id)
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS version (
      id             TEXT PRIMARY KEY,
      item_id        TEXT NOT NULL,
      blob_hash      TEXT NOT NULL,
      size           INTEGER NOT NULL,
      mtime          INTEGER NOT NULL,
      source_node_id TEXT NOT NULL,
      vector_json    TEXT NOT NULL,
      run_id         TEXT,
      created_at     INTEGER NOT NULL
    )
    ''',
    'CREATE INDEX IF NOT EXISTS idx_version_item ON version (item_id, created_at DESC)',
    '''
    CREATE TABLE IF NOT EXISTS tombstone (
      item_id        TEXT PRIMARY KEY,
      vector_json    TEXT NOT NULL,
      deleted_at     INTEGER NOT NULL,
      source_node_id TEXT NOT NULL
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS conflict (
      id                TEXT PRIMARY KEY,
      item_id           TEXT NOT NULL,
      local_version_id  TEXT,
      remote_version_id TEXT,
      copy_path         TEXT,
      detected_at       INTEGER NOT NULL,
      resolved_at       INTEGER,
      remote_vector     TEXT
    )
    ''',
    'CREATE INDEX IF NOT EXISTS idx_conflict_open ON conflict (resolved_at, detected_at)',
    '''
    CREATE TABLE IF NOT EXISTS trigger (
      id           TEXT PRIMARY KEY,
      group_id     TEXT NOT NULL,
      type         TEXT NOT NULL,
      config_json  TEXT NOT NULL,
      enabled      INTEGER NOT NULL,
      next_fire_at INTEGER
    )
    ''',
    'CREATE INDEX IF NOT EXISTS idx_trigger_due ON trigger (enabled, next_fire_at)',
    '''
    CREATE TABLE IF NOT EXISTS sync_run (
      id             TEXT PRIMARY KEY,
      group_id       TEXT NOT NULL,
      trigger_id     TEXT,
      source_node_id TEXT NOT NULL,
      state          TEXT NOT NULL,
      started_at     INTEGER NOT NULL,
      ended_at       INTEGER,
      stats_json     TEXT,
      error_code     TEXT
    )
    ''',
    'CREATE INDEX IF NOT EXISTS idx_run_group ON sync_run (group_id, started_at DESC)',
  ];

  final Database _db;
  int _txDepth = 0;

  SqliteMetadataStore._(this._db) {
    _db.execute('PRAGMA journal_mode = WAL');
    _db.execute('PRAGMA synchronous = NORMAL');
    for (final stmt in _schemaStatements) {
      _db.execute(stmt);
    }
  }

  factory SqliteMetadataStore.open(String path) => SqliteMetadataStore._(sqlite3.open(path));

  factory SqliteMetadataStore.inMemory() => SqliteMetadataStore._(sqlite3.openInMemory());

  void close() => _db.dispose();

  T inTransaction<T>(T Function() work) {
    final outer = _txDepth == 0;
    if (outer) _db.execute('BEGIN IMMEDIATE');
    _txDepth++;
    try {
      final result = work();
      _txDepth--;
      if (outer) _db.execute('COMMIT');
      return result;
    } catch (_) {
      _txDepth--;
      if (outer) {
        try {
          _db.execute('ROLLBACK');
        } catch (_) {}
      }
      rethrow;
    }
  }

  // --- sync_group ---

  void insertGroup(SyncGroup group) {
    _db.execute(
      '''INSERT OR REPLACE INTO sync_group
         (id, name, logical_clock, created_at, physical_path, display_name, ignore_snapshot)
         VALUES (?, ?, ?, ?, ?, ?, ?)''',
      [
        group.id.value,
        group.name,
        group.logicalClock,
        group.createdAt.millisecondsSinceEpoch,
        group.root.physicalPath,
        group.root.displayName,
        group.root.ignoreSnapshot,
      ],
    );
  }

  SyncGroup? findGroup(GroupId id) {
    final rows = _db.select('SELECT * FROM sync_group WHERE id = ?', [id.value]);
    return rows.isEmpty ? null : _mapGroup(rows.first);
  }

  List<SyncGroup> findAllGroups() =>
      _db.select('SELECT * FROM sync_group ORDER BY created_at, id').map(_mapGroup).toList();

  void updateGroupLogicalClock(GroupId id, int logicalClock) {
    _db.execute('UPDATE sync_group SET logical_clock = ? WHERE id = ?', [logicalClock, id.value]);
  }

  void updateGroupRoot(GroupId id, SyncRoot root) {
    _db.execute(
      'UPDATE sync_group SET physical_path = ?, display_name = ?, ignore_snapshot = ? WHERE id = ?',
      [root.physicalPath, root.displayName, root.ignoreSnapshot, id.value],
    );
  }

  void deleteGroup(GroupId id) {
    _db.execute('DELETE FROM sync_group WHERE id = ?', [id.value]);
  }

  // --- group_device ---

  void upsertDevice(GroupDevice device) {
    _db.execute(
      '''INSERT OR REPLACE INTO group_device
         (group_id, device_id, display_name, cert_fingerprint, last_seen_at, known_at)
         VALUES (?, ?, ?, ?, ?, ?)''',
      [
        device.groupId.value,
        device.deviceId.value,
        device.displayName,
        device.certFingerprint,
        device.lastSeenAt?.millisecondsSinceEpoch,
        device.knownAt.millisecondsSinceEpoch,
      ],
    );
  }

  List<GroupDevice> findDevicesByGroup(GroupId groupId) => _db
      .select('SELECT * FROM group_device WHERE group_id = ? ORDER BY device_id', [groupId.value])
      .map(_mapDevice)
      .toList();

  void deleteDevicesByGroup(GroupId groupId) {
    _db.execute('DELETE FROM group_device WHERE group_id = ?', [groupId.value]);
  }

  // --- item & item_vector ---

  void upsertItem(Item item) {
    inTransaction(() {
      _db.execute(
        '''INSERT OR REPLACE INTO item
           (id, group_id, logical_path, kind, current_version_id, deleted_at)
           VALUES (?, ?, ?, ?, ?, ?)''',
        [
          item.id.value,
          item.groupId.value,
          item.logicalPath.value,
          item.kind.name.toUpperCase(),
          item.currentVersion?.value,
          item.deletedAt?.millisecondsSinceEpoch,
        ],
      );
      _db.execute(
        'DELETE FROM item_vector WHERE group_id = ? AND logical_path = ?',
        [item.groupId.value, item.logicalPath.value],
      );
      for (final entry in item.vector.toMap().entries) {
        _db.execute(
          '''INSERT INTO item_vector (group_id, logical_path, node_id, counter)
             VALUES (?, ?, ?, ?)''',
          [item.groupId.value, item.logicalPath.value, entry.key, entry.value],
        );
      }
    });
  }

  Item? findItem(GroupId groupId, LogicalPath path) {
    final rows = _db.select(
      'SELECT * FROM item WHERE group_id = ? AND logical_path = ?',
      [groupId.value, path.value],
    );
    if (rows.isEmpty) return null;
    return _mapItem(rows.first, _loadVector(groupId, path));
  }

  Item? findItemById(ItemId id) {
    final rows = _db.select('SELECT * FROM item WHERE id = ?', [id.value]);
    if (rows.isEmpty) return null;
    final row = rows.first;
    final groupId = GroupId.parse(row['group_id'] as String);
    final path = LogicalPath(row['logical_path'] as String);
    return _mapItem(row, _loadVector(groupId, path));
  }

  ItemPage pageItems(GroupId groupId, {String? cursor, int limit = 500}) {
    if (limit <= 0) throw ArgumentError('limit must be positive: $limit');
    final rows = cursor == null
        ? _db.select(
            'SELECT * FROM item WHERE group_id = ? ORDER BY logical_path LIMIT ?',
            [groupId.value, limit],
          )
        : _db.select(
            'SELECT * FROM item WHERE group_id = ? AND logical_path > ? ORDER BY logical_path LIMIT ?',
            [groupId.value, cursor, limit],
          );
    final items = <Item>[];
    for (final row in rows) {
      final path = LogicalPath(row['logical_path'] as String);
      items.add(_mapItem(row, _loadVector(groupId, path)));
    }
    final nextCursor = items.length == limit ? items.last.logicalPath.value : null;
    return ItemPage(items, nextCursor);
  }

  void deleteItem(ItemId id) {
    inTransaction(() {
      final rows = _db.select('SELECT group_id, logical_path FROM item WHERE id = ?', [id.value]);
      if (rows.isEmpty) return;
      final r = rows.first;
      _db.execute(
        'DELETE FROM item_vector WHERE group_id = ? AND logical_path = ?',
        [r['group_id'], r['logical_path']],
      );
      _db.execute('DELETE FROM item WHERE id = ?', [id.value]);
    });
  }

  void deleteItemsByGroup(GroupId groupId) {
    inTransaction(() {
      _db.execute('DELETE FROM item_vector WHERE group_id = ?', [groupId.value]);
      _db.execute('DELETE FROM item WHERE group_id = ?', [groupId.value]);
    });
  }

  // --- version ---

  void insertVersion(FileVersion version) {
    _db.execute(
      '''INSERT OR REPLACE INTO version
         (id, item_id, blob_hash, size, mtime, source_node_id, vector_json, run_id, created_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)''',
      [
        version.id.value,
        version.itemId.value,
        version.blobHash.hex,
        version.size,
        version.mtime.millisecondsSinceEpoch,
        version.sourceNodeId.value,
        version.vector.toJson(),
        version.runId?.value,
        version.createdAt.millisecondsSinceEpoch,
      ],
    );
  }

  FileVersion? findVersion(VersionId id) {
    final rows = _db.select('SELECT * FROM version WHERE id = ?', [id.value]);
    return rows.isEmpty ? null : _mapVersion(rows.first);
  }

  List<FileVersion> recentVersions(ItemId itemId, {int limit = 20}) => _db
      .select(
        'SELECT * FROM version WHERE item_id = ? ORDER BY created_at DESC, id DESC LIMIT ?',
        [itemId.value, limit],
      )
      .map(_mapVersion)
      .toList();

  /// 淘汰单个同步项超出 [keepLatest] 的历史版本，跳过当前版本与未解决冲突引用的版本。
  /// 返回已被删除版本曾引用的候选 Blob 哈希列表（供调用方做引用计数 GC）。
  List<BlobHash> pruneOldVersions(
    ItemId itemId, {
    int keepLatest = 10,
    VersionId? protectedVersionId,
  }) {
    if (keepLatest <= 0) return const [];
    final allRows = _db.select(
      'SELECT id, blob_hash FROM version WHERE item_id = ? ORDER BY created_at DESC, id DESC',
      [itemId.value],
    );
    if (allRows.length <= keepLatest) return const [];

    final protected = <String>{
      if (protectedVersionId != null) protectedVersionId.value,
    };
    final conflictRows = _db.select(
      '''SELECT local_version_id, remote_version_id FROM conflict
         WHERE item_id = ? AND resolved_at IS NULL''',
      [itemId.value],
    );
    for (final r in conflictRows) {
      final lv = r['local_version_id'] as String?;
      final rv = r['remote_version_id'] as String?;
      if (lv != null) protected.add(lv);
      if (rv != null) protected.add(rv);
    }

    final prunedHashes = <BlobHash>[];
    for (var i = keepLatest; i < allRows.length; i++) {
      final verId = allRows[i]['id'] as String;
      if (protected.contains(verId)) continue;
      _db.execute('DELETE FROM version WHERE id = ?', [verId]);
      prunedHashes.add(BlobHash.parse(allRows[i]['blob_hash'] as String));
    }
    return prunedHashes;
  }

  bool isBlobReferenced(BlobHash hash) {
    final rows = _db.select(
      'SELECT 1 FROM version WHERE blob_hash = ? LIMIT 1',
      [hash.hex],
    );
    return rows.isNotEmpty;
  }

  Set<String> referencedBlobHashes() => _db
      .select('SELECT DISTINCT blob_hash FROM version')
      .map((r) => r['blob_hash'] as String)
      .toSet();

  void deleteVersionsByGroup(GroupId groupId) {
    _db.execute(
      'DELETE FROM version WHERE item_id IN (SELECT id FROM item WHERE group_id = ?)',
      [groupId.value],
    );
  }

  // --- tombstone ---

  void upsertTombstone(Tombstone tombstone) {
    _db.execute(
      '''INSERT OR REPLACE INTO tombstone (item_id, vector_json, deleted_at, source_node_id)
         VALUES (?, ?, ?, ?)''',
      [
        tombstone.itemId.value,
        tombstone.vector.toJson(),
        tombstone.deletedAt.millisecondsSinceEpoch,
        tombstone.sourceNodeId.value,
      ],
    );
  }

  Tombstone? findTombstone(ItemId itemId) {
    final rows = _db.select('SELECT * FROM tombstone WHERE item_id = ?', [itemId.value]);
    if (rows.isEmpty) return null;
    final r = rows.first;
    return Tombstone(
      itemId: ItemId(r['item_id'] as String),
      vector: VersionVector.fromJson(r['vector_json'] as String),
      deletedAt: _ts(r['deleted_at'] as int),
      sourceNodeId: NodeId(r['source_node_id'] as String),
    );
  }

  void deleteTombstonesByGroup(GroupId groupId) {
    _db.execute(
      'DELETE FROM tombstone WHERE item_id IN (SELECT id FROM item WHERE group_id = ?)',
      [groupId.value],
    );
  }

  // --- conflict ---

  void insertConflict(Conflict conflict) {
    _db.execute(
      '''INSERT OR REPLACE INTO conflict
         (id, item_id, local_version_id, remote_version_id, copy_path, detected_at, resolved_at, remote_vector)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?)''',
      [
        conflict.id.value,
        conflict.itemId.value,
        conflict.localVersionId?.value,
        conflict.remoteVersionId?.value,
        conflict.copyPath?.value,
        conflict.detectedAt.millisecondsSinceEpoch,
        conflict.resolvedAt?.millisecondsSinceEpoch,
        conflict.remoteVector.toJson(),
      ],
    );
  }

  Conflict? findConflict(ConflictId id) {
    final rows = _db.select('SELECT * FROM conflict WHERE id = ?', [id.value]);
    return rows.isEmpty ? null : _mapConflict(rows.first);
  }

  List<Conflict> openConflicts(GroupId groupId) => _db
      .select(
        '''SELECT c.* FROM conflict c
           JOIN item i ON i.id = c.item_id
           WHERE i.group_id = ? AND c.resolved_at IS NULL
           ORDER BY c.detected_at''',
        [groupId.value],
      )
      .map(_mapConflict)
      .toList();

  void resolveConflict(ConflictId id, DateTime resolvedAt) {
    _db.execute(
      'UPDATE conflict SET resolved_at = ? WHERE id = ?',
      [resolvedAt.toUtc().millisecondsSinceEpoch, id.value],
    );
  }

  void deleteConflictsByGroup(GroupId groupId) {
    _db.execute(
      'DELETE FROM conflict WHERE item_id IN (SELECT id FROM item WHERE group_id = ?)',
      [groupId.value],
    );
  }

  // --- trigger ---

  void upsertTrigger(Trigger trigger) {
    _db.execute(
      '''INSERT OR REPLACE INTO trigger (id, group_id, type, config_json, enabled, next_fire_at)
         VALUES (?, ?, ?, ?, ?, ?)''',
      [
        trigger.id.value,
        trigger.groupId.value,
        trigger.type.name.toUpperCase(),
        trigger.configJson,
        trigger.enabled ? 1 : 0,
        trigger.nextFireAt?.millisecondsSinceEpoch,
      ],
    );
  }

  List<Trigger> findTriggersByGroup(GroupId groupId) => _db
      .select('SELECT * FROM trigger WHERE group_id = ? ORDER BY id', [groupId.value])
      .map(_mapTrigger)
      .toList();

  void deleteTrigger(TriggerId id) {
    _db.execute('DELETE FROM trigger WHERE id = ?', [id.value]);
  }

  void deleteTriggersByGroup(GroupId groupId) {
    _db.execute('DELETE FROM trigger WHERE group_id = ?', [groupId.value]);
  }

  // --- sync_run ---

  void insertSyncRun(SyncRun run) {
    _db.execute(
      '''INSERT OR REPLACE INTO sync_run
         (id, group_id, trigger_id, source_node_id, state, started_at, ended_at, stats_json, error_code)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)''',
      [
        run.id.value,
        run.groupId.value,
        run.triggerId?.value,
        run.sourceNodeId.value,
        run.state.name.toUpperCase(),
        run.startedAt.millisecondsSinceEpoch,
        run.endedAt?.millisecondsSinceEpoch,
        run.statsJson,
        run.errorCode?.name,
      ],
    );
  }

  List<SyncRun> recentSyncRuns(GroupId groupId, {int limit = 10}) => _db
      .select(
        'SELECT * FROM sync_run WHERE group_id = ? ORDER BY started_at DESC LIMIT ?',
        [groupId.value, limit],
      )
      .map(_mapSyncRun)
      .toList();

  void deleteSyncRunsByGroup(GroupId groupId) {
    _db.execute('DELETE FROM sync_run WHERE group_id = ?', [groupId.value]);
  }

  // --- group reset & delete ---

  void resetGroupSyncState(GroupId groupId, {SyncRoot? newRoot}) {
    inTransaction(() {
      deleteVersionsByGroup(groupId);
      deleteTombstonesByGroup(groupId);
      deleteConflictsByGroup(groupId);
      deleteSyncRunsByGroup(groupId);
      deleteItemsByGroup(groupId);
      if (newRoot != null) {
        updateGroupRoot(groupId, newRoot);
      }
    });
  }

  void deleteGroupCompletely(GroupId groupId) {
    inTransaction(() {
      resetGroupSyncState(groupId);
      deleteTriggersByGroup(groupId);
      deleteDevicesByGroup(groupId);
      deleteGroup(groupId);
    });
  }

  // --- helpers ---

  VersionVector _loadVector(GroupId groupId, LogicalPath path) {
    final rows = _db.select(
      'SELECT node_id, counter FROM item_vector WHERE group_id = ? AND logical_path = ?',
      [groupId.value, path.value],
    );
    if (rows.isEmpty) return VersionVector.empty;
    final map = <NodeId, int>{};
    for (final row in rows) {
      map[NodeId(row['node_id'] as String)] = row['counter'] as int;
    }
    return VersionVector.of(map);
  }

  static DateTime _ts(int millis) => DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);

  static SyncGroup _mapGroup(Row r) => SyncGroup(
        id: GroupId.parse(r['id'] as String),
        name: r['name'] as String?,
        logicalClock: r['logical_clock'] as int,
        createdAt: _ts(r['created_at'] as int),
        root: SyncRoot(
          physicalPath: r['physical_path'] as String,
          displayName: r['display_name'] as String?,
          ignoreSnapshot: r['ignore_snapshot'] as String?,
        ),
      );

  static GroupDevice _mapDevice(Row r) => GroupDevice(
        groupId: GroupId.parse(r['group_id'] as String),
        deviceId: DeviceId(r['device_id'] as String),
        displayName: r['display_name'] as String?,
        certFingerprint: r['cert_fingerprint'] as String,
        lastSeenAt: r['last_seen_at'] == null ? null : _ts(r['last_seen_at'] as int),
        knownAt: _ts(r['known_at'] as int),
      );

  static Item _mapItem(Row r, VersionVector vector) => Item(
        id: ItemId(r['id'] as String),
        groupId: GroupId.parse(r['group_id'] as String),
        logicalPath: LogicalPath(r['logical_path'] as String),
        kind: ItemKind.values.byName((r['kind'] as String).toLowerCase()),
        currentVersion: r['current_version_id'] == null
            ? null
            : VersionId(r['current_version_id'] as String),
        vector: vector,
        deletedAt: r['deleted_at'] == null ? null : _ts(r['deleted_at'] as int),
      );

  static FileVersion _mapVersion(Row r) => FileVersion(
        id: VersionId(r['id'] as String),
        itemId: ItemId(r['item_id'] as String),
        blobHash: BlobHash.parse(r['blob_hash'] as String),
        size: r['size'] as int,
        mtime: _ts(r['mtime'] as int),
        sourceNodeId: NodeId(r['source_node_id'] as String),
        vector: VersionVector.fromJson(r['vector_json'] as String),
        runId: r['run_id'] == null ? null : SyncRunId(r['run_id'] as String),
        createdAt: _ts(r['created_at'] as int),
      );

  static Conflict _mapConflict(Row r) => Conflict(
        id: ConflictId(r['id'] as String),
        itemId: ItemId(r['item_id'] as String),
        localVersionId:
            r['local_version_id'] == null ? null : VersionId(r['local_version_id'] as String),
        remoteVersionId:
            r['remote_version_id'] == null ? null : VersionId(r['remote_version_id'] as String),
        copyPath: r['copy_path'] == null ? null : LogicalPath(r['copy_path'] as String),
        detectedAt: _ts(r['detected_at'] as int),
        resolvedAt: r['resolved_at'] == null ? null : _ts(r['resolved_at'] as int),
        remoteVector: r['remote_vector'] == null
            ? VersionVector.empty
            : VersionVector.fromJson(r['remote_vector'] as String),
      );

  static Trigger _mapTrigger(Row r) => Trigger(
        id: TriggerId(r['id'] as String),
        groupId: GroupId.parse(r['group_id'] as String),
        type: TriggerType.values.byName((r['type'] as String).toLowerCase()),
        configJson: r['config_json'] as String,
        enabled: (r['enabled'] as int) != 0,
        nextFireAt: r['next_fire_at'] == null ? null : _ts(r['next_fire_at'] as int),
      );

  static SyncRun _mapSyncRun(Row r) => SyncRun(
        id: SyncRunId(r['id'] as String),
        groupId: GroupId.parse(r['group_id'] as String),
        triggerId: r['trigger_id'] == null ? null : TriggerId(r['trigger_id'] as String),
        sourceNodeId: NodeId(r['source_node_id'] as String),
        state: SyncRunState.values.byName((r['state'] as String).toLowerCase()),
        startedAt: _ts(r['started_at'] as int),
        endedAt: r['ended_at'] == null ? null : _ts(r['ended_at'] as int),
        statsJson: r['stats_json'] as String?,
        errorCode: r['error_code'] == null
            ? null
            : ErrorCode.values.byName(r['error_code'] as String),
      );
}
