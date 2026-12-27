import 'dart:async';

import 'package:uuid/uuid.dart';

import '../domain/identities.dart';
import '../domain/models.dart';
import '../domain/version_vector.dart';
import '../store/blob_store.dart';
import '../store/metadata_store.dart';

/// 封装对 SQLite 元数据存储的原子状态写入（文件版本、目录、删除墓碑与版本保留淘汰）。
final class LocalStateWriter {
  static const int defaultMaxVersionsPerItem = 10;
  static const _uuid = Uuid();

  final SqliteMetadataStore _store;
  final GroupId _groupId;
  final DateTime Function() _clock;
  final BlobStore? _blobs;
  final int _maxVersionsPerItem;

  LocalStateWriter(
    this._store,
    this._groupId, [
    DateTime Function()? clock,
    BlobStore? blobs,
    int maxVersionsPerItem = defaultMaxVersionsPerItem,
  ])  : _clock = clock ?? (() => DateTime.now().toUtc()),
        _blobs = blobs,
        _maxVersionsPerItem = maxVersionsPerItem;

  VersionId? currentVersionId(LogicalPath path) =>
      _store.findItem(_groupId, path)?.currentVersion;

  VersionId recordFile({
    required LogicalPath path,
    required BlobHash hash,
    required int size,
    required DateTime mtime,
    required VersionVector vector,
    required NodeId sourceNode,
    SyncRunId? runId,
  }) {
    final result = _store.inTransaction(() {
      final now = _clock().toUtc();
      final existing = _store.findItem(_groupId, path);
      final itemId = existing?.id ?? ItemId(_uuid.v4());
      final versionId = VersionId(_uuid.v4());

      _store.insertVersion(FileVersion(
        id: versionId,
        itemId: itemId,
        blobHash: hash,
        size: size,
        mtime: mtime,
        sourceNodeId: sourceNode,
        vector: vector,
        runId: runId,
        createdAt: now,
      ));
      _store.upsertItem(Item(
        id: itemId,
        groupId: _groupId,
        logicalPath: path,
        kind: ItemKind.file,
        currentVersion: versionId,
        vector: vector,
      ));
      final pruned = _store.pruneOldVersions(
        itemId,
        keepLatest: _maxVersionsPerItem,
        protectedVersionId: versionId,
      );
      final unreferenced = <BlobHash>[
        for (final candidate in pruned)
          if (!_store.isBlobReferenced(candidate)) candidate,
      ];
      return (versionId: versionId, unreferenced: unreferenced);
    });

    final blobStore = _blobs;
    if (blobStore != null && result.unreferenced.isNotEmpty) {
      for (final orphan in result.unreferenced) {
        unawaited(blobStore.delete(orphan));
      }
    }
    return result.versionId;
  }

  void recordDirectory(LogicalPath path, VersionVector vector) {
    _store.inTransaction(() {
      final existing = _store.findItem(_groupId, path);
      final itemId = existing?.id ?? ItemId(_uuid.v4());
      _store.upsertItem(Item(
        id: itemId,
        groupId: _groupId,
        logicalPath: path,
        kind: ItemKind.directory,
        vector: vector,
      ));
    });
  }

  void recordTombstone({
    required LogicalPath path,
    required ItemKind kind,
    required VersionVector vector,
    required NodeId sourceNode,
  }) {
    _store.inTransaction(() {
      final now = _clock().toUtc();
      final existing = _store.findItem(_groupId, path);
      final itemId = existing?.id ?? ItemId(_uuid.v4());
      _store.upsertTombstone(Tombstone(
        itemId: itemId,
        vector: vector,
        deletedAt: now,
        sourceNodeId: sourceNode,
      ));
      _store.upsertItem(Item(
        id: itemId,
        groupId: _groupId,
        logicalPath: path,
        kind: kind,
        currentVersion: existing?.currentVersion,
        vector: vector,
        deletedAt: now,
      ));
    });
  }
}
