import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../domain/identities.dart';
import '../sync/conflict_resolver.dart';
import '../sync/sync_engine.dart';
import '../sync/trigger_config.dart';

final class ManagementGroupRow {
  final String id;
  final String name;
  final bool enabled;

  const ManagementGroupRow({required this.id, required this.name, required this.enabled});

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'enabled': enabled};
}

final class ManagementDeviceRow {
  final String id;
  final String name;
  final String presence; // ONLINE | OFFLINE | NOT_CHECKED
  final bool locallyTrusted;
  final String remoteTrust; // TRUSTED | NOT_TRUSTED | UNKNOWN

  const ManagementDeviceRow({
    required this.id,
    required this.name,
    required this.presence,
    required this.locallyTrusted,
    required this.remoteTrust,
  });

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'presence': presence,
        'locallyTrusted': locallyTrusted,
        'remoteTrust': remoteTrust,
      };
}

final class ManagementException implements Exception {
  final int statusCode;
  final String message;

  const ManagementException(this.statusCode, this.message);

  @override
  String toString() => 'ManagementException($statusCode: $message)';
}

/// 管理服务业务端口：由 Flutter/桌面/Android 节点实现，供 [ManagementHttpServer] 统一暴露。
abstract interface class ManagementBackend {
  bool get hasLocalPassword;
  Future<void> setLocalPassword(String password);
  Future<bool> verifyLocalPassword(String password);

  List<ManagementGroupRow> groups();
  Future<GroupId> createGroup(String name, String rootPath);
  Future<GroupId> joinGroup(GroupId id, String name, String rootPath);
  Future<String> renameGroup(GroupId id, String newName);
  Future<Map<String, Object?>> setGroupEnabled(GroupId id, bool enabled);
  Future<Map<String, Object?>> changeGroupRoot(GroupId id, String newRootPath);
  Future<void> deleteGroup(GroupId id);

  Future<List<ManagementDeviceRow>> devices(GroupId id);
  Future<List<ManagementDeviceRow>> setDeviceTrust(GroupId id, DeviceId deviceId, bool trusted);

  Future<Map<String, Object?>> nodeStatus();
  Future<Map<String, Object?>> groupStatus(GroupId id);

  Future<List<SyncRunResult>> syncGroup(GroupId id);
  Future<List<SyncRunResult>> syncAll();

  List<Map<String, Object?>> openConflicts(GroupId id);
  Future<List<Map<String, Object?>>> resolveConflict(
    GroupId id,
    ConflictId conflictId,
    ConflictResolution resolution,
  );

  List<Map<String, Object?>> historyItems(GroupId id);
  List<Map<String, Object?>> versions(GroupId id, ItemId itemId);
  Future<List<Map<String, Object?>>> restoreVersion(
    GroupId id,
    ItemId itemId,
    VersionId versionId,
  );

  List<Map<String, Object?>> rules(GroupId id);
  Future<List<Map<String, Object?>>> addRule(GroupId id, TriggerConfig config);
  Future<List<Map<String, Object?>>> setRuleEnabled(GroupId id, TriggerId ruleId, bool enabled);
  Future<List<Map<String, Object?>>> deleteRule(GroupId id, TriggerId ruleId);

  String get dataDirPath;
  Future<bool> openDataDir();

  /// 可选目录选择器（给浏览器/Vue 演示端 `/root/pick` 使用）。
  Future<String?> pickDirectory();
}

/// 严格对齐 `docs/管理接口契约.md` 的纯 Dart 本地回环 HTTP 管理服务。
final class ManagementHttpServer {
  static const Duration _sessionTtl = Duration(minutes: 15);
  static const int _maxSessions = 64;
  static const int _maxGroups = 5;

