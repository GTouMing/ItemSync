import 'package:flutter/material.dart';

import '../state/app_controller.dart';
import 'group_panels.dart';

/// 响应式主工作台：桌面宽屏（>=840px）左侧固定同步组栏 + 右侧分页工作区；移动端窄屏采用抽屉 + 底部导航栏。
final class HomeShell extends StatefulWidget {
  final AppController controller;

  const HomeShell({super.key, required this.controller});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

final class _HomeShellState extends State<HomeShell> {
  int _tabIndex = 0;

  static const _tabs = [
    (label: '概览与设备', icon: Icons.dashboard_outlined, activeIcon: Icons.dashboard),
    (label: '冲突处理', icon: Icons.warning_amber_outlined, activeIcon: Icons.warning_amber),
    (label: '版本历史', icon: Icons.history_outlined, activeIcon: Icons.history),
    (label: '同步规则', icon: Icons.rule_outlined, activeIcon: Icons.rule),
    (label: '本机设置', icon: Icons.settings_outlined, activeIcon: Icons.settings),
  ];

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final isWide = MediaQuery.sizeOf(context).width >= 840;
    final body = _buildTabBody(ctrl);

    final banner = (ctrl.errorMessage != null || ctrl.statusMessage != null)
        ? MaterialBanner(
            content: Text(ctrl.errorMessage ?? ctrl.statusMessage ?? ''),
            backgroundColor: ctrl.errorMessage != null
                ? Theme.of(context).colorScheme.errorContainer
                : Theme.of(context).colorScheme.secondaryContainer,
            actions: [
              TextButton(
                onPressed: ctrl.clearMessages,
                child: const Text('关闭'),
              ),
            ],
          )
        : null;

    if (isWide) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('ItemSync'),
          actions: [
            IconButton(
              tooltip: '刷新状态',
              onPressed: ctrl.busy ? null : ctrl.refreshAll,
              icon: const Icon(Icons.refresh),
            ),
            TextButton.icon(
              onPressed: ctrl.busy ? null : ctrl.syncAll,
              icon: const Icon(Icons.sync),
              label: const Text('同步全部'),
            ),
            IconButton(
              tooltip: '锁定界面',
              onPressed: ctrl.lock,
              icon: const Icon(Icons.lock_outline),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: Row(
          children: [
            SizedBox(
              width: 260,
              child: _GroupSidebar(
                controller: ctrl,
                onCreateGroup: () => _showGroupDialog(context, isJoin: false),
                onJoinGroup: () => _showGroupDialog(context, isJoin: true),
              ),
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: Column(
                children: [
                  if (banner != null) banner,
                  NavigationBar(
                    selectedIndex: _tabIndex,
                    onDestinationSelected: (i) => setState(() => _tabIndex = i),
                    destinations: _tabs
                        .map((t) => NavigationDestination(
                              icon: Icon(t.icon),
                              selectedIcon: Icon(t.activeIcon),
                              label: t.label,
                            ))
                        .toList(),
                  ),
                  const Divider(height: 1),
                  Expanded(child: body),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(ctrl.selectedGroup?.name ?? 'ItemSync'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: ctrl.busy ? null : ctrl.refreshAll,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: '锁定',
            onPressed: ctrl.lock,
            icon: const Icon(Icons.lock_outline),
          ),
        ],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: _GroupSidebar(
            controller: ctrl,
            onCreateGroup: () {
              Navigator.pop(context);
              _showGroupDialog(context, isJoin: false);
            },
            onJoinGroup: () {
              Navigator.pop(context);
              _showGroupDialog(context, isJoin: true);
            },
            onSelected: () => Navigator.pop(context),
          ),
        ),
      ),
      body: Column(
        children: [
          if (banner != null) banner,
          Expanded(child: body),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: _tabs
            .map((t) => NavigationDestination(
                  icon: Icon(t.icon),
                  selectedIcon: Icon(t.activeIcon),
                  label: t.label,
                ))
            .toList(),
      ),
    );
  }

  Widget _buildTabBody(AppController ctrl) => switch (_tabIndex) {
        0 => OverviewDevicesPanel(controller: ctrl),
        1 => ConflictsPanel(controller: ctrl),
        2 => HistoryPanel(controller: ctrl),
        3 => RulesPanel(controller: ctrl),
        _ => SettingsPanel(controller: ctrl),
      };

  Future<void> _showGroupDialog(BuildContext context, {required bool isJoin}) async {
    final result = await showDialog<({String id, String name, String root})>(
      context: context,
      builder: (_) => _GroupFormDialog(isJoin: isJoin),
    );
    if (result == null) return;
    if (isJoin) {
      await widget.controller.joinGroup(result.id, result.name, result.root);
    } else {
      await widget.controller.createGroup(result.name, result.root);
    }
  }
}

final class _GroupFormDialog extends StatefulWidget {
  final bool isJoin;

  const _GroupFormDialog({required this.isJoin});

  @override
  State<_GroupFormDialog> createState() => _GroupFormDialogState();
}

final class _GroupFormDialogState extends State<_GroupFormDialog> {
  final _idCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _rootCtrl = TextEditingController();

  @override
  void dispose() {
    _idCtrl.dispose();
    _nameCtrl.dispose();
    _rootCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.isJoin ? '加入已有同步组' : '新建同步组'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.isJoin) ...[
              TextField(
                key: const Key('group_id_field'),
                controller: _idCtrl,
                decoration: const InputDecoration(
                  labelText: '8 位同步组 ID',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              key: const Key('group_name_field'),
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: '同步组名称',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('group_root_field'),
              controller: _rootCtrl,
              decoration: const InputDecoration(
                labelText: '本地同步根目录路径',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
            key: const Key('group_dialog_submit'),
            onPressed: () => Navigator.pop(
              context,
              (id: _idCtrl.text, name: _nameCtrl.text, root: _rootCtrl.text),
            ),
            child: Text(widget.isJoin ? '加入' : '创建'),
          ),
        ],
      );
}

final class _GroupSidebar extends StatelessWidget {
  final AppController controller;
  final VoidCallback onCreateGroup;
  final VoidCallback onJoinGroup;
  final VoidCallback? onSelected;

  const _GroupSidebar({
    required this.controller,
    required this.onCreateGroup,
    required this.onJoinGroup,
    this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final groups = controller.groups;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text('同步组 (${groups.length}/5)', style: Theme.of(context).textTheme.titleMedium),
        ),
        Expanded(
          child: groups.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('暂无同步组'),
                  ),
                )
              : ListView.builder(
                  itemCount: groups.length,
                  itemBuilder: (_, index) {
                    final g = groups[index];
                    final selected = g.id == controller.selectedGroupId;
                    return ListTile(
                      selected: selected,
                      leading: Icon(g.enabled ? Icons.folder_shared : Icons.folder_off_outlined),
                      title: Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(g.id),
                      onTap: () {
                        controller.selectGroup(g.id);
                        onSelected?.call();
                      },
                    );
                  },
                ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton.icon(
                key: const Key('create_group_button'),
                onPressed: controller.busy ? null : onCreateGroup,
                icon: const Icon(Icons.add),
                label: const Text('新建同步组'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('join_group_button'),
                onPressed: controller.busy ? null : onJoinGroup,
                icon: const Icon(Icons.group_add),
                label: const Text('加入已有组'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
