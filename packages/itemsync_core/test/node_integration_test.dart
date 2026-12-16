import 'dart:convert';
import 'dart:io';

import 'package:itemsync_core/itemsync_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

Future<({int status, String body})> _post(
  HttpClient client,
  Uri origin,
  String path, {
  String? token,
  String? body,
}) async {
  final req = await client.postUrl(origin.resolve(path));
  req.headers.set('origin', origin.toString());
  if (token != null) req.headers.set('x-itemsync-session', token);
  if (body != null) {
    req.headers.set(HttpHeaders.contentTypeHeader, 'text/plain;charset=UTF-8');
    req.add(utf8.encode(body));
  }
  final res = await req.close();
  final text = await utf8.decoder.bind(res).join();
  return (status: res.statusCode, body: text);
}

void main() {
  late Directory tempRoot;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('itemsync_node_it_');
  });

  tearDown(() async {
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  test('two ItemSyncNode instances sync bidirectionally, track history, and resolve conflicts', () async {
    final dataA = Directory(p.join(tempRoot.path, 'dataA'));
    final dataB = Directory(p.join(tempRoot.path, 'dataB'));
    final rootA = Directory(p.join(tempRoot.path, 'syncA'));
    final rootB = Directory(p.join(tempRoot.path, 'syncB'));

    final nodeA = await ItemSyncNode.open(dataDir: dataA, displayName: 'Desktop-A');
    final nodeB = await ItemSyncNode.open(dataDir: dataB, displayName: 'Phone-B');
    final backendA = LocalManagementBackend(node: nodeA);
    final backendB = LocalManagementBackend(node: nodeB);

    await nodeA.start(bindAddress: InternetAddress.loopbackIPv4, enableDiscovery: false);
    await nodeB.start(bindAddress: InternetAddress.loopbackIPv4, enableDiscovery: false);

    try {
      final groupId = await backendA.createGroup('课程资料', rootA.path);
      await backendB.joinGroup(groupId, '课程资料', rootB.path);

      // 互相注入发现到的在线通告并建立双向信任
      nodeA.observePeer(nodeB.currentAnnouncement(host: '127.0.0.1')!);
      nodeB.observePeer(nodeA.currentAnnouncement(host: '127.0.0.1')!);

      final devicesA = await backendA.devices(groupId);
      expect(devicesA, hasLength(1));
      expect(devicesA.single.presence, 'ONLINE');
      expect(devicesA.single.locallyTrusted, isFalse);

      // 信任前 status 提示 trustWarning
      final statusBeforeTrust = await backendA.groupStatus(groupId);
      expect(statusBeforeTrust['trustWarning'], isTrue);

      await backendA.setDeviceTrust(groupId, nodeB.deviceId, true);
      await backendB.setDeviceTrust(groupId, nodeA.deviceId, true);

      // A 写入文件 -> A 同步会通过 NOTIFY 通知 B 拉取；也可由 B 主动拉取
      final fileA = File(p.join(rootA.path, 'notes', 'readme.txt'));
      await fileA.parent.create(recursive: true);
      await fileA.writeAsString('v1 from A');

      final runsB = await backendB.syncGroup(groupId);
      expect(runsB, hasLength(1));
      expect(runsB.single.pulled, 2); // notes 目录 + notes/readme.txt 文件

      final fileB = File(p.join(rootB.path, 'notes', 'readme.txt'));
      expect(await fileB.exists(), isTrue);
      expect(await fileB.readAsString(), 'v1 from A');

      // B 新建文件后触发 syncGroup -> 通过 NOTIFY 自动通知 A 拉取
      final replyB = File(p.join(rootB.path, 'reply.txt'));
      await replyB.writeAsString('from B via notify');
      final notifyRuns = await backendB.syncGroup(groupId);
      expect(notifyRuns.single.pendingPush, 1);

      final replyA = File(p.join(rootA.path, 'reply.txt'));
      for (var i = 0; i < 40 && !await replyA.exists(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(await replyA.exists(), isTrue);
      expect(await replyA.readAsString(), 'from B via notify');

      // 双方并发修改同一文件 -> 触发冲突副本，再通过 keepLocal 解决
      await fileA.writeAsString('v2 edit on A');
      await fileB.writeAsString('v2 edit on B');

      final conflictRuns = await backendB.syncGroup(groupId);
      expect(conflictRuns.single.conflicts, 1);

      final conflicts = backendB.openConflicts(groupId);
      expect(conflicts, hasLength(1));
      expect(conflicts.single['path'], 'notes/readme.txt');

      final afterResolve = await backendB.resolveConflict(
        groupId,
        ConflictId(conflicts.single['id'] as String),
        ConflictResolution.keepLocal,
      );
      expect(afterResolve, isEmpty);
      expect(await fileB.readAsString(), 'v2 edit on B');

      // 版本历史可查询并可恢复回 v1
      final items = backendB.historyItems(groupId);
      final readmeItem = items.firstWhere((e) => e['path'] == 'notes/readme.txt');
      final itemId = ItemId(readmeItem['id'] as String);
      final versions = backendB.versions(groupId, itemId);
      expect(versions.length, greaterThanOrEqualTo(2));

      final oldestVersionId = VersionId(versions.last['id'] as String);
      await backendB.restoreVersion(groupId, itemId, oldestVersionId);
      expect(await fileB.readAsString(), 'v1 from A');
    } finally {
      await nodeA.close();
      await nodeB.close();
    }
  });

  test('LocalManagementBackend works end-to-end behind ManagementHttpServer and persists config', () async {
    final dataDir = Directory(p.join(tempRoot.path, 'node_http'));
    final syncDir1 = Directory(p.join(tempRoot.path, 'group1'));
    final syncDir2 = Directory(p.join(tempRoot.path, 'group2'));
    var nextPicked = syncDir1.path;

    final node = await ItemSyncNode.open(dataDir: dataDir, displayName: 'HTTP-Host');
    final backend = LocalManagementBackend(
      node: node,
      onPickDirectory: () async => nextPicked,
    );
    final httpServer = ManagementHttpServer(backend: backend);
    await node.start(bindAddress: InternetAddress.loopbackIPv4, enableDiscovery: false);
    final origin = await httpServer.start();
    final client = HttpClient();

    late String groupId;
    late String savedNodeId;

    try {
      savedNodeId = node.nodeId.value;
      expect((await _post(client, origin, '/state')).body, 'setup');

      final setup = await _post(client, origin, '/setup', body: 'my-secret-pass');
      expect(setup.status, 200);
      final token = setup.body;

      // 创建同步组（通过 /root/pick + /root/result + /groups/create）
      expect((await _post(client, origin, '/root/pick', token: token)).status, 202);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect((await _post(client, origin, '/root/result', token: token)).body, syncDir1.path);

      final created = await _post(client, origin, '/groups/create', token: token, body: '作业组');
      expect(created.status, 200);
      groupId = created.body;

      // 规则增删改
      final addDirRule = await _post(
        client,
        origin,
        '/rules/$groupId/add',
        token: token,
        body: '{"type":"directory"}',
      );
      expect(addDirRule.status, 200);
      final rulesPayload = jsonDecode(addDirRule.body) as Map<String, dynamic>;
      final rules = (rulesPayload['rules'] as List).cast<Map<String, dynamic>>();
      expect(rules, hasLength(1));
      expect(rules.single['kind'], 'directory');

      final ruleId = rules.single['id'] as String;
      final toggled = await _post(
        client,
        origin,
        '/rules/$groupId/$ruleId/enabled',
        token: token,
        body: 'false',
      );
      expect(toggled.status, 200);
      expect(((jsonDecode(toggled.body)['rules'] as List).single as Map)['enabled'], isFalse);

      // 嵌套目录校验：尝试用 syncDir1 的子目录再创建新组应失败
      nextPicked = p.join(syncDir1.path, 'nested');
      await _post(client, origin, '/root/pick', token: token);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final nestedCreate = await _post(client, origin, '/groups/create', token: token, body: '重叠组');
      expect(nestedCreate.status, 400);

      // 更换根目录到 syncDir2
      nextPicked = syncDir2.path;
      await _post(client, origin, '/root/pick', token: token);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final rootChanged = await _post(client, origin, '/groups/$groupId/root', token: token);
      expect(rootChanged.status, 200);
      expect(jsonDecode(rootChanged.body)['root'], syncDir2.path);

      // 重命名 & 节点状态
      final renamed = await _post(
        client,
        origin,
        '/groups/$groupId/rename',
        token: token,
        body: '毕业设计',
      );
      expect(renamed.status, 200);
      expect(renamed.body, '毕业设计');

      final statusRes = await _post(client, origin, '/status', token: token);
      expect(statusRes.status, 200);
      expect(jsonDecode(statusRes.body)['nodeId'], savedNodeId);
    } finally {
      client.close(force: true);
      await httpServer.close();
      await node.close();
    }

    // 重启节点后身份、密码哈希和同步组配置均从 config.json 恢复
    final reopened = await ItemSyncNode.open(dataDir: dataDir);
    final reopenedBackend = LocalManagementBackend(node: reopened);
    try {
      expect(reopened.nodeId.value, savedNodeId);
      expect(reopenedBackend.hasLocalPassword, isTrue);
      expect(await reopenedBackend.verifyLocalPassword('my-secret-pass'), isTrue);
      expect(reopenedBackend.groups().single.id, groupId);
      expect(reopenedBackend.groups().single.name, '毕业设计');

      // 删除组保留本地根目录文件
      final keepFile = File(p.join(syncDir2.path, 'keep.txt'));
      await keepFile.writeAsString('do not delete');
      await reopenedBackend.deleteGroup(GroupId.parse(groupId));
      expect(reopenedBackend.groups(), isEmpty);
      expect(await keepFile.exists(), isTrue);
    } finally {
      await reopened.close();
    }
  });
}
