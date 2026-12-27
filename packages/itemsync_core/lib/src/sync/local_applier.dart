import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../domain/identities.dart';
import '../domain/models.dart';
import '../domain/version_vector.dart';
import '../path/physical_path_resolver.dart';
import '../store/blob_store.dart';
import '../store/metadata_store.dart';
import 'file_scanner.dart';
import 'local_state_writer.dart';

typedef BlobFetcher = Stream<List<int>> Function(BlobHash hash);

/// 将远端变更安全落盘（先写临时文件再原子替换），并在并发修改时保留冲突副本。
final class LocalApplier {
  static const _uuid = Uuid();

  final Directory syncRoot;
  final SqliteMetadataStore store;
  final BlobStore blobs;
  final PhysicalPathResolver paths;
  final GroupId groupId;
  final NodeId localNode;
  final DeviceId localDevice;
  final DateTime Function() _clock;
  final FileScanner _scanner;
  final LocalStateWriter _writer;

  LocalApplier({
    required this.syncRoot,
    required this.store,
    required this.blobs,
    required this.groupId,
    required this.localNode,
    required this.localDevice,
    PhysicalPathResolver? paths,
    DateTime Function()? clock,
  })  : paths = paths ?? PhysicalPathResolver.currentPlatform(),
        _clock = clock ?? (() => DateTime.now().toUtc()),
        _scanner = FileScanner(paths),
        _writer = LocalStateWriter(store, groupId, clock, blobs);

  Future<VersionId?> applyRemote(
    ManifestEntry remote,
    BlobFetcher fetcher,
    NodeId sourceNode,
  ) async {
    final rules = await _scanner.loadIgnoreRules(syncRoot);
    if (rules.isIgnored(remote.path, isDirectory: remote.kind == ItemKind.directory)) {
      return null;
    }
    if (remote.deleted) {
      await _applyRemoteDeletion(remote, sourceNode);
      return null;
    }

    final targetPath = paths.resolve(syncRoot, remote.path);
    if (remote.kind == ItemKind.directory) {
      await Directory(targetPath).create(recursive: true);
      _writer.recordDirectory(remote.path, remote.vector);
      return null;
    }

    final expected = remote.hash;
    if (expected == null) {
      throw ArgumentError('remote file entry missing blob hash: ${remote.path}');
    }
    final stored = await blobs.putStream(fetcher(expected));
    if (stored != expected) {
      throw FileSystemException(
        'blob hash mismatch: expected ${expected.hex}, got ${stored.hex}',
        targetPath,
      );
    }

    await _writeAtomically(File(targetPath), expected, remote.mtime);
    return _writer.recordFile(
      path: remote.path,
      hash: expected,
      size: remote.size,
      mtime: remote.mtime,
      vector: remote.vector,
      sourceNode: sourceNode,
    );
  }

  Future<void> resolveConflict(
    ManifestEntry local,
    ManifestEntry remote,
    BlobFetcher fetcher,
    NodeId sourceNode,
  ) async {
    final rules = await _scanner.loadIgnoreRules(syncRoot);
    if (rules.isIgnored(remote.path, isDirectory: remote.kind == ItemKind.directory)) {
      return;
    }
    if (local.deleted && remote.deleted) return;

    if (remote.deleted) {
      _recordConflict(
        path: local.path,
        localVersionId: _writer.currentVersionId(local.path),
        remoteVersionId: null,
        remoteVector: remote.vector,
        copyPath: null,
      );
      return;
    }

    if (local.deleted) {
      final remoteVersion = await applyRemote(remote, fetcher, sourceNode);
      _recordConflict(
        path: remote.path,
        localVersionId: null,
        remoteVersionId: remoteVersion,
        remoteVector: remote.vector,
        copyPath: null,
      );
      return;
    }

    final localVersion = _writer.currentVersionId(local.path);
    final source = File(paths.resolve(syncRoot, local.path));
    final localHash = await FileScanner.hashFile(source);
    final storedLocal = await blobs.putStream(source.openRead());
    if (storedLocal != localHash) {
      throw FileSystemException('local file changed while creating conflict copy', source.path);
    }

    final copyLogical = _conflictCopyPath(local.path, _clock().toUtc());
    final copyFile = File(paths.resolve(syncRoot, copyLogical));
    await _writeAtomically(copyFile, localHash, await source.lastModified());

    final remoteVersion = await applyRemote(remote, fetcher, sourceNode);
    _recordConflict(
      path: local.path,
      localVersionId: localVersion,
      remoteVersionId: remoteVersion,
      remoteVector: remote.vector,
      copyPath: copyLogical,
    );
  }

  Future<void> _applyRemoteDeletion(ManifestEntry remote, NodeId sourceNode) async {
    final targetPath = paths.resolve(syncRoot, remote.path);
    if (remote.kind == ItemKind.directory) {
      final dir = Directory(targetPath);
      if (await dir.exists()) {
        try {
          await dir.delete(recursive: false);
        } on FileSystemException {
          // 忽略非空目录删除失败，保留本地剩余文件
        }
      }
    } else {
      final file = File(targetPath);
      if (await file.exists()) {
        await file.delete();
      }
    }
    _writer.recordTombstone(
      path: remote.path,
      kind: remote.kind,
      vector: remote.vector,
      sourceNode: sourceNode,
    );
  }

  void _recordConflict({
    required LogicalPath path,
    required VersionId? localVersionId,
    required VersionId? remoteVersionId,
    required VersionVector remoteVector,
    required LogicalPath? copyPath,
  }) {
    final item = store.findItem(groupId, path);
    if (item == null) return;
    store.insertConflict(Conflict(
      id: ConflictId(_uuid.v4()),
      itemId: item.id,
      localVersionId: localVersionId,
      remoteVersionId: remoteVersionId,
      remoteVector: remoteVector,
      copyPath: copyPath,
      detectedAt: _clock().toUtc(),
    ));
  }

  LogicalPath _conflictCopyPath(LogicalPath original, DateTime stamp) {
    final y = stamp.year.toString().padLeft(4, '0');
    final mo = stamp.month.toString().padLeft(2, '0');
    final d = stamp.day.toString().padLeft(2, '0');
    final h = stamp.hour.toString().padLeft(2, '0');
    final mi = stamp.minute.toString().padLeft(2, '0');
    final s = stamp.second.toString().padLeft(2, '0');
    final suffix = '.conflict-${localDevice.value}-$y$mo$d-$h$mi$s';

    final name = original.name;
    final dot = name.lastIndexOf('.');
    final newName = dot > 0
        ? '${name.substring(0, dot)}$suffix${name.substring(dot)}'
        : '$name$suffix';
    if (original.segments.length == 1) return LogicalPath(newName);
    final parent = original.segments.sublist(0, original.segments.length - 1).join('/');
    return LogicalPath('$parent/$newName');
  }

  Future<void> _writeAtomically(File target, BlobHash hash, DateTime mtime) async {
    await target.parent.create(recursive: true);
    final tmp = File(p.join(target.parent.path, '.itemsync-${_uuid.v4()}.tmp'));
    try {
      final sink = tmp.openWrite();
      try {
        await sink.addStream(blobs.openRead(hash));
        await sink.flush();
      } finally {
        await sink.close();
      }
      try {
        await tmp.setLastModified(mtime.toUtc());
      } on FileSystemException {
        // 部分文件系统不支持精确 mtime 写入时忽略
      }
      if (await target.exists()) {
        await target.delete();
      }
      await tmp.rename(target.path);
    } catch (_) {
      if (await tmp.exists()) {
        try {
          await tmp.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }
}
