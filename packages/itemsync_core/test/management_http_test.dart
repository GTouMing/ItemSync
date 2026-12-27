import 'dart:convert';
import 'dart:io';

import 'package:itemsync_core/itemsync_core.dart';
import 'package:test/test.dart';

final class _FakeBackend implements ManagementBackend {
  String? _passwordHash;
  final Map<String, ManagementGroupRow> _groups = {};
  final Map<String, List<ManagementDeviceRow>> _devices = {};
  final Map<String, List<Map<String, Object?>>> _rules = {};
  String? nextPickedDir = r'C:\SyncRoot';

  @override
  bool get hasLocalPassword => _passwordHash != null;

  @override
  Future<void> setLocalPassword(String password) async {
    _passwordHash = LocalPassword.hash(password, iterations: 1000);
  }

  @override
  Future<bool> verifyLocalPassword(String password) async =>
      _passwordHash != null && LocalPassword.verify(password, _passwordHash!);

  @override
  List<ManagementGroupRow> groups() => _groups.values.toList();

  @override
  Future<GroupId> createGroup(String name, String rootPath) async {
    final id = GroupId.random();
    _groups[id.value] = ManagementGroupRow(id: id.value, name: name, enabled: true);
    _devices[id.value] = [
      const ManagementDeviceRow(
        id: 'dev-peer',
        name: 'Peer',
        presence: 'ONLINE',
        locallyTrusted: false,
        remoteTrust: 'UNKNOWN',
      ),
    ];
    _rules[id.value] = [];
    return id;
  }

  @override
  Future<GroupId> joinGroup(GroupId id, String name, String rootPath) async {
    if (_groups.containsKey(id.value)) throw const ManagementException(409, 'exists');
    _groups[id.value] = ManagementGroupRow(id: id.value, name: name, enabled: true);
    _devices[id.value] = [];
    _rules[id.value] = [];
    return id;
  }

  @override
  Future<String> renameGroup(GroupId id, String newName) async {
    final g = _groups[id.value];
    if (g == null) throw const ManagementException(404, 'missing');
    _groups[id.value] = ManagementGroupRow(id: g.id, name: newName, enabled: g.enabled);
    return newName;
  }

  @override
  Future<Map<String, Object?>> setGroupEnabled(GroupId id, bool enabled) async {
    final g = _groups[id.value];
    if (g == null) throw const ManagementException(404, 'missing');
    _groups[id.value] = ManagementGroupRow(id: g.id, name: g.name, enabled: enabled);
    return {'group': id.value, 'enabled': enabled, 'appliesOnRestart': true};
  }

  @override
  Future<Map<String, Object?>> changeGroupRoot(GroupId id, String newRootPath) async {
    if (!_groups.containsKey(id.value)) throw const ManagementException(404, 'missing');
    return {'group': id.value, 'root': newRootPath, 'appliesOnRestart': true};
  }

  @override
  Future<void> deleteGroup(GroupId id) async {
    if (_groups.remove(id.value) == null) throw const ManagementException(404, 'missing');
    _devices.remove(id.value);
    _rules.remove(id.value);
  }

  @override
  Future<List<ManagementDeviceRow>> devices(GroupId id) async {
    final list = _devices[id.value];
    if (list == null) throw const ManagementException(404, 'missing');
    return list;
  }

  @override
  Future<List<ManagementDeviceRow>> setDeviceTrust(GroupId id, DeviceId deviceId, bool trusted) async {
    final list = _devices[id.value];
    if (list == null) throw const ManagementException(404, 'missing');
    final idx = list.indexWhere((d) => d.id == deviceId.value);
    if (idx < 0) throw const ManagementException(404, 'unknown device');
    final old = list[idx];
    list[idx] = ManagementDeviceRow(
      id: old.id,
      name: old.name,
      presence: old.presence,
      locallyTrusted: trusted,
      remoteTrust: old.remoteTrust,
    );
    return list;
  }

  @override
  Future<Map<String, Object?>> nodeStatus() async => {'running': true};

  @override
  Future<Map<String, Object?>> groupStatus(GroupId id) async {
    if (!_groups.containsKey(id.value)) throw const ManagementException(404, 'missing');
    return {'group': id.value, 'running': true};
  }

  @override
  Future<List<SyncRunResult>> syncGroup(GroupId id) async =>
      const [SyncRunResult(pulled: 1, deleted: 0, conflicts: 0, pendingPush: 0)];

  @override
  Future<List<SyncRunResult>> syncAll() async => const [];

  @override
  List<Map<String, Object?>> openConflicts(GroupId id) => const [];

  @override
  Future<List<Map<String, Object?>>> resolveConflict(
    GroupId id,
    ConflictId conflictId,
    ConflictResolution resolution,
  ) async =>
      const [];

  @override
  List<Map<String, Object?>> historyItems(GroupId id) => const [];

  @override
  List<Map<String, Object?>> versions(GroupId id, ItemId itemId) => const [];

  @override
  Future<List<Map<String, Object?>>> restoreVersion(
    GroupId id,
    ItemId itemId,
    VersionId versionId,
  ) async =>
      const [];

  @override
  List<Map<String, Object?>> rules(GroupId id) => _rules[id.value] ?? const [];

