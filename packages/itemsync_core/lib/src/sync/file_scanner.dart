import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../domain/identities.dart';
import '../domain/models.dart';
import '../ignore/ignore_rules.dart';
import '../path/physical_path_resolver.dart';

final class ScannedEntry {
  final LogicalPath path;
  final ItemKind kind;
  final BlobHash? hash;
  final int size;
  final DateTime mtime;

  ScannedEntry({
    required this.path,
    required this.kind,
    this.hash,
    required this.size,
    required DateTime mtime,
  }) : mtime = mtime.toUtc();
}

/// 递归扫描同步根目录并应用 `.isignore` 规则。
final class FileScanner {
  final PhysicalPathResolver _resolver;

  FileScanner([PhysicalPathResolver? resolver])
      : _resolver = resolver ?? PhysicalPathResolver.currentPlatform();

  Future<IgnoreRules> loadIgnoreRules(Directory syncRoot) async {
    final ignoreFile = File(p.join(syncRoot.path, IgnoreRules.fileName));
    if (!await ignoreFile.exists()) return IgnoreRules.empty;
    final content = await ignoreFile.readAsString(encoding: utf8);
    return IgnoreRules.parse(const LineSplitter().convert(content));
  }

  Future<List<ScannedEntry>> scan(Directory syncRoot, [IgnoreRules? rules]) async {
    if (!await syncRoot.exists()) return const [];
    final effectiveRules = rules ?? await loadIgnoreRules(syncRoot);
    final results = <ScannedEntry>[];
    await _walk(syncRoot, const [], effectiveRules, results);
    results.sort((a, b) => a.path.compareTo(b.path));
    return List.unmodifiable(results);
  }

  Future<void> _walk(
    Directory dir,
    List<String> relSegments,
    IgnoreRules rules,
    List<ScannedEntry> out,
  ) async {
    final entities = await dir.list(followLinks: false).toList();
    entities.sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
    for (final entity in entities) {
      final name = p.basename(entity.path);
      final nextSegments = [...relSegments, name];
      final LogicalPath logical;
      try {
        logical = _resolver.toLogical(nextSegments);
      } on ArgumentError {
        continue;
      }

      if (entity is Directory) {
        if (rules.isIgnored(logical, isDirectory: true)) continue;
        out.add(ScannedEntry(
          path: logical,
          kind: ItemKind.directory,
          size: 0,
          mtime: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        ));
        await _walk(entity, nextSegments, rules, out);
      } else if (entity is File) {
        if (rules.isIgnored(logical, isDirectory: false)) continue;
        final stat = await entity.stat();
        final hash = await hashFile(entity);
        out.add(ScannedEntry(
          path: logical,
          kind: ItemKind.file,
          hash: hash,
          size: stat.size,
          mtime: stat.modified.toUtc(),
        ));
      }
    }
  }

  static Future<BlobHash> hashFile(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return BlobHash(digest.toString());
  }
}
