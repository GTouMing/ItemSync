import 'package:flutter/foundation.dart';
import 'package:itemsync_core/itemsync_core.dart';

/// Flutter 主交互端状态控制器，直接调用 [ManagementBackend]（无额外 HTTP 跳转开销）。
final class AppController extends ChangeNotifier {
  final ManagementBackend backend;
  final Uri? managementHttpOrigin;

  bool _unlocked = false;
  bool _busy = false;
  String? _errorMessage;
  String? _statusMessage;

  List<ManagementGroupRow> _groups = const [];
  String? _selectedGroupId;
  Map<String, Object?>? _nodeStatus;
  Map<String, Object?>? _groupStatus;
  List<ManagementDeviceRow> _devices = const [];
  List<Map<String, Object?>> _conflicts = const [];
  List<Map<String, Object?>> _historyItems = const [];
  List<Map<String, Object?>> _rules = const [];

  AppController({
    required this.backend,
    this.managementHttpOrigin,
  });

  bool get needsSetup => !backend.hasLocalPassword;
  bool get unlocked => _unlocked;
  bool get busy => _busy;
  String? get errorMessage => _errorMessage;
  String? get statusMessage => _statusMessage;

  List<ManagementGroupRow> get groups => _groups;
  String? get selectedGroupId => _selectedGroupId;
  ManagementGroupRow? get selectedGroup {
    for (final g in _groups) {
      if (g.id == _selectedGroupId) return g;
    }
    return null;
  }

  Map<String, Object?>? get nodeStatus => _nodeStatus;
  Map<String, Object?>? get groupStatus => _groupStatus;
  List<ManagementDeviceRow> get devices => _devices;
  List<Map<String, Object?>> get conflicts => _conflicts;
  List<Map<String, Object?>> get historyItems => _historyItems;
  List<Map<String, Object?>> get rules => _rules;

  String get dataDirPath => backend.dataDirPath;

  void clearMessages() {
    _errorMessage = null;
    _statusMessage = null;
    notifyListeners();
  }

  Future<bool> setupPassword(String password) async {
    if (password.trim().isEmpty) {
      _errorMessage = '密码不能为空';
      notifyListeners();
      return false;
    }
    return _runGuard(() async {
      await backend.setLocalPassword(password);
      _unlocked = true;
      _statusMessage = '已设置本机密码并解锁';
      await _loadAll();
    });
  }

  Future<bool> unlock(String password) async {
    if (password.isEmpty) {
      _errorMessage = '请输入本机密码';
      notifyListeners();
      return false;
    }
    return _runGuard(() async {
      final ok = await backend.verifyLocalPassword(password);
      if (!ok) {
        throw const ManagementException(401, '密码错误');
      }
      _unlocked = true;
      _statusMessage = null;
      await _loadAll();
    });
  }

  void lock() {
    _unlocked = false;
    _statusMessage = null;
    _errorMessage = null;
    notifyListeners();
  }

  Future<void> refreshAll() async {
    await _runGuard(_loadAll);
  }

  Future<void> selectGroup(String groupId) async {
    _selectedGroupId = groupId;
    await _runGuard(_loadSelectedGroup);
  }

  Future<bool> createGroup(String name, String rootPath) async => _runGuard(() async {
        final id = await backend.createGroup(name.trim(), rootPath.trim());
        _selectedGroupId = id.value;
        _statusMessage = '已创建同步组 ${id.value}';
        await _loadAll();
      });

  Future<bool> joinGroup(String rawId, String name, String rootPath) async => _runGuard(() async {
        final id = GroupId.parse(rawId);
        await backend.joinGroup(id, name.trim(), rootPath.trim());
        _selectedGroupId = id.value;
        _statusMessage = '已加入同步组 ${id.value}';
        await _loadAll();
      });

  Future<bool> renameSelectedGroup(String newName) async {
    final id = _selectedGroupId;
    if (id == null) return false;
    return _runGuard(() async {
      await backend.renameGroup(GroupId.parse(id), newName.trim());
      _statusMessage = '已重命名为 ${newName.trim()}';
      await _loadAll();
    });
  }

  Future<bool> setSelectedGroupEnabled(bool enabled) async {
    final id = _selectedGroupId;
    if (id == null) return false;
    return _runGuard(() async {
      await backend.setGroupEnabled(GroupId.parse(id), enabled);
      _statusMessage = enabled ? '已启用同步组' : '已停用同步组';
      await _loadAll();
    });
  }

  Future<bool> changeSelectedGroupRoot(String newRootPath) async {
    final id = _selectedGroupId;
    if (id == null) return false;
    return _runGuard(() async {
      await backend.changeGroupRoot(GroupId.parse(id), newRootPath.trim());
      _statusMessage = '已更新同步根目录';
      await _loadAll();
    });
  }

  Future<bool> deleteSelectedGroup() async {
    final id = _selectedGroupId;
    if (id == null) return false;
    return _runGuard(() async {
      await backend.deleteGroup(GroupId.parse(id));
      _selectedGroupId = null;
      _statusMessage = '已移除同步组（本地文件已保留）';
      await _loadAll();
    });
  }

