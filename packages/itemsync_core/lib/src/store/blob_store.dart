import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../domain/identities.dart';

/// 内容寻址（CAS）文件块存储接口。
abstract interface class BlobStore {
  Future<BlobHash> putBytes(Uint8List data);

  Future<BlobHash> putStream(Stream<List<int>> stream);

  Future<bool> exists(BlobHash hash);

  Future<int?> size(BlobHash hash);

  Stream<List<int>> openRead(BlobHash hash);

  Future<Uint8List> readBytes(BlobHash hash);

  Future<void> delete(BlobHash hash);
}

/// 基于本地文件系统的 CAS BlobStore：按哈希前两位分目录，写临时文件后原子重命名。
final class FileSystemBlobStore implements BlobStore {
  static const _uuid = Uuid();

  final Directory _blobsDir;
  final Directory _tmpDir;

  FileSystemBlobStore(Directory dataDir)
      : _blobsDir = Directory(p.join(dataDir.path, 'blobs')),
        _tmpDir = Directory(p.join(dataDir.path, 'tmp'));

  @override
  Future<BlobHash> putBytes(Uint8List data) => putStream(Stream.value(data));

  @override
  Future<BlobHash> putStream(Stream<List<int>> stream) async {
    await _tmpDir.create(recursive: true);
    final tmpFile = File(p.join(_tmpDir.path, 'blob-${_uuid.v4()}.tmp'));
    final sink = tmpFile.openWrite();
    final digestSink = _DigestAccumulator();
    final byteSink = sha256.startChunkedConversion(digestSink);
    try {
      await for (final chunk in stream) {
        byteSink.add(chunk);
        sink.add(chunk);
      }
      byteSink.close();
      await sink.flush();
      await sink.close();

      final hash = BlobHash(digestSink.digest.toString());
      final target = _blobFile(hash);
      if (await target.exists()) {
        await _deleteQuietly(tmpFile);
        return hash;
      }
      await target.parent.create(recursive: true);
      try {
        await tmpFile.rename(target.path);
      } on FileSystemException {
        if (!await target.exists()) rethrow;
        await _deleteQuietly(tmpFile);
      }
      return hash;
    } catch (_) {
      try {
        await sink.close();
      } catch (_) {}
      await _deleteQuietly(tmpFile);
      rethrow;
    }
  }

  @override
  Future<bool> exists(BlobHash hash) => _blobFile(hash).exists();

  @override
  Future<int?> size(BlobHash hash) async {
    final file = _blobFile(hash);
    if (!await file.exists()) return null;
    return file.length();
  }

  @override
  Stream<List<int>> openRead(BlobHash hash) {
    final file = _blobFile(hash);
    if (!file.existsSync()) {
      throw FileSystemException('blob not found: ${hash.hex}', file.path);
    }
    return file.openRead();
  }

  @override
  Future<Uint8List> readBytes(BlobHash hash) async {
    final file = _blobFile(hash);
    if (!await file.exists()) {
      throw FileSystemException('blob not found: ${hash.hex}', file.path);
    }
    return file.readAsBytes();
  }

  @override
  Future<void> delete(BlobHash hash) => _deleteQuietly(_blobFile(hash));

  /// 清理不在 [referencedHashes] 中的无引用 Blob 文件，返回清理文件数。
  Future<int> gcUnreferenced(Set<String> referencedHashes) async {
    if (!await _blobsDir.exists()) return 0;
    var removed = 0;
    await for (final bucket in _blobsDir.list(followLinks: false)) {
      if (bucket is! Directory) continue;
      await for (final entity in bucket.list(followLinks: false)) {
        if (entity is! File) continue;
        final hashHex = p.basename(entity.path);
        if (!referencedHashes.contains(hashHex)) {
          await _deleteQuietly(entity);
          removed++;
        }
      }
    }
    return removed;
  }

  File _blobFile(BlobHash hash) => File(p.join(_blobsDir.path, hash.prefix, hash.hex));

  static Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}

final class _DigestAccumulator implements Sink<Digest> {
  Digest? _digest;

  Digest get digest => _digest!;

  @override
  void add(Digest data) => _digest = data;

  @override
  void close() {}
}
