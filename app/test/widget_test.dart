import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:itemsync_app/main.dart';
import 'package:itemsync_app/state/app_controller.dart';
import 'package:itemsync_app/state/locale_preference.dart';
import 'package:itemsync_core/itemsync_core.dart';
import 'package:path/path.dart' as p;

/// 用于快速、确定性 Widget 测试的内存管理后端。
final class _InMemoryBackend implements ManagementBackend {
  String? _password;
  final List<ManagementGroupRow> _groups = [];
  final Map<String, String> _roots = {};
  final Map<String, List<Map<String, Object?>>> _history = {};
  final Map<String, List<Map<String, Object?>>> _rules = {};

  @override
  bool get hasLocalPassword => _password != null;

  @override
  Future<void> setLocalPassword(String password) async => _password = password;

  @override
  Future<bool> verifyLocalPassword(String password) async => _password == password;

  @override
  List<ManagementGroupRow> groups() => List.unmodifiable(_groups);

  @override
  Future<GroupId> createGroup(String name, String rootPath) async {
    final id = GroupId.parse('abcd1234');
    _groups.add(ManagementGroupRow(id: id.value, name: name, enabled: true));
    _roots[id.value] = rootPath;
    _history[id.value] = [
      {'id': 'item-1', 'path': 'report.md'},
    ];
    _rules[id.value] = [];
    return id;
  }

  @override
  Future<GroupId> joinGroup(GroupId id, String name, String rootPath) async {
    _groups.add(ManagementGroupRow(id: id.value, name: name, enabled: true));
    _roots[id.value] = rootPath;
    return id;
  }

  @override
  Future<String> renameGroup(GroupId id, String newName) async => newName;

  @override
  Future<Map<String, Object?>> setGroupEnabled(GroupId id, bool enabled) async =>
      {'group': id.value, 'enabled': enabled};

  @override
  Future<Map<String, Object?>> changeGroupRoot(GroupId id, String newRootPath) async {
    _roots[id.value] = newRootPath;
    return {'group': id.value, 'root': newRootPath};
  }

  @override
  Future<void> deleteGroup(GroupId id) async {
    _groups.removeWhere((g) => g.id == id.value);
  }

  final List<ManagementDeviceRow> _devices = [
    const ManagementDeviceRow(
      id: 'phone-01',
      name: 'Android 随身机',
      presence: 'ONLINE',
      locallyTrusted: false,
      remoteTrust: 'UNKNOWN',
    ),
  ];

  @override
  Future<List<ManagementDeviceRow>> devices(GroupId id) async => List.unmodifiable(_devices);

  @override
  Future<List<ManagementDeviceRow>> setDeviceTrust(
    GroupId id,
    DeviceId deviceId,
    bool trusted,
  ) async {
    for (var i = 0; i < _devices.length; i++) {
      if (_devices[i].id == deviceId.value) {
        _devices[i] = ManagementDeviceRow(
          id: _devices[i].id,
          name: _devices[i].name,
          presence: _devices[i].presence,
          locallyTrusted: trusted,
          remoteTrust: _devices[i].remoteTrust,
        );
      }
    }
    return List.unmodifiable(_devices);
  }

  @override
  Future<Map<String, Object?>> nodeStatus() async => const {
        'nodeId': 'node-test',
        'deviceId': 'dev-test',
        'displayName': 'Test-PC',
        'fingerprint': 'abcd',
        'port': 47800,
      };

  @override
  Future<Map<String, Object?>> groupStatus(GroupId id) async => {
        'running': true,
        'group': id.value,
        'root': _roots[id.value] ?? '',
        'port': 47800,
        'openConflicts': 0,
        'trustWarning': false,
      };

