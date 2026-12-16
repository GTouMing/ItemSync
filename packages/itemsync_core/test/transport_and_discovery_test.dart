import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:itemsync_core/itemsync_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('FrameCodec & FramePayloads', () {
    test('handles split and coalesced TCP chunks across frames', () async {
      final f1 = Frame(FrameType.ping, FramePayloads.encodePing(42));
      final f2 = Frame(
        FrameType.blobChunk,
        FramePayloads.encodeBlobChunk(BlobChunkPayload(
          hash: BlobHash.ofBytes(utf8.encode('abc')),
          offset: 128,
          data: Uint8List.fromList([1, 2, 3, 4]),
        )),
      );
      final combined = Uint8List.fromList([...FrameCodec.encode(f1), ...FrameCodec.encode(f2)]);

      // 按 5 字节故意切碎成半包+粘包流
      Stream<List<int>> fragmented() async* {
        for (var i = 0; i < combined.length; i += 5) {
          yield combined.sublist(i, (i + 5).clamp(0, combined.length));
        }
      }

      final decoded = await FrameCodec.decodeStream(fragmented()).toList();
      expect(decoded.length, 2);
      expect(decoded[0].type, FrameType.ping);
      expect(FramePayloads.decodePing(decoded[0].payload), 42);
      expect(decoded[1].type, FrameType.blobChunk);
      final chunk = FramePayloads.decodeBlobChunk(decoded[1].payload);
      expect(chunk.offset, 128);
      expect(chunk.data, [1, 2, 3, 4]);
    });
  });

  group('SyncTransportServer & SocketRemotePeer', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('itemsync-transport-');
    });

    tearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('pulls manifest and chunked blobs over real sockets into SyncEngine', () async {
      final group = GroupId.parse('group001');
      final rootA = await Directory(p.join(tempDir.path, 'a', 'root')).create(recursive: true);
      final rootB = await Directory(p.join(tempDir.path, 'b', 'root')).create(recursive: true);
      final blobsA = FileSystemBlobStore(Directory(p.join(tempDir.path, 'a', 'data')));
      final blobsB = FileSystemBlobStore(Directory(p.join(tempDir.path, 'b', 'data')));
      final storeA = SqliteMetadataStore.inMemory();
      final storeB = SqliteMetadataStore.inMemory();

      final largeContent = List.filled(200000, 'X').join(); // > 64KB, forces multi-chunk transfer
      await File(p.join(rootA.path, 'big.txt')).writeAsString(largeContent);

      final reconcilerA = LocalReconciler(
        syncRoot: rootA,
        store: storeA,
        blobs: blobsA,
        groupId: group,
        localNode: NodeId('node-a'),
      );
      final reconcilerB = LocalReconciler(
        syncRoot: rootB,
        store: storeB,
        blobs: blobsB,
        groupId: group,
        localNode: NodeId('node-b'),
      );
      final applierB = LocalApplier(
        syncRoot: rootB,
        store: storeB,
        blobs: blobsB,
        groupId: group,
        localNode: NodeId('node-b'),
        localDevice: DeviceId('dev-b'),
      );
      final engineB = SyncEngine(reconciler: reconcilerB, applier: applierB);

      final notified = Completer<GroupId>();
      final server = SyncTransportServer(
        manifests: (_) => reconcilerA.reconcile(),
        blobs: blobsA,
        onNotify: (g, _, __) {
          if (!notified.isCompleted) notified.complete(g);
        },
      );
      final port = await server.start();
      final peer = await SocketRemotePeer.connect(
        host: '127.0.0.1',
        port: port,
        remoteNodeId: NodeId('node-a'),
      );

      try {
        final result = await engineB.pullOnce(peer);
        expect(result.pulled, 1);
        expect(await File(p.join(rootB.path, 'big.txt')).readAsString(), largeContent);

        await peer.sendNotify(group, SyncRunId('run-1'), LogicalClock.zero.tick());
        expect(await notified.future.timeout(const Duration(seconds: 5)), group);
      } finally {
        await peer.close();
        await server.close();
        storeA.close();
        storeB.close();
      }
    });
  });

  group('PresenceTracker & TriggerConfig', () {
    test('tracks same-group peers and expires stale entries', () {
      var now = DateTime.utc(2026, 6, 1, 0, 0, 0);
      final g1 = GroupId.parse('group001');
      final g2 = GroupId.parse('group002');
      final tracker = PresenceTracker(
        groupId: g1,
        localNodeId: NodeId('self'),
        ttl: const Duration(seconds: 10),
        clock: () => now,
      );

      final p1 = PeerAnnouncement(
        nodeId: NodeId('other'),
        deviceId: DeviceId('dev-other'),
        displayName: 'Phone',
        groupIds: {g1, g2},
        fingerprint: 'fp-1',
        syncPort: 47800,
        host: '192.168.1.10',
      );
      final parsed = PeerAnnouncement.tryParse(jsonEncode(p1.toJson()), '192.168.1.10');
      expect(parsed, isNotNull);
      tracker.observe(parsed!);
      expect(tracker.online().length, 1);

      now = now.add(const Duration(seconds: 15));
      expect(tracker.online(), isEmpty);
    });

    test('round-trips directory and alarm triggers and rejects process type', () {
      const dir = DirectoryTriggerConfig();
      expect(TriggerConfig.decode(dir.encode()), dir);

      final alarm = AlarmTriggerConfig(
        days: {'MONDAY', 'FRIDAY'},
        time: '23:30',
        zone: 'Asia/Shanghai',
      );
      expect(TriggerConfig.decode(alarm.encode()), alarm);
      expect(
        () => TriggerConfig.decode('{"type":"process","executables":["a.exe"]}'),
        throwsFormatException,
      );
    });
  });
}
