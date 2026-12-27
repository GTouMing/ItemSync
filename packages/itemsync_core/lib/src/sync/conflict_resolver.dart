import 'dart:io';

import '../domain/identities.dart';
import '../domain/models.dart';
import '../path/physical_path_resolver.dart';
import '../store/blob_store.dart';
import '../store/metadata_store.dart';
import 'file_scanner.dart';
import 'local_state_writer.dart';

enum ConflictResolution { keepLocal, keepRemote, keepBoth }

final class ConflictView {
  final ConflictId id;
  final LogicalPath path;
  final FileVersion? local;
  final FileVersion? remote;
  final LogicalPath? copyPath;
  final DateTime detectedAt;

  const ConflictView({
    required this.id,
    required this.path,
    this.local,
    this.remote,
    this.copyPath,
    required this.detectedAt,
  });
}

/// 冲突列表查询与解决服务（`keepLocal` / `keepRemote` / `keepBoth`）。
final class ConflictResolver {
  final Directory syncRoot;
  final SqliteMetadataStore store;
  final BlobStore blobs;
  final PhysicalPathResolver paths;
  final GroupId groupId;
  final NodeId localNode;
  final DateTime Function() _clock;
  final LocalStateWriter _writer;

  ConflictResolver({
    required this.syncRoot,
    required this.store,
    required this.blobs,
    required this.groupId,
    required this.localNode,
    PhysicalPathResolver? paths,
    DateTime Function()? clock,
  })  : paths = paths ?? PhysicalPathResolver.currentPlatform(),
        _clock = clock ?? (() => DateTime.now().toUtc()),
        _writer = LocalStateWriter(store, groupId, clock, blobs);

  List<ConflictView> open() {
    final views = <ConflictView>[];
    for (final conflict in store.openConflicts(groupId)) {
      final item = store.findItemById(conflict.itemId);
      if (item == null || item.groupId != groupId) continue;
      views.add(ConflictView(
        id: conflict.id,
        path: item.logicalPath,
        local: conflict.localVersionId == null ? null : store.findVersion(conflict.localVersionId!),
        remote:
            conflict.remoteVersionId == null ? null : store.findVersion(conflict.remoteVersionId!),
        copyPath: conflict.copyPath,
        detectedAt: conflict.detectedAt,
      ));
    }
    return List.unmodifiable(views);
  }

  Future<void> resolve(ConflictId id, ConflictResolution resolution) async {
    final conflict = store.findConflict(id);
    if (conflict == null) {
      throw StateError('conflict not found: ${id.value}');
    }
    if (conflict.isResolved) return;

    final item = store.findItemById(conflict.itemId);
    if (item == null || item.groupId != groupId) {
      throw StateError('conflict does not belong to group ${groupId.value}');
    }

    switch (resolution) {
      case ConflictResolution.keepLocal:
        await _keepLocal(conflict, item);
      case ConflictResolution.keepRemote:
        await _keepRemote(conflict, item);
      case ConflictResolution.keepBoth:
        // 两份文件均已留在磁盘上，只需标记冲突已解决
        break;
    }

    store.resolveConflict(id, _clock().toUtc());
  }

  Future<void> _keepLocal(Conflict conflict, Item item) async {
    if (conflict.localVersionId == null) {
      throw StateError('local version is gone: ${conflict.id.value}');
    }
    final previousLocal = store.findVersion(conflict.localVersionId!);
    final baseVector = previousLocal?.vector ?? item.vector;
    final nextVector = baseVector.merge(conflict.remoteVector).increment(localNode);

    final target = File(paths.resolve(syncRoot, item.logicalPath));
    final File source;
    if (conflict.copyPath != null) {
      source = File(paths.resolve(syncRoot, conflict.copyPath!));
      if (!await source.exists()) {
        throw FileSystemException('conflict copy is gone', source.path);
      }
      await target.parent.create(recursive: true);
      await source.copy(target.path);
    } else {
      source = target;
      if (!await target.exists()) {
        throw FileSystemException('local file is gone', target.path);
      }
    }

    final hash = await blobs.putStream(target.openRead());
    final stat = await target.stat();
    _writer.recordFile(
      path: item.logicalPath,
      hash: hash,
      size: stat.size,
      mtime: stat.modified.toUtc(),
      vector: nextVector,
      sourceNode: localNode,
    );
  }

  Future<void> _keepRemote(Conflict conflict, Item item) async {
    if (conflict.remoteVersionId == null) {
      // 远端删除胜出
      final target = File(paths.resolve(syncRoot, item.logicalPath));
      if (await target.exists()) await target.delete();
      final nextVector = item.vector.merge(conflict.remoteVector).increment(localNode);
      _writer.recordTombstone(
        path: item.logicalPath,
        kind: item.kind,
        vector: nextVector,
        sourceNode: localNode,
      );
      return;
    }
    // 远端版本已在冲突检测时写入 target，这里仅确保合并向量前进以便收敛
    final remoteVer = store.findVersion(conflict.remoteVersionId!);
    if (remoteVer != null) {
      final target = File(paths.resolve(syncRoot, item.logicalPath));
      if (await target.exists()) {
        final hash = await FileScanner.hashFile(target);
        final stat = await target.stat();
        final nextVector = item.vector.merge(conflict.remoteVector).increment(localNode);
        _writer.recordFile(
          path: item.logicalPath,
          hash: hash,
          size: stat.size,
          mtime: stat.modified.toUtc(),
          vector: nextVector,
          sourceNode: localNode,
        );
      }
    }
  }
}
