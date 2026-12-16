import 'identities.dart';
import 'version_vector.dart';

enum ItemKind { file, directory }

enum SyncRunState { running, completed, failed }

enum TriggerType { alarm, condition }

enum ErrorCode {
  invalidRequest,
  unauthorized,
  blobNotFound,
  transferFailed,
  unknown,
}

final class SyncRoot {
  final String physicalPath;
  final String? displayName;
  final String? ignoreSnapshot;

  const SyncRoot({
    required this.physicalPath,
    this.displayName,
    this.ignoreSnapshot,
  });

  @override
  bool operator ==(Object other) =>
      other is SyncRoot &&
      other.physicalPath == physicalPath &&
      other.displayName == displayName &&
      other.ignoreSnapshot == ignoreSnapshot;

  @override
  int get hashCode => Object.hash(physicalPath, displayName, ignoreSnapshot);
}

final class SyncGroup {
  final GroupId id;
  final String? name;
  final SyncRoot root;
  final int logicalClock;
  final DateTime createdAt;

  SyncGroup({
    required this.id,
    this.name,
    required this.root,
    this.logicalClock = 0,
    required DateTime createdAt,
  }) : createdAt = createdAt.toUtc();

  @override
  bool operator ==(Object other) =>
      other is SyncGroup &&
      other.id == id &&
      other.name == name &&
      other.root == root &&
      other.logicalClock == logicalClock &&
      other.createdAt == createdAt;

  @override
  int get hashCode => Object.hash(id, name, root, logicalClock, createdAt);
}

final class GroupDevice {
  final GroupId groupId;
  final DeviceId deviceId;
  final String? displayName;
  final String certFingerprint;
  final DateTime? lastSeenAt;
  final DateTime knownAt;

  GroupDevice({
    required this.groupId,
    required this.deviceId,
    this.displayName,
    required this.certFingerprint,
    DateTime? lastSeenAt,
    required DateTime knownAt,
  })  : lastSeenAt = lastSeenAt?.toUtc(),
        knownAt = knownAt.toUtc();

  @override
  bool operator ==(Object other) =>
      other is GroupDevice &&
      other.groupId == groupId &&
      other.deviceId == deviceId &&
      other.displayName == displayName &&
      other.certFingerprint == certFingerprint &&
      other.lastSeenAt == lastSeenAt &&
      other.knownAt == knownAt;

  @override
  int get hashCode =>
      Object.hash(groupId, deviceId, displayName, certFingerprint, lastSeenAt, knownAt);
}

final class Item {
  final ItemId id;
  final GroupId groupId;
  final LogicalPath logicalPath;
  final ItemKind kind;
  final VersionId? currentVersion;
  final VersionVector vector;
  final DateTime? deletedAt;

  Item({
    required this.id,
    required this.groupId,
    required this.logicalPath,
    required this.kind,
    this.currentVersion,
    required this.vector,
    DateTime? deletedAt,
  }) : deletedAt = deletedAt?.toUtc();

  @override
  bool operator ==(Object other) =>
      other is Item &&
      other.id == id &&
      other.groupId == groupId &&
      other.logicalPath == logicalPath &&
      other.kind == kind &&
      other.currentVersion == currentVersion &&
      other.vector == vector &&
      other.deletedAt == deletedAt;

  @override
  int get hashCode =>
      Object.hash(id, groupId, logicalPath, kind, currentVersion, vector, deletedAt);
}

final class FileVersion {
  final VersionId id;
  final ItemId itemId;
  final BlobHash blobHash;
  final int size;
  final DateTime mtime;
  final NodeId sourceNodeId;
  final VersionVector vector;
  final SyncRunId? runId;
  final DateTime createdAt;

  FileVersion({
    required this.id,
    required this.itemId,
    required this.blobHash,
    required this.size,
    required DateTime mtime,
    required this.sourceNodeId,
    required this.vector,
    this.runId,
    required DateTime createdAt,
  })  : mtime = mtime.toUtc(),
        createdAt = createdAt.toUtc();

  @override
  bool operator ==(Object other) =>
      other is FileVersion &&
      other.id == id &&
      other.itemId == itemId &&
      other.blobHash == blobHash &&
      other.size == size &&
      other.mtime == mtime &&
      other.sourceNodeId == sourceNodeId &&
      other.vector == vector &&
      other.runId == runId &&
      other.createdAt == createdAt;

  @override
  int get hashCode =>
      Object.hash(id, itemId, blobHash, size, mtime, sourceNodeId, vector, runId, createdAt);
}

final class Tombstone {
  final ItemId itemId;
  final VersionVector vector;
  final DateTime deletedAt;
  final NodeId sourceNodeId;

