import 'package:flutter/material.dart';
import 'package:itemsync_core/itemsync_core.dart';

import '../l10n/generated/app_localizations.dart';
import 'locale_preference.dart';

/// 结构化操作反馈：按当前界面语言延迟格式化，切换语言后立即重绘。
final class AppFeedback {
  final bool isError;
  final String Function(AppLocalizations l10n) _format;

  const AppFeedback._({
    required this.isError,
    required String Function(AppLocalizations l10n) format,
  }) : _format = format;

  factory AppFeedback.info(String Function(AppLocalizations l10n) format) =>
      AppFeedback._(isError: false, format: format);

  factory AppFeedback.error(String Function(AppLocalizations l10n) format) =>
      AppFeedback._(isError: true, format: format);

  factory AppFeedback.rawError(String message) =>
      AppFeedback._(isError: true, format: (_) => message);

  String resolve(AppLocalizations l10n) => _format(l10n);
}

/// Flutter 主交互端状态控制器，直接调用 [ManagementBackend]（无额外 HTTP 跳转开销）。
final class AppController extends ChangeNotifier {
  final ManagementBackend backend;
  final Uri? managementHttpOrigin;
  final LocalePreferenceStore _localeStore;
  final Future<String?> Function({String? initialDirectory})? _directoryPicker;

