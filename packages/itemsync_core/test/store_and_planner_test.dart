import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:itemsync_core/itemsync_core.dart';
import 'package:test/test.dart';

void main() {
  final t0 = DateTime.utc(2026, 1, 1);
  final groupA = GroupId.parse('group001');
  final groupB = GroupId.parse('group002');
  final nodeA = NodeId('node-a');
  final nodeB = NodeId('node-b');

  group('FileSystemBlobStore', () {
    late Directory tempDir;
    late FileSystemBlobStore blobs;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('itemsync-blobs-');
      blobs = FileSystemBlobStore(tempDir);
    });

    tearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('stores, deduplicates, reads, and deletes blobs', () async {
      final data = Uint8List.fromList(utf8.encode('itemsync-payload'));
      final h1 = await blobs.putBytes(data);
      final h2 = await blobs.putBytes(data);

      expect(h2, h1);
      expect(await blobs.exists(h1), isTrue);
      expect(await blobs.size(h1), data.length);
      expect(await blobs.readBytes(h1), data);

      await blobs.delete(h1);
      expect(await blobs.exists(h1), isFalse);
      expect(await blobs.size(h1), isNull);
    });

    test('handles empty content and cleans temp file on stream failure', () async {
      final emptyHash = await blobs.putBytes(Uint8List(0));
      expect(await blobs.size(emptyHash), 0);

      final failing = Stream<List<int>>.error(const FileSystemException('boom'));
      await expectLater(blobs.putStream(failing), throwsA(isA<FileSystemException>()));
      final tmpDir = Directory('${tempDir.path}${Platform.pathSeparator}tmp');
      if (await tmpDir.exists()) {
        expect(await tmpDir.list().toList(), isEmpty);
      }
    });
  });

  group('SqliteMetadataStore', () {
    late SqliteMetadataStore store;

    setUp(() => store = SqliteMetadataStore.inMemory());
    tearDown(() => store.close());

    test('persists groups, devices, items, vectors, versions, conflicts, triggers, and resets', () {
      store.insertGroup(SyncGroup(
        id: groupA,
        name: 'Work',
        root: const SyncRoot(physicalPath: r'C:\Work'),
        createdAt: t0,
      ));
      store.insertGroup(SyncGroup(
        id: groupB,
        name: 'Home',
        root: const SyncRoot(physicalPath: r'C:\Home'),
        createdAt: t0.add(const Duration(seconds: 1)),
      ));
      expect(store.findAllGroups().map((g) => g.id), [groupA, groupB]);

      final dev = GroupDevice(
        groupId: groupA,
        deviceId: DeviceId('dev-1'),
        displayName: 'Laptop',
        certFingerprint: 'fp-1',
        knownAt: t0,
      );
      store.upsertDevice(dev);
      expect(store.findDevicesByGroup(groupA), [dev]);

      final item = Item(
        id: ItemId('item-1'),
        groupId: groupA,
        logicalPath: LogicalPath('docs/a.txt'),
        kind: ItemKind.file,
        currentVersion: VersionId('ver-1'),
        vector: VersionVector.of({nodeA: 2, nodeB: 1}),
      );
      store.upsertItem(item);
      expect(store.findItem(groupA, item.logicalPath), item);
      expect(store.pageItems(groupA, limit: 1).items, [item]);

      final version = FileVersion(
        id: VersionId('ver-1'),
        itemId: item.id,
        blobHash: BlobHash.ofBytes(utf8.encode('v1')),
        size: 2,
        mtime: t0,
        sourceNodeId: nodeA,
        vector: item.vector,
        createdAt: t0,
      );
      store.insertVersion(version);
      expect(store.recentVersions(item.id), [version]);

      final conflict = Conflict(
        id: ConflictId('conf-1'),
        itemId: item.id,
        localVersionId: version.id,
        remoteVector: VersionVector.of({nodeB: 2}),
        detectedAt: t0,
      );
      store.insertConflict(conflict);
      expect(store.openConflicts(groupA), [conflict]);
      store.resolveConflict(conflict.id, t0.add(const Duration(seconds: 5)));
      expect(store.openConflicts(groupA), isEmpty);

      final trigger = Trigger(
        id: TriggerId('trg-1'),
        groupId: groupA,
        type: TriggerType.condition,
        configJson: '{"type":"directory"}',
        enabled: true,
      );
      store.upsertTrigger(trigger);
      expect(store.findTriggersByGroup(groupA), [trigger]);

      store.resetGroupSyncState(groupA, newRoot: const SyncRoot(physicalPath: r'C:\WorkNew'));
      expect(store.findItemById(item.id), isNull);
      expect(store.recentVersions(item.id), isEmpty);
      expect(store.findTriggersByGroup(groupA), [trigger]);
      expect(store.findDevicesByGroup(groupA), [dev]);
      expect(store.findGroup(groupA)?.root.physicalPath, r'C:\WorkNew');

      store.deleteGroupCompletely(groupA);
      expect(store.findGroup(groupA), isNull);
      expect(store.findTriggersByGroup(groupA), isEmpty);
      expect(store.findDevicesByGroup(groupA), isEmpty);
      expect(store.findGroup(groupB), isNotNull);
    });

    test('rolls back failed transaction', () {
      expect(
        () => store.inTransaction(() {
          store.insertGroup(SyncGroup(
            id: groupA,
            root: const SyncRoot(physicalPath: r'C:\Work'),
            createdAt: t0,
          ));
          throw StateError('abort');
        }),
        throwsStateError,
      );
      expect(store.findGroup(groupA), isNull);
    });
  });

  group('SyncPlanner', () {
    const planner = SyncPlanner();
    final hashA = BlobHash.ofBytes(utf8.encode('a'));
    final hashB = BlobHash.ofBytes(utf8.encode('b'));

    ManifestEntry live(String path, BlobHash hash, VersionVector vec) => ManifestEntry(
          path: LogicalPath(path),
          kind: ItemKind.file,
          hash: hash,
          size: 1,
          mtime: t0,
          vector: vec,
          deleted: false,
        );

    ManifestEntry tomb(String path, VersionVector vec) => ManifestEntry(
          path: LogicalPath(path),
          kind: ItemKind.file,
          size: 0,
          mtime: t0,
          vector: vec,
          deleted: true,
        );

    test('plans pull, push, delete, conflict, and skips equal entries', () {
      final local = <LogicalPath, ManifestEntry>{
        LogicalPath('same.txt'): live('same.txt', hashA, VersionVector.of({nodeA: 1})),
        LogicalPath('local-new.txt'): live('local-new.txt', hashA, VersionVector.of({nodeA: 2})),
        LogicalPath('local-del.txt'): tomb('local-del.txt', VersionVector.of({nodeA: 2})),
        LogicalPath('remote-del.txt'): live('remote-del.txt', hashA, VersionVector.of({nodeA: 1})),
        LogicalPath('conflict.txt'): live('conflict.txt', hashA, VersionVector.of({nodeA: 2})),
      };
      final remote = [
        live('same.txt', hashA, VersionVector.of({nodeA: 1})),
        live('local-new.txt', hashA, VersionVector.of({nodeA: 1})),
        live('local-del.txt', hashA, VersionVector.of({nodeA: 1})),
        tomb('remote-del.txt', VersionVector.of({nodeA: 1, nodeB: 1})),
        live('conflict.txt', hashB, VersionVector.of({nodeB: 2})),
        live('remote-only.txt', hashB, VersionVector.of({nodeB: 1})),
      ];

      final actions = planner.plan(local, remote);
      expect(actions.map((a) => a.path.value), [
        'conflict.txt',
        'local-del.txt',
        'local-new.txt',
        'remote-del.txt',
        'remote-only.txt',
      ]);
      expect(actions[0], isA<ConflictAction>());
      expect(actions[1], isA<DeleteRemoteAction>());
      expect(actions[2], isA<PushAction>());
      expect(actions[3], isA<DeleteLocalAction>());
      expect(actions[4], isA<PullAction>());
    });
  });
}