  Future<bool> setDeviceTrust(String deviceId, bool trusted) async {
    final id = _selectedGroupId;
    if (id == null) return false;
    return _runGuard(() async {
      _devices = await backend.setDeviceTrust(GroupId.parse(id), DeviceId(deviceId), trusted);
      _groupStatus = await backend.groupStatus(GroupId.parse(id));
      _statusMessage = trusted ? '已信任设备 $deviceId' : '已取消信任设备 $deviceId';
    });
  }

  Future<bool> syncSelectedGroup() async {
    final id = _selectedGroupId;
    if (id == null) return false;
    return _runGuard(() async {
      final runs = await backend.syncGroup(GroupId.parse(id));
      final pulled = runs.fold<int>(0, (sum, r) => sum + r.pulled);
      final conflicts = runs.fold<int>(0, (sum, r) => sum + r.conflicts);
      _statusMessage = runs.isEmpty
          ? '已完成本地索引扫描（当前无在线互信设备）'
          : '同步完成：拉取 $pulled 项，冲突 $conflicts 项';
      await _loadSelectedGroup();
    });
  }

  Future<bool> syncAll() async => _runGuard(() async {
        final runs = await backend.syncAll();
        final pulled = runs.fold<int>(0, (sum, r) => sum + r.pulled);
        _statusMessage = '全部同步完成：共执行 ${runs.length} 次对端会话，拉取 $pulled 项';
        await _loadAll();
      });

  Future<bool> resolveConflict(String conflictId, ConflictResolution resolution) async {
    final id = _selectedGroupId;
    if (id == null) return false;
    return _runGuard(() async {
      _conflicts = await backend.resolveConflict(
        GroupId.parse(id),
        ConflictId(conflictId),
        resolution,
      );
      _groupStatus = await backend.groupStatus(GroupId.parse(id));
      _historyItems = backend.historyItems(GroupId.parse(id));
      _statusMessage = '冲突已处理';
    });
  }

  List<Map<String, Object?>> versionsOf(String itemId) {
    final id = _selectedGroupId;
    if (id == null) return const [];
    return backend.versions(GroupId.parse(id), ItemId(itemId));
  }

  Future<bool> restoreVersion(String itemId, String versionId) async {
    final id = _selectedGroupId;
    if (id == null) return false;
    return _runGuard(() async {
      await backend.restoreVersion(GroupId.parse(id), ItemId(itemId), VersionId(versionId));
      _statusMessage = '已恢复到所选历史版本';
      _historyItems = backend.historyItems(GroupId.parse(id));
    });
  }

  Future<bool> addRule(TriggerConfig config) async {
    final id = _selectedGroupId;
    if (id == null) return false;
    return _runGuard(() async {
      _rules = await backend.addRule(GroupId.parse(id), config);
      _statusMessage = '已添加同步规则';
    });
  }

  Future<bool> setRuleEnabled(String ruleId, bool enabled) async {
    final id = _selectedGroupId;
    if (id == null) return false;
    return _runGuard(() async {
      _rules = await backend.setRuleEnabled(GroupId.parse(id), TriggerId(ruleId), enabled);
    });
  }

  Future<bool> deleteRule(String ruleId) async {
    final id = _selectedGroupId;
    if (id == null) return false;
    return _runGuard(() async {
      _rules = await backend.deleteRule(GroupId.parse(id), TriggerId(ruleId));
      _statusMessage = '已删除同步规则';
    });
  }

  Future<bool> openDataDir() async => _runGuard(() async {
        final opened = await backend.openDataDir();
        _statusMessage = opened ? '已打开数据目录' : '当前平台不支持直接打开目录';
      });

  Future<void> _loadAll() async {
    _groups = backend.groups();
    _nodeStatus = await backend.nodeStatus();
    if (_groups.isEmpty) {
      _selectedGroupId = null;
      _groupStatus = null;
      _devices = const [];
      _conflicts = const [];
      _historyItems = const [];
      _rules = const [];
      return;
    }
    if (_selectedGroupId == null || !_groups.any((g) => g.id == _selectedGroupId)) {
      _selectedGroupId = _groups.first.id;
    }
    await _loadSelectedGroup();
  }

  Future<void> _loadSelectedGroup() async {
    final id = _selectedGroupId;
    if (id == null) return;
    final gid = GroupId.parse(id);
    _groupStatus = await backend.groupStatus(gid);
    _devices = await backend.devices(gid);
    _conflicts = backend.openConflicts(gid);
    _historyItems = backend.historyItems(gid);
    _rules = backend.rules(gid);
  }

  Future<bool> _runGuard(Future<void> Function() action) async {
    _busy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await action();
      return true;
    } on ManagementException catch (e) {
      _errorMessage = e.message;
      return false;
    } on ArgumentError catch (e) {
      _errorMessage = e.message?.toString() ?? e.toString();
      return false;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }
}
