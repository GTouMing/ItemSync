import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:itemsync_core/itemsync_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test('NodeIdentity persists ECDSA P-256 cert, signs/verifies, and pins over TLS', () async {
    final tmp = await Directory.systemTemp.createTemp('itemsync-id-');
    try {
      final dirA = Directory(p.join(tmp.path, 'a'));
      final dirB = Directory(p.join(tmp.path, 'b'));
      final idA = await NodeIdentity.loadOrCreate(dirA, commonName: 'itemsync-a');
      final idAReload = await NodeIdentity.loadOrCreate(dirA, commonName: 'itemsync-a');
      expect(idAReload.fingerprint, idA.fingerprint);
      expect(idA.fingerprint, matches(RegExp(r'^[0-9a-f]{64}$')));

      final idB = await NodeIdentity.loadOrCreate(dirB, commonName: 'itemsync-b');
      expect(idB.fingerprint, isNot(idA.fingerprint));

      // 重载后的私钥签名可被证书 DER 中的公钥验证
      final msg = Uint8List.fromList(utf8.encode('itemsync-challenge-payload'));
      final sig = idAReload.sign(msg);
      expect(
        NodeIdentity.verifySignatureWithCertDer(
          certDer: idAReload.certDer,
          message: msg,
          signatureDer: sig,
        ),
        isTrue,
      );
      expect(
        NodeIdentity.verifySignatureWithCertDer(
          certDer: idB.certDer,
          message: msg,
          signatureDer: sig,
        ),
        isFalse,
      );

      // TLS 服务端绑定自签名证书，客户端通过指纹固定建立加密连接
      final server = await SecureServerSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
        idA.createSecurityContext(),
      );
      server.listen((SecureSocket client) {
        client.write('OK');
        client.close();
      });

      final sock = await SecureSocket.connect(
        '127.0.0.1',
        server.port,
        context: idB.createSecurityContext(),
        onBadCertificate: (cert) => certificateFingerprint(cert) == idA.fingerprint,
      );
      expect(sock.peerCertificate, isNotNull);
      expect(certificateFingerprint(sock.peerCertificate!), idA.fingerprint);
      await sock.drain<void>();
      await sock.close();

      // 错误指纹必须被拒绝
      await expectLater(
        SecureSocket.connect(
          '127.0.0.1',
          server.port,
          context: idB.createSecurityContext(),
          onBadCertificate: (cert) => certificateFingerprint(cert) == idB.fingerprint,
        ),
        throwsA(isA<HandshakeException>()),
      );

      await server.close();
    } finally {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    }
  });

  test('inbound TLS server enforces per-group pairwise trust and exposes accurate remoteTrust',
      () async {
    final tmp = await Directory.systemTemp.createTemp('itemsync-trust-');
    final nodeA = await ItemSyncNode.open(dataDir: Directory(p.join(tmp.path, 'dataA')));
    final nodeB = await ItemSyncNode.open(dataDir: Directory(p.join(tmp.path, 'dataB')));
    final backendA = LocalManagementBackend(node: nodeA);
    final backendB = LocalManagementBackend(node: nodeB);

    await nodeA.start(bindAddress: InternetAddress.loopbackIPv4, enableDiscovery: false);
    await nodeB.start(bindAddress: InternetAddress.loopbackIPv4, enableDiscovery: false);

    try {
      expect(nodeA.isTlsEnabled, isTrue);
      expect(nodeB.isTlsEnabled, isTrue);

      final rootA = Directory(p.join(tmp.path, 'rootA'));
      final rootB = Directory(p.join(tmp.path, 'rootB'));
      final groupId = await backendA.createGroup('私密资料', rootA.path);
      await backendB.joinGroup(groupId, '私密资料', rootB.path);

      nodeA.observePeer(nodeB.currentAnnouncement(host: '127.0.0.1')!);
      nodeB.observePeer(nodeA.currentAnnouncement(host: '127.0.0.1')!);

      // 双方均未信任前，remoteTrust 应为 NOT_TRUSTED
      expect((await backendB.devices(groupId)).single.remoteTrust, 'NOT_TRUSTED');

      // 仅 B 单方面信任 A，A 尚未信任 B：A 服务端必须拒绝 B 的同步拉取
      await File(p.join(rootA.path, 'secret.txt')).writeAsString('top secret');
      await backendB.setDeviceTrust(groupId, nodeA.deviceId, true);

      final directPeer = await SocketRemotePeer.connect(
        host: '127.0.0.1',
        port: nodeA.syncPort,
        remoteNodeId: nodeA.nodeId,
        localIdentity: nodeB.identity,
        groupId: groupId,
        expectedServerFingerprint: nodeA.fingerprint,
      );
      try {
        expect(directPeer.remoteTrustsUs, isFalse);
        await expectLater(directPeer.manifest(groupId), throwsA(isA<StateError>()));
      } finally {
        await directPeer.close();
      }

      // 经 syncGroup 也不得拉下未授权文件
      final failedRuns = await backendB.syncGroup(groupId);
      expect(failedRuns, isEmpty);
      expect(await File(p.join(rootB.path, 'secret.txt')).exists(), isFalse);

      // A 开启信任 B 后：B 的 remoteTrust 变为 TRUSTED 且双向同步成功
      await backendA.setDeviceTrust(groupId, nodeB.deviceId, true);
      nodeB.invalidateRemoteTrustCache(groupId);
      expect((await backendB.devices(groupId)).single.remoteTrust, 'TRUSTED');

      final okRuns = await backendB.syncGroup(groupId);
      expect(okRuns, hasLength(1));
      expect(okRuns.single.pulled, 1);
      expect(await File(p.join(rootB.path, 'secret.txt')).readAsString(), 'top secret');

      // 验证 Blob 直接存在 <dataDir>/blobs/<prefix>/<hash>，不存在双层 blobs/blobs/
      expect(await Directory(p.join(tmp.path, 'dataA', 'blobs', 'blobs')).exists(), isFalse);
      expect(await Directory(p.join(tmp.path, 'dataA', 'blobs')).exists(), isTrue);
    } finally {
      await nodeA.close();
      await nodeB.close();
      if (await tmp.exists()) await tmp.delete(recursive: true);
    }
  });

  test('prunes old versions beyond 10 with blob GC and enforces .isignore during applyRemote',
      () async {
    final tmp = await Directory.systemTemp.createTemp('itemsync-gc-');
    final dataDir = await Directory(p.join(tmp.path, 'data')).create(recursive: true);
    final rootDir = await Directory(p.join(tmp.path, 'root')).create(recursive: true);
    final store = SqliteMetadataStore.open(p.join(dataDir.path, 'itemsync.db'));
    final blobs = FileSystemBlobStore(dataDir);
    final group = GroupId.parse('gcgrp001');
    final node = NodeId('node-local');
    var now = DateTime.utc(2026, 12, 1, 0, 0, 0);

    try {
      final reconciler = LocalReconciler(
        syncRoot: rootDir,
        store: store,
        blobs: blobs,
        groupId: group,
        localNode: node,
        clock: () => now = now.add(const Duration(seconds: 1)),
      );
      final target = File(p.join(rootDir.path, 'doc.txt'));
      final hashes = <BlobHash>[];

      // 连续写入 13 个不同版本 -> 仅保留最近 10 个版本，最早 3 个无引用 Blob 自动清理
      for (var i = 1; i <= 13; i++) {
        final content = 'version-$i-content';
        await target.writeAsString(content);
        hashes.add(BlobHash.ofBytes(utf8.encode(content)));
        await reconciler.reconcile();
      }
      // 等待异步 unawaited(blobStore.delete) 落盘
      await Future<void>.delayed(const Duration(milliseconds: 80));

      final item = store.findItem(group, LogicalPath('doc.txt'))!;
      final kept = store.recentVersions(item.id, limit: 20);
      expect(kept, hasLength(10));
      expect(await blobs.exists(hashes[0]), isFalse);
      expect(await blobs.exists(hashes[1]), isFalse);
      expect(await blobs.exists(hashes[2]), isFalse);
      expect(await blobs.exists(hashes.last), isTrue);

      // .isignore 应用阶段二次校验：即使远端发来被忽略路径也不得落地
      await File(p.join(rootDir.path, '.isignore')).writeAsString('*.secret\n');
      final applier = LocalApplier(
        syncRoot: rootDir,
        store: store,
        blobs: blobs,
        groupId: group,
        localNode: node,
        localDevice: DeviceId('dev-local'),
      );
      final secretBytes = Uint8List.fromList(utf8.encode('should-not-write'));
      final applied = await applier.applyRemote(
        ManifestEntry(
          path: LogicalPath('leak.secret'),
          kind: ItemKind.file,
          hash: BlobHash.ofBytes(secretBytes),
          size: secretBytes.length,
          mtime: DateTime.utc(2026, 12, 1),
          vector: VersionVector.empty.increment(NodeId('remote')),
          deleted: false,
        ),
        (_) => Stream.value(secretBytes),
        NodeId('remote'),
      );
      expect(applied, isNull);
      expect(await File(p.join(rootDir.path, 'leak.secret')).exists(), isFalse);
    } finally {
      store.close();
      if (await tmp.exists()) await tmp.delete(recursive: true);
    }
  });
}
