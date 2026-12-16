import 'dart:io';

import 'package:path/path.dart' as p;

import '../domain/identities.dart';
import 'path_codec.dart';

/// 逻辑路径与本机物理文件路径之间的双向映射器。
abstract interface class PhysicalPathResolver {
  String resolve(Directory syncRoot, LogicalPath path);

  LogicalPath toLogical(List<String> relativeSegments);

  static PhysicalPathResolver currentPlatform() =>
      Platform.isWindows ? const WindowsPathResolver() : const PosixPathResolver();
}

final class PosixPathResolver implements PhysicalPathResolver {
  const PosixPathResolver();

  @override
  String resolve(Directory syncRoot, LogicalPath path) =>
      p.joinAll([syncRoot.path, ...path.segments]);

  @override
  LogicalPath toLogical(List<String> relativeSegments) =>
      LogicalPath(relativeSegments.join('/'));
}

final class WindowsPathResolver implements PhysicalPathResolver {
  const WindowsPathResolver();

  @override
  String resolve(Directory syncRoot, LogicalPath path) =>
      p.joinAll([syncRoot.path, ...PathCodec.encodeWindowsSegments(path)]);

  @override
  LogicalPath toLogical(List<String> relativeSegments) =>
      PathCodec.decodeWindowsSegments(relativeSegments);
}
