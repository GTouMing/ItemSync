import 'dart:io';

import '../domain/identities.dart';
import '../domain/models.dart';
import '../domain/version_vector.dart';
import '../path/physical_path_resolver.dart';
import '../store/blob_store.dart';
import '../store/metadata_store.dart';
import 'file_scanner.dart';
import 'local_state_writer.dart';

/// 扫描本地同步目录并与 SQLite 元数据对账，返回最新全量清单。
final class LocalReconciler {
  static const int _pageSize = 500;

  final Directory syncRoot;
  final SqliteMetadataStore store;
  final BlobStore blobs;
  final GroupId groupId;
  final NodeId localNode;
  final PhysicalPathResolver paths;
  final FileScanner _scanner;
  final LocalStateWriter _writer;

  LocalReconciler({
    required this.syncRoot,
    required this.store,
    required this.blobs,
    required this.groupId,
    required this.localNode,
    PhysicalPathResolver? paths,
    DateTime Function()? clock,
  })  : paths = paths ?? PhysicalPathResolver.currentPlatform(),
        _scanner = FileScanner(paths),
        _writer = LocalStateWriter(store, groupId, clock, blobs);

  Future<List<ManifestEntry>> reconcile() async {
    final scanned = await _scanner.scan(syncRoot);
    final scannedByPath = <LogicalPath, ScannedEntry>{
      for (final entry in scanned) entry.path: entry,
    };

    final existingItems = _allItems();
    final existingByPath = <LogicalPath, Item>{
      for (final item in existingItems) item.logicalPath: item,
    };

    for (final item in existingItems) {
      if (!scannedByPath.containsKey(item.logicalPath) && item.deletedAt == null) {
        _writer.recordTombstone(
          path: item.logicalPath,
          kind: item.kind,
          vector: item.vector.increment(localNode),
          sourceNode: localNode,
        );
      }
    }

    for (final entry in scanned) {
      final existing = existingByPath[entry.path];
      if (existing != null && existing.deletedAt == null && existing.kind == entry.kind) {
        if (entry.kind == ItemKind.directory) continue;
        final currentVer =
            existing.currentVersion == null ? null : store.findVersion(existing.currentVersion!);
        if (currentVer != null && currentVer.blobHash == entry.hash) {
          continue;
        }
      }

      final nextVector = (existing?.vector ?? VersionVector.empty).increment(localNode);
      if (entry.kind == ItemKind.directory) {
        _writer.recordDirectory(entry.path, nextVector);
      } else {
        final file = File(paths.resolve(syncRoot, entry.path));
        final stored = await blobs.putStream(file.openRead());
        if (stored != entry.hash) {
          throw FileSystemException('file changed while reconciling: ${entry.path}', file.path);
        }
        _writer.recordFile(
          path: entry.path,
          hash: stored,
          size: entry.size,
          mtime: entry.mtime,
          vector: nextVector,
          sourceNode: localNode,
        );
      }
    }

    return manifest();
  }

  List<ManifestEntry> manifest() {
    final entries = <ManifestEntry>[];
    for (final item in _allItems()) {
      final entry = toEntry(item);
      if (entry != null) entries.add(entry);
    }
    return List.unmodifiable(entries);
  }

  ManifestEntry? toEntry(Item item) {
    if (item.deletedAt != null) {
      return ManifestEntry(
        path: item.logicalPath,
        kind: item.kind,
        size: 0,
        mtime: item.deletedAt!,
        vector: item.vector,
        deleted: true,
      );
    }
    if (item.kind == ItemKind.directory) {
      return ManifestEntry(
        path: item.logicalPath,
        kind: ItemKind.directory,
        size: 0,
        mtime: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        vector: item.vector,
        deleted: false,
      );
    }
    if (item.currentVersion == null) return null;
    final current = store.findVersion(item.currentVersion!);
    if (current == null) return null;
    return ManifestEntry(
      path: item.logicalPath,
      kind: ItemKind.file,
      hash: current.blobHash,
      size: current.size,
      mtime: current.mtime,
      vector: item.vector,
      deleted: false,
    );
  }

  List<Item> _allItems() {
    final items = <Item>[];
    String? cursor;
    while (true) {
      final page = store.pageItems(groupId, cursor: cursor, limit: _pageSize);
      items.addAll(page.items);
      cursor = page.nextCursor;
      if (cursor == null) return items;
    }
  }
}