  @override
  Future<List<Map<String, Object?>>> addRule(GroupId id, TriggerConfig config) async {
    final list = _rules[id.value];
    if (list == null) throw const ManagementException(404, 'missing');
    list.add({
      'id': 'rule-${list.length + 1}',
      'enabled': true,
      'kind': config.triggerType.name.toUpperCase(),
      'config': config.toJson(),
      'readable': true,
    });
    return list;
  }

  @override
  Future<List<Map<String, Object?>>> setRuleEnabled(GroupId id, TriggerId ruleId, bool enabled) async {
    final list = _rules[id.value] ?? [];
    for (final r in list) {
      if (r['id'] == ruleId.value) r['enabled'] = enabled;
    }
    return list;
  }

  @override
  Future<List<Map<String, Object?>>> deleteRule(GroupId id, TriggerId ruleId) async {
    _rules[id.value]?.removeWhere((r) => r['id'] == ruleId.value);
    return _rules[id.value] ?? const [];
  }

  @override
  String get dataDirPath => r'C:\ItemSyncData';

  @override
  Future<bool> openDataDir() async => true;

  @override
  Future<String?> pickDirectory() async => nextPickedDir;
}

Future<({int status, String body})> _post(
  HttpClient client,
  Uri origin,
  String path, {
  String body = '',
  String? token,
  bool includeOrigin = true,
}) async {
  final req = await client.postUrl(origin.resolve(path));
  if (includeOrigin) req.headers.set('Origin', origin.toString());
  req.headers.set('Content-Type', 'text/plain;charset=UTF-8');
  if (token != null) req.headers.set('X-ItemSync-Session', token);
  req.write(body);
  final res = await req.close();
  final text = await utf8.decodeStream(res);
  return (status: res.statusCode, body: text);
}

void main() {
  test('LocalPassword hashes and verifies with PBKDF2-HMAC-SHA256', () {
    final hash = LocalPassword.hash('my-secret-pass', iterations: 2000);
    expect(LocalPassword.verify('my-secret-pass', hash), isTrue);
    expect(LocalPassword.verify('wrong-pass', hash), isFalse);
  });

  test('ManagementHttpServer enforces security contract and serves full group lifecycle', () async {
    final backend = _FakeBackend();
    final server = ManagementHttpServer(backend: backend);
    final origin = await server.start();
    final client = HttpClient();

    try {
      // 缺少 Origin 必须拒绝
      expect((await _post(client, origin, '/state', includeOrigin: false)).status, 403);
      expect((await _post(client, origin, '/state')).body, 'setup');

      // 初始化密码获取会话令牌
      final setup = await _post(client, origin, '/setup', body: 'pass123');
      expect(setup.status, 200);
      final token = setup.body;
      expect((await _post(client, origin, '/state')).body, 'locked');

      // 未携带令牌拒绝访问
      expect((await _post(client, origin, '/groups')).status, 401);

      // 选目录 -> 建组 -> 改名 -> 信任切换 -> 加规则 -> 删除组
      expect((await _post(client, origin, '/root/pick', token: token)).status, 202);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final picked = await _post(client, origin, '/root/result', token: token);
      expect(picked.status, 200);
      expect(picked.body, r'C:\SyncRoot');

      final created = await _post(client, origin, '/groups/create', body: 'Work', token: token);
      expect(created.status, 200);
      final gid = created.body;

      final renamed =
          await _post(client, origin, '/groups/$gid/rename', body: 'Office', token: token);
      expect(renamed.status, 200);
      expect(renamed.body, 'Office');

      final trust = await _post(
        client,
        origin,
        '/devices/$gid/dev-peer/trust',
        body: 'true',
        token: token,
      );
      expect(trust.status, 200);
      final trustJson = jsonDecode(trust.body) as Map<String, dynamic>;
      expect((trustJson['devices'] as List).first['locallyTrusted'], isTrue);

      final addedRule = await _post(
        client,
        origin,
        '/rules/$gid/add',
        body: '{"type":"directory"}',
        token: token,
      );
      expect(addedRule.status, 200);
      expect(((jsonDecode(addedRule.body) as Map)['rules'] as List).length, 1);

      final del = await _post(client, origin, '/groups/$gid/delete', token: token);
      expect(del.status, 204);

      // 支持 JSON 直传目录路径建组与改根（无需 /root/pick）
      final directCreate = await _post(
        client,
        origin,
        '/groups/create',
        body: jsonEncode({'name': 'DirectGroup', 'rootPath': r'D:\DirectRoot'}),
        token: token,
      );
      expect(directCreate.status, 200);
      final directGid = directCreate.body;

      final directRoot = await _post(
        client,
        origin,
        '/groups/$directGid/root',
        body: r'D:\DirectRoot2',
        token: token,
      );
      expect(directRoot.status, 200);
      expect(jsonDecode(directRoot.body)['root'], r'D:\DirectRoot2');

      // 主动撤销全部会话后令牌立即失效，可重新解锁
      server.revokeAll();
      expect((await _post(client, origin, '/groups', token: token)).status, 401);
      expect((await _post(client, origin, '/unlock', body: 'pass123')).status, 200);
    } finally {
      client.close(force: true);
      await server.close();
    }
  });
}
