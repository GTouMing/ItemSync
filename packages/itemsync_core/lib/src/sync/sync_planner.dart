import '../domain/identities.dart';
import '../domain/models.dart';
import '../domain/version_vector.dart';

sealed class SyncAction {
  LogicalPath get path;
}

final class PullAction extends SyncAction {
  final ManifestEntry remote;
  PullAction(this.remote);
  @override
  LogicalPath get path => remote.path;
}

final class PushAction extends SyncAction {
  final ManifestEntry local;
  PushAction(this.local);
  @override
  LogicalPath get path => local.path;
}

final class DeleteLocalAction extends SyncAction {
  final ManifestEntry remote;
  DeleteLocalAction(this.remote);
  @override
  LogicalPath get path => remote.path;
}

final class DeleteRemoteAction extends SyncAction {
  final ManifestEntry local;
  DeleteRemoteAction(this.local);
  @override
  LogicalPath get path => local.path;
}

final class ConflictAction extends SyncAction {
  final ManifestEntry local;
  final ManifestEntry remote;
  ConflictAction(this.local, this.remote);
  @override
  LogicalPath get path => local.path;
}

final class SkipAction extends SyncAction {
  @override
  final LogicalPath path;
  SkipAction(this.path);
}

/// 全量清单双向同步规划器（对齐精简后的 SyncPlanner）。
final class SyncPlanner {
  const SyncPlanner();

  SyncAction decide(ManifestEntry? local, ManifestEntry? remote) {
    if (local == null && remote == null) {
      throw ArgumentError('at least one entry is required');
    }
    if (local == null) return PullAction(remote!);
    if (remote == null) return PushAction(local);

    return switch (remote.vector.compare(local.vector)) {
      VectorOrder.after => remote.deleted ? DeleteLocalAction(remote) : PullAction(remote),
      VectorOrder.before => local.deleted ? DeleteRemoteAction(local) : PushAction(local),
      VectorOrder.equal => SkipAction(local.path),
      VectorOrder.concurrent => ConflictAction(local, remote),
    };
  }

  List<SyncAction> plan(
    Map<LogicalPath, ManifestEntry> local,
    Iterable<ManifestEntry> remoteEntries,
  ) {
    final remote = <LogicalPath, ManifestEntry>{};
    for (final entry in remoteEntries) {
      if (remote.containsKey(entry.path)) {
        throw ArgumentError('duplicate remote entry: ${entry.path}');
      }
      remote[entry.path] = entry;
    }

    final allPaths = <LogicalPath>{...local.keys, ...remote.keys}.toList()..sort();
    final actions = <SyncAction>[];
    for (final path in allPaths) {
      final action = decide(local[path], remote[path]);
      if (action is! SkipAction) {
        actions.add(action);
      }
    }
    return List.unmodifiable(actions);
  }
}