  AppLanguage _language;
  bool _unlocked = false;
  bool _busy = false;
  AppFeedback? _feedback;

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
    LocalePreferenceStore? localeStore,
    Future<String?> Function({String? initialDirectory})? directoryPicker,
  })  : _localeStore = localeStore ?? MemoryLocalePreferenceStore(),
        _directoryPicker = directoryPicker,
        _language = (localeStore ?? MemoryLocalePreferenceStore()).load();

  AppLanguage get language => _language;
  Locale? get locale => _language.locale;

  bool get needsSetup => !backend.hasLocalPassword;
  bool get unlocked => _unlocked;
  bool get busy => _busy;
  AppFeedback? get feedback => _feedback;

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

  Future<void> setLanguage(AppLanguage next) async {
    if (_language == next) return;
    _language = next;
    notifyListeners();
    await _localeStore.save(next);
  }

  void clearMessages() {
    _feedback = null;
    notifyListeners();
  }

  Future<bool> setupPassword(String password) async {
    if (password.trim().isEmpty) {
      _feedback = AppFeedback.error((l) => l.fbPasswordEmpty);
      notifyListeners();
      return false;
    }
    return _runGuard(() async {
      await backend.setLocalPassword(password);
      _unlocked = true;
      _feedback = AppFeedback.info((l) => l.fbPasswordSet);
      await _loadAll();
    });
  }

  Future<bool> unlock(String password) async {
    if (password.isEmpty) {
      _feedback = AppFeedback.error((l) => l.fbPasswordRequired);
      notifyListeners();
      return false;
    }
    var verified = false;
    final ok = await _runGuard(() async {
      verified = await backend.verifyLocalPassword(password);
      if (!verified) {
        _feedback = AppFeedback.error((l) => l.fbPasswordWrong);
        return;
      }
      _unlocked = true;
      _feedback = null;
      await _loadAll();
    });
    return ok && verified;
  }

  void lock() {
    _unlocked = false;
    _feedback = null;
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
        _feedback = AppFeedback.info((l) => l.fbGroupCreated(id.value));
        await _loadAll();
      });

  Future<bool> joinGroup(String rawId, String name, String rootPath) async => _runGuard(() async {
        final id = GroupId.parse(rawId);
        await backend.joinGroup(id, name.trim(), rootPath.trim());
        _selectedGroupId = id.value;
        _feedback = AppFeedback.info((l) => l.fbGroupJoined(id.value));
        await _loadAll();
      });

  Future<bool> renameSelectedGroup(String newName) async {
    final id = _selectedGroupId;
    if (id == null) return false;
    final trimmed = newName.trim();
    return _runGuard(() async {
      await backend.renameGroup(GroupId.parse(id), trimmed);
      _feedback = AppFeedback.info((l) => l.fbGroupRenamed(trimmed));
      await _loadAll();
    });
  }

  Future<bool> setSelectedGroupEnabled(bool enabled) async {
    final id = _selectedGroupId;
    if (id == null) return false;
    return _runGuard(() async {
      await backend.setGroupEnabled(GroupId.parse(id), enabled);
      _feedback = AppFeedback.info((l) => enabled ? l.fbGroupEnabled : l.fbGroupDisabled);
      await _loadAll();
    });
  }

  Future<bool> changeSelectedGroupRoot(String newRootPath) async {
    final id = _selectedGroupId;
    if (id == null) return false;
    return _runGuard(() async {
      await backend.changeGroupRoot(GroupId.parse(id), newRootPath.trim());
      _feedback = AppFeedback.info((l) => l.fbGroupRootChanged);
      await _loadAll();
    });
  }

  Future<bool> deleteSelectedGroup() async {
    final id = _selectedGroupId;
    if (id == null) return false;
    return _runGuard(() async {
      await backend.deleteGroup(GroupId.parse(id));
      _selectedGroupId = null;
      _feedback = AppFeedback.info((l) => l.fbGroupDeleted);
      await _loadAll();
    });
  }

  Future<bool> setDeviceTrust(String deviceId, bool trusted) async {
    final id = _selectedGroupId;
    if (id == null) return false;
    return _runGuard(() async {
      _devices = await backend.setDeviceTrust(GroupId.parse(id), DeviceId(deviceId), trusted);
      _groupStatus = await backend.groupStatus(GroupId.parse(id));
      _feedback = AppFeedback.info(
        (l) => trusted ? l.fbDeviceTrusted(deviceId) : l.fbDeviceUntrusted(deviceId),
      );
    });
  }

  Future<bool> syncSelectedGroup() async {
    final id = _selectedGroupId;
    if (id == null) return false;
    return _runGuard(() async {
      final runs = await backend.syncGroup(GroupId.parse(id));
      final pulled = runs.fold<int>(0, (sum, r) => sum + r.pulled);
      final conflicts = runs.fold<int>(0, (sum, r) => sum + r.conflicts);
      _feedback = runs.isEmpty
          ? AppFeedback.info((l) => l.fbSyncLocalOnly)
          : AppFeedback.info((l) => l.fbSyncCompleted(pulled, conflicts));
      await _loadSelectedGroup();
    });
  }

  Future<bool> syncAll() async => _runGuard(() async {
        final runs = await backend.syncAll();
        final pulled = runs.fold<int>(0, (sum, r) => sum + r.pulled);
        _feedback = AppFeedback.info((l) => l.fbSyncAllCompleted(runs.length, pulled));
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
      _feedback = AppFeedback.info((l) => l.fbConflictResolved);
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
      _feedback = AppFeedback.info((l) => l.fbVersionRestored);
      _historyItems = backend.historyItems(GroupId.parse(id));
    });
  }

  Future<bool> addRule(TriggerConfig config) async {
    final id = _selectedGroupId;
    if (id == null) return false;
    return _runGuard(() async {
      _rules = await backend.addRule(GroupId.parse(id), config);
      _feedback = AppFeedback.info((l) => l.fbRuleAdded);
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
      _feedback = AppFeedback.info((l) => l.fbRuleDeleted);
    });
  }

  Future<bool> openDataDir() async => _runGuard(() async {
        final opened = await backend.openDataDir();
        _feedback = AppFeedback.info(
          (l) => opened ? l.fbDataDirOpened : l.fbDataDirUnsupported,
        );
      });

  Future<String?> pickDirectory({String? initialDirectory}) async {
    final picked = _directoryPicker != null
        ? await _directoryPicker(initialDirectory: initialDirectory)
        : await backend.pickDirectory();
    if (picked == null || picked.trim().isEmpty) return null;
    return picked.trim();
  }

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
    _feedback = null;
    notifyListeners();
    try {
      await action();
      return true;
    } on ManagementException catch (e) {
      _feedback = AppFeedback.rawError(e.message);
      return false;
    } on ArgumentError catch (e) {
      _feedback = AppFeedback.rawError(e.message?.toString() ?? e.toString());
      return false;
    } catch (e) {
      _feedback = AppFeedback.rawError(e.toString());
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }
}