  static final RegExp _reJoin = RegExp(r'^/groups/join/([a-z0-9]{8})$');
  static final RegExp _reGroupOp =
      RegExp(r'^/groups/([a-z0-9]{8})/(rename|root|enabled|delete|sync)$');
  static final RegExp _reDevices = RegExp(r'^/devices/([a-z0-9]{8})$');
  static final RegExp _reTrust =
      RegExp(r'^/devices/([a-z0-9]{8})/([A-Za-z0-9-]{1,64})/trust$');
  static final RegExp _reStatusGroup = RegExp(r'^/status/([a-z0-9]{8})$');
  static final RegExp _reHistory = RegExp(r'^/history/([a-z0-9]{8})$');
  static final RegExp _reVersions = RegExp(r'^/versions/([a-z0-9]{8})/([^/]{1,64})$');
  static final RegExp _reRestore =
      RegExp(r'^/versions/([a-z0-9]{8})/([^/]{1,64})/([^/]{1,64})/restore$');
  static final RegExp _reRules = RegExp(r'^/rules/([a-z0-9]{8})$');
  static final RegExp _reRulesAdd = RegExp(r'^/rules/([a-z0-9]{8})/add$');
  static final RegExp _reRuleOp =
      RegExp(r'^/rules/([a-z0-9]{8})/([^/]{1,64})/(enabled|delete)$');
  static final RegExp _reConflicts = RegExp(r'^/conflicts/([a-z0-9]{8})$');
  static final RegExp _reConflictResolve =
      RegExp(r'^/conflicts/([a-z0-9]{8})/([^/]{1,64})/resolve$');

  final ManagementBackend _backend;
  final Directory? _staticAssetsDir;
  final DateTime Function() _clock;
  final Random _random = Random.secure();

  final Map<String, DateTime> _sessions = {};
  final Map<String, _PickState> _picks = {};
  DateTime? _nextAuthAttempt;
  HttpServer? _server;

  ManagementHttpServer({
    required ManagementBackend backend,
    Directory? staticAssetsDir,
    DateTime Function()? clock,
  })  : _backend = backend,
        _staticAssetsDir = staticAssetsDir,
        _clock = clock ?? (() => DateTime.now().toUtc());

  int get port => _server?.port ?? 0;

  Uri get origin => Uri.parse('http://127.0.0.1:$port');

