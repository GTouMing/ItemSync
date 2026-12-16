import '../domain/identities.dart';
import '../domain/models.dart';
import 'local_applier.dart';
import 'local_reconciler.dart';
import 'sync_planner.dart';

abstract interface class RemotePeer {
  NodeId get nodeId;

  Future<List<ManifestEntry>> manifest(GroupId groupId);

  Stream<List<int>> openBlob(BlobHash hash);
}

final class SyncRunResult {
  final int pulled;
  final int deleted;
  final int conflicts;
  final int pendingPush;

  const SyncRunResult({
    required this.pulled,
    required this.deleted,
    required this.conflicts,
    required this.pendingPush,
  });

  Map<String, int> toJson() => {
        'pulled': pulled,
        'deleted': deleted,
        'conflicts': conflicts,
        'pendingPush': pendingPush,
      };
}

/// 精简后的全量清单双向同步引擎。
final class SyncEngine {
  final LocalReconciler reconciler;
  final LocalApplier applier;
  final SyncPlanner planner;

  const SyncEngine({
    required this.reconciler,
    required this.applier,
    this.planner = const SyncPlanner(),
  });

  Future<SyncRunResult> pullOnce(RemotePeer peer) async {
    final localEntries = await reconciler.reconcile();
    final local = <LogicalPath, ManifestEntry>{
      for (final entry in localEntries) entry.path: entry,
    };

    final remoteEntries = await peer.manifest(reconciler.groupId);
    final actions = planner.plan(local, remoteEntries);

    var pulled = 0;
    var deleted = 0;
    var conflicts = 0;
    var pendingPush = 0;

    for (final action in actions) {
      switch (action) {
        case PullAction(remote: final entry):
          await applier.applyRemote(entry, peer.openBlob, peer.nodeId);
          pulled++;
        case DeleteLocalAction(remote: final entry):
          await applier.applyRemote(entry, peer.openBlob, peer.nodeId);
          deleted++;
        case ConflictAction(local: final localEntry, remote: final remoteEntry):
          await applier.resolveConflict(localEntry, remoteEntry, peer.openBlob, peer.nodeId);
          conflicts++;
        case PushAction() || DeleteRemoteAction():
          pendingPush++;
        case SkipAction():
          break;
      }
    }

    return SyncRunResult(
      pulled: pulled,
      deleted: deleted,
      conflicts: conflicts,
      pendingPush: pendingPush,
    );
  }
}
