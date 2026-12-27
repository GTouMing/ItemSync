import 'dart:io';

import '../domain/identities.dart';
import '../domain/models.dart';
import '../path/physical_path_resolver.dart';
import '../store/blob_store.dart';
import '../store/metadata_store.dart';
import 'local_state_writer.dart';

final class HistoryItemView {
  final ItemId id;
  final LogicalPath path;

  const HistoryItemView({required this.id, required this.path});
}

/// 文件级 CAS 版本历史查询与恢复服务（ADR-0005）。
final class VersionHistoryService {
  static const int _pageSize = 500;

  final Directory syncRoot;
  final SqliteMetadataStore store;
  final BlobStore blobs;
  final PhysicalPathResolver paths;
  final GroupId groupId;
  final NodeId localNode;
  final LocalStateWriter _writer;

  VersionHistoryService({
    required this.syncRoot,
    required this.store,
    required this.blobs,
    required this.groupId,
    required this.localNode,
    PhysicalPathResolver? paths,
    DateTime Function()? clock,
  })  : paths = paths ?? PhysicalPathResolver.currentPlatform(),
        _writer = LocalStateWriter(store, groupId, clock, blobs);

  List<HistoryItemView> listItems() {
    final result = <HistoryItemView>[];
    String? cursor;
    while (true) {
      final page = store.pageItems(groupId, cursor: cursor, limit: _pageSize);
      for (final item in page.items) {
        if (item.kind == ItemKind.file) {
          result.add(HistoryItemView(id: item.id, path: item.logicalPath));
        }
      }
      cursor = page.nextCursor;
      if (cursor == null) return List.unmodifiable(result);
    }
  }

  List<FileVersion> versions(ItemId itemId, {int limit = 20}) {
    final item = store.findItemById(itemId);
    if (item == null || item.groupId != groupId) {
      throw ArgumentError('item does not belong to group ${groupId.value}: ${itemId.value}');
    }
    return store.recentVersions(itemId, limit: limit);
  }

  Future<VersionId> restore(ItemId itemId, VersionId versionId) async {
    final item = store.findItemById(itemId);
    if (item == null || item.groupId != groupId) {
      throw ArgumentError('item does not belong to group ${groupId.value}: ${itemId.value}');
    }
    final version = store.findVersion(versionId);
    if (version == null || version.itemId != itemId) {
      throw ArgumentError('version not found for item ${itemId.value}: ${versionId.value}');
    }
    if (!await blobs.exists(version.blobHash)) {
      throw FileSystemException('blob missing for version ${versionId.value}', version.blobHash.hex);
    }

    final target = File(paths.resolve(syncRoot, item.logicalPath));
    await target.parent.create(recursive: true);
    final sink = target.openWrite();
    try {
      await sink.addStream(blobs.openRead(version.blobHash));
      await sink.flush();
    } finally {
      await sink.close();
    }
    final stat = await target.stat();
    final nextVector = item.vector.increment(localNode);
    return _writer.recordFile(
      path: item.logicalPath,
      hash: version.blobHash,
      size: stat.size,
      mtime: stat.modified.toUtc(),
      vector: nextVector,
      sourceNode: localNode,
    );
  }
}