  Tombstone({
    required this.itemId,
    required this.vector,
    required DateTime deletedAt,
    required this.sourceNodeId,
  }) : deletedAt = deletedAt.toUtc();

  @override
  bool operator ==(Object other) =>
      other is Tombstone &&
      other.itemId == itemId &&
      other.vector == vector &&
      other.deletedAt == deletedAt &&
      other.sourceNodeId == sourceNodeId;

  @override
  int get hashCode => Object.hash(itemId, vector, deletedAt, sourceNodeId);
}

final class Conflict {
  final ConflictId id;
  final ItemId itemId;
  final VersionId? localVersionId;
  final VersionId? remoteVersionId;
  final VersionVector remoteVector;
  final LogicalPath? copyPath;
  final DateTime detectedAt;
  final DateTime? resolvedAt;

  Conflict({
    required this.id,
    required this.itemId,
    this.localVersionId,
    this.remoteVersionId,
    required this.remoteVector,
    this.copyPath,
    required DateTime detectedAt,
    DateTime? resolvedAt,
  })  : detectedAt = detectedAt.toUtc(),
        resolvedAt = resolvedAt?.toUtc();

  bool get isResolved => resolvedAt != null;

  @override
  bool operator ==(Object other) =>
      other is Conflict &&
      other.id == id &&
      other.itemId == itemId &&
      other.localVersionId == localVersionId &&
      other.remoteVersionId == remoteVersionId &&
      other.remoteVector == remoteVector &&
      other.copyPath == copyPath &&
      other.detectedAt == detectedAt &&
      other.resolvedAt == resolvedAt;

  @override
  int get hashCode => Object.hash(
        id,
        itemId,
        localVersionId,
        remoteVersionId,
        remoteVector,
        copyPath,
        detectedAt,
        resolvedAt,
      );
}

final class Trigger {
  final TriggerId id;
  final GroupId groupId;
  final TriggerType type;
  final String configJson;
  final bool enabled;
  final DateTime? nextFireAt;

  Trigger({
    required this.id,
    required this.groupId,
    required this.type,
    required this.configJson,
    required this.enabled,
    DateTime? nextFireAt,
  }) : nextFireAt = nextFireAt?.toUtc();

  @override
  bool operator ==(Object other) =>
      other is Trigger &&
      other.id == id &&
      other.groupId == groupId &&
      other.type == type &&
      other.configJson == configJson &&
      other.enabled == enabled &&
      other.nextFireAt == nextFireAt;

  @override
  int get hashCode => Object.hash(id, groupId, type, configJson, enabled, nextFireAt);
}

final class SyncRun {
  final SyncRunId id;
  final GroupId groupId;
  final TriggerId? triggerId;
  final NodeId sourceNodeId;
  final SyncRunState state;
  final DateTime startedAt;
  final DateTime? endedAt;
  final String? statsJson;
  final ErrorCode? errorCode;

  SyncRun({
    required this.id,
    required this.groupId,
    this.triggerId,
    required this.sourceNodeId,
    required this.state,
    required DateTime startedAt,
    DateTime? endedAt,
    this.statsJson,
    this.errorCode,
  })  : startedAt = startedAt.toUtc(),
        endedAt = endedAt?.toUtc();

  @override
  bool operator ==(Object other) =>
      other is SyncRun &&
      other.id == id &&
      other.groupId == groupId &&
      other.triggerId == triggerId &&
      other.sourceNodeId == sourceNodeId &&
      other.state == state &&
      other.startedAt == startedAt &&
      other.endedAt == endedAt &&
      other.statsJson == statsJson &&
      other.errorCode == errorCode;

  @override
  int get hashCode => Object.hash(
        id,
        groupId,
        triggerId,
        sourceNodeId,
        state,
        startedAt,
        endedAt,
        statsJson,
        errorCode,
      );
}

final class ManifestEntry {
  final LogicalPath path;
  final ItemKind kind;
  final BlobHash? hash;
  final int size;
  final DateTime mtime;
  final VersionVector vector;
  final bool deleted;

  ManifestEntry({
    required this.path,
    required this.kind,
    this.hash,
    required this.size,
    required DateTime mtime,
    required this.vector,
    required this.deleted,
  }) : mtime = mtime.toUtc();

  @override
  bool operator ==(Object other) =>
      other is ManifestEntry &&
      other.path == path &&
      other.kind == kind &&
      other.hash == hash &&
      other.size == size &&
      other.mtime == mtime &&
      other.vector == vector &&
      other.deleted == deleted;

  @override
  int get hashCode => Object.hash(path, kind, hash, size, mtime, vector, deleted);
}