  @override
  Future<List<SyncRunResult>> syncGroup(GroupId id) async => const [];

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
  List<Map<String, Object?>> historyItems(GroupId id) => _history[id.value] ?? const [];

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
    final list = _rules.putIfAbsent(id.value, () => []);
    list.add({
      'id': 'rule-1',
      'enabled': true,
      'kind': 'directory',
      'config': config.toJson(),
      'readable': '目录内容变化时自动同步',
    });
    return list;
  }

  @override
  Future<List<Map<String, Object?>>> setRuleEnabled(
          GroupId id, TriggerId ruleId, bool enabled) async =>
      rules(id);

  @override
  Future<List<Map<String, Object?>>> deleteRule(GroupId id, TriggerId ruleId) async => const [];

  @override
  String get dataDirPath => '/tmp/itemsync';

  @override
  Future<bool> openDataDir() async => false;

  @override
  Future<String?> pickDirectory() async => null;
}

void main() {
  testWidgets('ItemSyncApp UI flow: setup, create group, navigate tabs, lock and unlock',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final controller = AppController(
      backend: _InMemoryBackend(),
      managementHttpOrigin: Uri.parse('http://127.0.0.1:48080'),
      localeStore: MemoryLocalePreferenceStore(AppLanguage.zh),
    );

    await tester.pumpWidget(ItemSyncApp(controller: controller));
    await tester.pumpAndSettle();
    expect(find.text('首次启动请设置本机管理密码'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('lock_password_field')), 'secret-123');
    await tester.enterText(find.byKey(const Key('lock_confirm_field')), 'secret-123');
    await tester.tap(find.byKey(const Key('lock_submit_button')));
    await tester.pumpAndSettle();

    expect(find.text('同步组 (0/5)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('create_group_button')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('group_name_field')), '课程设计');
    await tester.enterText(find.byKey(const Key('group_root_field')), r'C:\Sync\Course');
    await tester.tap(find.byKey(const Key('group_dialog_submit')));
    await tester.pumpAndSettle();

    expect(find.text('同步组 (1/5)'), findsOneWidget);
    expect(find.text('课程设计'), findsWidgets);
    expect(find.text('Android 随身机'), findsOneWidget);
    expect(find.text('对方：未知'), findsOneWidget);

    await tester.tap(find.text('版本历史'));
    await tester.pumpAndSettle();
    expect(find.text('report.md'), findsOneWidget);

    await tester.tap(find.text('本机设置'));
    await tester.pumpAndSettle();
    expect(find.textContaining('http://127.0.0.1:48080'), findsOneWidget);

    await tester.tap(find.byTooltip('锁定界面'));
    await tester.pumpAndSettle();
    expect(find.text('输入本机管理密码以解锁同步控制台'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('lock_password_field')), 'secret-123');
    await tester.tap(find.byKey(const Key('lock_submit_button')));
    await tester.pumpAndSettle();
    expect(find.text('同步组 (1/5)'), findsOneWidget);
  });

  testWidgets('ItemSyncApp renders narrow mobile layout cleanly without overflow', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final backend = _InMemoryBackend();
    await backend.setLocalPassword('mobile-pass');
    await backend.createGroup('移动同步组', '/storage/emulated/0/Sync');

    final controller = AppController(backend: backend);
    await controller.unlock('mobile-pass');

    await tester.pumpWidget(ItemSyncApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('移动同步组'), findsOneWidget);
    expect(find.text('Android 随身机'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('supports live switching between zh and en on lock screen and settings',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = MemoryLocalePreferenceStore(AppLanguage.zh);
    final controller = AppController(backend: _InMemoryBackend(), localeStore: store);

    await tester.pumpWidget(ItemSyncApp(controller: controller));
    await tester.pumpAndSettle();
    expect(find.text('首次启动请设置本机管理密码'), findsOneWidget);

    // 锁屏页切换到英文
    await tester.tap(find.byKey(const Key('lock_language_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English').last);
    await tester.pumpAndSettle();

    expect(store.load(), AppLanguage.en);
    expect(find.text('Set a local management password for first-time startup'), findsOneWidget);

    // 英文模式下设置密码并进入主工作台
    await tester.enterText(find.byKey(const Key('lock_password_field')), 'secret-en');
    await tester.enterText(find.byKey(const Key('lock_confirm_field')), 'secret-en');
    await tester.tap(find.byKey(const Key('lock_submit_button')));
    await tester.pumpAndSettle();

    expect(find.text('Sync Groups (0/5)'), findsOneWidget);
    expect(find.text('Local password saved and console unlocked'), findsOneWidget);

    // 进入 Settings 切回简体中文，反馈栏与导航栏即时切换
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('简体中文'));
    await tester.pumpAndSettle();

    expect(store.load(), AppLanguage.zh);
    expect(find.text('同步组 (0/5)'), findsOneWidget);
    expect(find.text('已设置本机密码并解锁'), findsOneWidget);
  });

  test('FileLocalePreferenceStore persists selected language across restarts', () async {
    final tempDir = await Directory.systemTemp.createTemp('itemsync_locale_test_');
    try {
      final file = File(p.join(tempDir.path, 'locale.txt'));
      final store = FileLocalePreferenceStore(file);
      expect(store.load(), AppLanguage.system);

      await store.save(AppLanguage.en);
      expect(FileLocalePreferenceStore(file).load(), AppLanguage.en);

      await store.save(AppLanguage.zh);
      expect(FileLocalePreferenceStore(file).load(), AppLanguage.zh);
    } finally {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  });

  test('AppController integrates with real ItemSyncNode and LocalManagementBackend', () async {
    final tempRoot = await Directory.systemTemp.createTemp('itemsync_ctrl_it_');
    final dataDir = Directory(p.join(tempRoot.path, 'data'));
    final syncDir = Directory(p.join(tempRoot.path, 'docs'));
    await syncDir.create(recursive: true);
    final docFile = File(p.join(syncDir.path, 'report.md'));
    await docFile.writeAsString('# 课程设计报告');

    final node = await ItemSyncNode.open(dataDir: dataDir, displayName: 'Integration-PC');
    await node.start(bindAddress: InternetAddress.loopbackIPv4, enableDiscovery: false);
    final controller = AppController(backend: LocalManagementBackend(node: node));

    try {
      expect(controller.needsSetup, isTrue);
      expect(await controller.setupPassword('pass-2026'), isTrue);
      expect(controller.unlocked, isTrue);

      expect(await controller.createGroup('课程设计', syncDir.path), isTrue);
      expect(controller.groups, hasLength(1));

      expect(await controller.syncSelectedGroup(), isTrue);
      expect(controller.historyItems.map((e) => e['path']), contains('report.md'));

      expect(await controller.addRule(const DirectoryTriggerConfig()), isTrue);
      expect(controller.rules, hasLength(1));

      expect(await controller.deleteSelectedGroup(), isTrue);
      expect(controller.groups, isEmpty);
      expect(await docFile.exists(), isTrue);
    } finally {
      await node.close();
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    }
  });

  testWidgets('create group dialog supports picking directory and auto-fills folder name',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final backend = _InMemoryBackend();
    await backend.setLocalPassword('pass123');
    final controller = AppController(
      backend: backend,
      localeStore: MemoryLocalePreferenceStore(AppLanguage.zh),
      directoryPicker: ({String? initialDirectory}) async => r'D:\Workspace\MyNotes',
    );
    await controller.unlock('pass123');

    await tester.pumpWidget(ItemSyncApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('create_group_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('pick_root_directory_button')));
    await tester.pumpAndSettle();

    final rootField = tester.widget<TextField>(find.byKey(const Key('group_root_field')));
    final nameField = tester.widget<TextField>(find.byKey(const Key('group_name_field')));
    expect(rootField.controller?.text, r'D:\Workspace\MyNotes');
    expect(nameField.controller?.text, 'MyNotes');

    await tester.tap(find.byKey(const Key('group_dialog_submit')));
    await tester.pumpAndSettle();

    expect(controller.groups, hasLength(1));
    expect(controller.groups.single.name, 'MyNotes');
    expect(controller.groupStatus?['root'], r'D:\Workspace\MyNotes');
  });
}