  Future<Uri> start({int port = 0}) async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    _server!.listen(_handleRequest);
    return origin;
  }

  void revokeAll() {
    _sessions.clear();
    _picks.clear();
  }

  Future<void> close() async {
    revokeAll();
    await _server?.close(force: true);
    _server = null;
  }

  Future<void> _handleRequest(HttpRequest req) async {
    final res = req.response;
    _setSecurityHeaders(res);
    try {
      final host = req.headers.value(HttpHeaders.hostHeader);
      if (host != origin.authority || req.uri.hasQuery) {
        await _status(res, 403);
        return;
      }

      final path = req.uri.path;
      if (req.method == 'GET') {
        await _serveStatic(res, path);
        return;
      }
      if (req.method != 'POST') {
        await _status(res, 405);
        return;
      }
      if (req.headers.value('origin') != origin.toString()) {
        await _status(res, 403);
        return;
      }

      if (path == '/state') {
        await _sendText(res, _backend.hasLocalPassword ? 'locked' : 'setup');
        return;
      }
      if (path == '/setup' || path == '/unlock') {
        await _handleAuth(req, res, isSetup: path == '/setup');
        return;
      }

      final token = req.headers.value('x-itemsync-session');
      if (!_isValidSession(token)) {
        await _status(res, 401);
        return;
      }

      if (path == '/release') {
        _sessions.remove(token);
        _picks.remove(token);
        await _status(res, 204);
        return;
      }

      await _dispatchAuthorized(req, res, path, token!);
    } on ManagementException catch (e) {
      await _status(res, e.statusCode);
    } on ArgumentError {
      await _status(res, 400);
    } on FormatException {
      await _status(res, 400);
    } catch (_) {
      try {
        await _status(res, 500);
      } catch (_) {}
    }
  }

  Future<void> _handleAuth(HttpRequest req, HttpResponse res, {required bool isSetup}) async {
    if (isSetup && _backend.hasLocalPassword) {
      await _status(res, 409);
      return;
    }
    if (!_isTextPlainUtf8(req)) {
      await _status(res, 415);
      return;
    }
    final now = _clock();
    if (_nextAuthAttempt != null && now.isBefore(_nextAuthAttempt!)) {
      await _status(res, 429);
      return;
    }
    final bytes = await _readBodyBytes(req, maxBytes: 4096);
    if (bytes == null) {
      await _status(res, 413);
      return;
    }
    final password = utf8.decode(bytes);
    if (password.isEmpty) {
      await _status(res, 401);
      return;
    }

    var authorized = false;
    if (isSetup) {
      await _backend.setLocalPassword(password);
      authorized = true;
    } else {
      authorized = await _backend.verifyLocalPassword(password);
    }
    if (!authorized) {
      _nextAuthAttempt = _clock().add(const Duration(seconds: 1));
      await _status(res, 401);
      return;
    }
    _pruneSessions();
    if (_sessions.length >= _maxSessions) {
      await _status(res, 429);
      return;
    }
    final token = _generateToken();
    _sessions[token] = _clock();
    await _sendText(res, token);
  }

  Future<void> _dispatchAuthorized(
    HttpRequest req,
    HttpResponse res,
    String path,
    String token,
  ) async {
    if (path == '/groups') {
      await _sendJson(res, _backend.groups().map((g) => g.toJson()).toList());
      return;
    }
    if (path == '/root/pick') {
      final existing = _picks[token];
      if (existing != null && !existing.done) {
        await _status(res, 409);
        return;
      }
      final state = _PickState();
      _picks[token] = state;
      unawaited(
        _backend.pickDirectory().then((dir) {
          state.path = dir;
          state.done = true;
        }).catchError((Object err) {
          state.error = err;
          state.done = true;
        }),
      );
      await _status(res, 202);
      return;
    }
    if (path == '/root/result') {
      final state = _picks[token];
      if (state == null) {
        await _status(res, 409);
        return;
      }
      if (!state.done) {
        await _status(res, 202);
        return;
      }
      if (state.error != null) {
        _picks.remove(token);
        await _status(res, 500);
        return;
      }
      if (state.path == null) {
        _picks.remove(token);
        await _status(res, 204);
        return;
      }
      await _sendText(res, state.path!);
      return;
    }
    if (path == '/groups/create' || _reJoin.hasMatch(path)) {
      final parsed = await _readGroupCreatePayload(req);
      if (parsed == null) {
        await _status(res, 400);
        return;
      }
      final rootPath = parsed.rootPath ?? _consumePickedPath(token);
      if (rootPath == null || rootPath.isEmpty) {
        await _status(res, 409);
        return;
      }
      if (_backend.groups().length >= _maxGroups) {
        await _status(res, 422);
        return;
      }
      final id = path == '/groups/create'
          ? await _backend.createGroup(parsed.name, rootPath)
          : await _backend.joinGroup(
              GroupId.parse(_reJoin.firstMatch(path)!.group(1)!),
              parsed.name,
              rootPath,
            );
      await _sendText(res, id.value);
      return;
    }
    if (_reGroupOp.hasMatch(path)) {
      final m = _reGroupOp.firstMatch(path)!;
      final groupId = GroupId.parse(m.group(1)!);
      final op = m.group(2)!;
      switch (op) {
        case 'rename':
          if (!_isTextPlainUtf8(req)) {
            await _status(res, 415);
            return;
          }
          final name = await _readValidGroupName(req);
          if (name == null) {
            await _status(res, 400);
            return;
          }
          await _sendText(res, await _backend.renameGroup(groupId, name));
        case 'enabled':
          final flag = await _readBoolText(req, res);
          if (flag == null) return;
          await _sendJson(res, await _backend.setGroupEnabled(groupId, flag));
        case 'root':
          final bytes = await _readBodyBytes(req, maxBytes: 4096);
          final directPath = bytes == null ? '' : utf8.decode(bytes).trim();
          final picked = directPath.isNotEmpty ? directPath : _consumePickedPath(token);
          if (picked == null) {
            await _status(res, 409);
            return;
          }
          await _sendJson(res, await _backend.changeGroupRoot(groupId, picked));
        case 'delete':
          await _backend.deleteGroup(groupId);
          await _status(res, 204);
        case 'sync':
          final runs = await _backend.syncGroup(groupId);
          await _sendJson(res, runs.map((r) => r.toJson()).toList());
      }
      return;
    }
    if (path == '/sync/all') {
      final runs = await _backend.syncAll();
      await _sendJson(res, runs.map((r) => r.toJson()).toList());
      return;
    }
    if (_reDevices.hasMatch(path)) {
      final groupId = GroupId.parse(_reDevices.firstMatch(path)!.group(1)!);
      final rows = await _backend.devices(groupId);
      await _sendJson(res, {'group': groupId.value, 'devices': rows.map((d) => d.toJson()).toList()});
      return;
    }
    if (_reTrust.hasMatch(path)) {
      final flag = await _readBoolText(req, res);
      if (flag == null) return;
      final m = _reTrust.firstMatch(path)!;
      final groupId = GroupId.parse(m.group(1)!);
      final deviceId = DeviceId(m.group(2)!);
      final rows = await _backend.setDeviceTrust(groupId, deviceId, flag);
      await _sendJson(res, {'group': groupId.value, 'devices': rows.map((d) => d.toJson()).toList()});
      return;
    }
    if (path == '/status') {
      await _sendJson(res, await _backend.nodeStatus());
      return;
    }
    if (_reStatusGroup.hasMatch(path)) {
      final groupId = GroupId.parse(_reStatusGroup.firstMatch(path)!.group(1)!);
      await _sendJson(res, await _backend.groupStatus(groupId));
      return;
    }
    if (_reHistory.hasMatch(path)) {
      final groupId = GroupId.parse(_reHistory.firstMatch(path)!.group(1)!);
      await _sendJson(res, {'group': groupId.value, 'items': _backend.historyItems(groupId)});
      return;
    }
    if (_reVersions.hasMatch(path)) {
      final m = _reVersions.firstMatch(path)!;
      final groupId = GroupId.parse(m.group(1)!);
      final itemId = ItemId(m.group(2)!);
      await _sendJson(res, {'group': groupId.value, 'versions': _backend.versions(groupId, itemId)});
      return;
    }
    if (_reRestore.hasMatch(path)) {
      final m = _reRestore.firstMatch(path)!;
      final groupId = GroupId.parse(m.group(1)!);
      final itemId = ItemId(m.group(2)!);
      final versionId = VersionId(m.group(3)!);
      final updated = await _backend.restoreVersion(groupId, itemId, versionId);
      await _sendJson(res, {'group': groupId.value, 'versions': updated});
      return;
    }
    if (_reRules.hasMatch(path)) {
      final groupId = GroupId.parse(_reRules.firstMatch(path)!.group(1)!);
      await _sendJson(res, {'group': groupId.value, 'rules': _backend.rules(groupId)});
      return;
    }
    if (_reRulesAdd.hasMatch(path)) {
      if (!_isTextPlainUtf8(req)) {
        await _status(res, 415);
        return;
      }
      final bytes = await _readBodyBytes(req, maxBytes: 4096);
      if (bytes == null) {
        await _status(res, 413);
        return;
      }
      final config = TriggerConfig.decode(utf8.decode(bytes));
      final groupId = GroupId.parse(_reRulesAdd.firstMatch(path)!.group(1)!);
      await _sendJson(res, {'group': groupId.value, 'rules': await _backend.addRule(groupId, config)});
      return;
    }
    if (_reRuleOp.hasMatch(path)) {
      final m = _reRuleOp.firstMatch(path)!;
      final groupId = GroupId.parse(m.group(1)!);
      final ruleId = TriggerId(m.group(2)!);
      final op = m.group(3)!;
      if (op == 'enabled') {
        final flag = await _readBoolText(req, res);
        if (flag == null) return;
        await _sendJson(
          res,
          {'group': groupId.value, 'rules': await _backend.setRuleEnabled(groupId, ruleId, flag)},
        );
      } else {
        await _sendJson(
          res,
          {'group': groupId.value, 'rules': await _backend.deleteRule(groupId, ruleId)},
        );
      }
      return;
    }
    if (_reConflicts.hasMatch(path)) {
      final groupId = GroupId.parse(_reConflicts.firstMatch(path)!.group(1)!);
      await _sendJson(res, {'group': groupId.value, 'conflicts': _backend.openConflicts(groupId)});
      return;
    }
    if (_reConflictResolve.hasMatch(path)) {
      if (!_isTextPlainUtf8(req)) {
        await _status(res, 415);
        return;
      }
      final bytes = await _readBodyBytes(req, maxBytes: 16);
      if (bytes == null) {
        await _status(res, 400);
        return;
      }
      final resolution = switch (utf8.decode(bytes)) {
        'keep-local' => ConflictResolution.keepLocal,
        'keep-remote' => ConflictResolution.keepRemote,
        'keep-both' => ConflictResolution.keepBoth,
        _ => null,
      };
      if (resolution == null) {
        await _status(res, 400);
        return;
      }
      final m = _reConflictResolve.firstMatch(path)!;
      final groupId = GroupId.parse(m.group(1)!);
      final conflictId = ConflictId(m.group(2)!);
      final remaining = await _backend.resolveConflict(groupId, conflictId, resolution);
      await _sendJson(res, {'group': groupId.value, 'conflicts': remaining});
      return;
    }
    if (path == '/data-dir') {
      await _sendJson(res, {'path': _backend.dataDirPath});
      return;
    }
    if (path == '/data-dir/open') {
      final opened = await _backend.openDataDir();
      await _status(res, opened ? 204 : 501);
      return;
    }

    await _status(res, 404);
  }

  Future<void> _serveStatic(HttpResponse res, String path) async {
    final dir = _staticAssetsDir;
    if (dir == null) {
      await _status(res, 404);
      return;
    }
    final rel = path == '/' ? 'index.html' : path.replaceFirst(RegExp(r'^/+'), '');
    if (rel.contains('..') || rel.contains(r'\')) {
      await _status(res, 403);
      return;
    }
    final file = File(p.join(dir.path, rel));
    if (!await file.exists()) {
      await _status(res, 404);
      return;
    }
    final mime = switch (p.extension(rel).toLowerCase()) {
      '.html' => 'text/html; charset=utf-8',
      '.js' || '.mjs' => 'text/javascript; charset=utf-8',
      '.css' => 'text/css; charset=utf-8',
      '.svg' => 'image/svg+xml',
      '.json' => 'application/json; charset=utf-8',
      _ => 'application/octet-stream',
    };
    final bytes = await file.readAsBytes();
    res.statusCode = 200;
    res.headers.set(HttpHeaders.contentTypeHeader, mime);
    res.headers.contentLength = bytes.length;
    res.add(bytes);
    await res.close();
  }

  String? _consumePickedPath(String token) {
    final state = _picks[token];
    if (state == null || !state.done || state.error != null || state.path == null) {
      return null;
    }
    _picks.remove(token);
    return state.path;
  }

  bool _isValidSession(String? token) {
    if (token == null) return false;
    final issued = _sessions[token];
    if (issued == null) return false;
    if (_clock().difference(issued) >= _sessionTtl) {
      _sessions.remove(token);
      return false;
    }
    return true;
  }

  void _pruneSessions() {
    final now = _clock();
    _sessions.removeWhere((_, issued) => now.difference(issued) >= _sessionTtl);
  }

  String _generateToken() {
    final bytes = Uint8List.fromList(List<int>.generate(32, (_) => _random.nextInt(256)));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  static bool _isTextPlainUtf8(HttpRequest req) {
    final ct = req.headers.value(HttpHeaders.contentTypeHeader);
    return ct != null && ct.toLowerCase().replaceAll(' ', '') == 'text/plain;charset=utf-8';
  }

  static Future<Uint8List?> _readBodyBytes(HttpRequest req, {required int maxBytes}) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in req) {
      if (builder.length + chunk.length > maxBytes) return null;
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  static Future<String?> _readValidGroupName(HttpRequest req) async {
    final bytes = await _readBodyBytes(req, maxBytes: 320);
    if (bytes == null) return null;
    try {
      return _validateGroupName(utf8.decode(bytes));
    } catch (_) {
      return null;
    }
  }

  /// 支持两种建组/入组载荷：
  /// 1. JSON 对象 `{"name": "...", "rootPath": "..."}`（直接传目录路径，免去 `/root/pick`）；
  /// 2. 纯文本组名（配合 `/root/pick` + `/root/result`）。
  static Future<({String name, String? rootPath})?> _readGroupCreatePayload(HttpRequest req) async {
    final bytes = await _readBodyBytes(req, maxBytes: 4096);
    if (bytes == null) return null;
    try {
      final raw = utf8.decode(bytes).trim();
      if (raw.startsWith('{')) {
        final decoded = jsonDecode(raw);
        if (decoded is! Map<String, dynamic>) return null;
        final rawName = decoded['name'];
        if (rawName is! String) return null;
        final name = _validateGroupName(rawName);
        if (name == null) return null;
        final rawRoot = decoded['rootPath'];
        final rootPath = rawRoot is String ? rawRoot.trim() : null;
        return (name: name, rootPath: (rootPath == null || rootPath.isEmpty) ? null : rootPath);
      }
      if (bytes.length > 320) return null;
      final name = _validateGroupName(raw);
      if (name == null) return null;
      return (name: name, rootPath: null);
    } catch (_) {
      return null;
    }
  }

  static String? _validateGroupName(String raw) {
    final name = raw.trim();
    if (name.isEmpty || name.length > 80 || utf8.encode(name).length > 320) return null;
    for (final unit in name.codeUnits) {
      if (unit < 0x20 || unit == 0x7F) return null;
    }
    return name;
  }

  static Future<bool?> _readBoolText(HttpRequest req, HttpResponse res) async {
    if (!_isTextPlainUtf8(req)) {
      await _status(res, 415);
      return null;
    }
    final bytes = await _readBodyBytes(req, maxBytes: 6);
    if (bytes == null) {
      await _status(res, 400);
      return null;
    }
    final raw = utf8.decode(bytes);
    if (raw == 'true') return true;
    if (raw == 'false') return false;
    await _status(res, 400);
    return null;
  }

  static void _setSecurityHeaders(HttpResponse res) {
    res.headers.set('Cache-Control', 'no-store');
    res.headers.set('X-Content-Type-Options', 'nosniff');
    res.headers.set('Referrer-Policy', 'no-referrer');
    res.headers.set(
      'Content-Security-Policy',
      "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; img-src 'self' data:; frame-ancestors 'none'; base-uri 'none'; form-action 'none'",
    );
  }

  static Future<void> _status(HttpResponse res, int code) async {
    res.statusCode = code;
    await res.close();
  }

  static Future<void> _sendText(HttpResponse res, String text) async {
    final bytes = utf8.encode(text);
    res.statusCode = 200;
    res.headers.set(HttpHeaders.contentTypeHeader, 'text/plain; charset=utf-8');
    res.headers.contentLength = bytes.length;
    res.add(bytes);
    await res.close();
  }

  static Future<void> _sendJson(HttpResponse res, Object payload) async {
    final bytes = utf8.encode(jsonEncode(payload));
    res.statusCode = 200;
    res.headers.set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
    res.headers.contentLength = bytes.length;
    res.add(bytes);
    await res.close();
  }
}

final class _PickState {
  bool done = false;
  String? path;
  Object? error;
}
