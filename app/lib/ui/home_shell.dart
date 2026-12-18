import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/app_controller.dart';
import 'design_tokens.dart';
import 'group_panels.dart';

/// 响应式精密工作台壳层：
/// - 桌面宽屏（>=840px）：左侧深石板同步组导航栏 + 右侧命令抬头与内嵌分页轨。
/// - 移动窄屏（<840px）：顶栏 + 侧滑抽屉切组 + 底部精简导航栏。
final class HomeShell extends StatefulWidget {
  final AppController controller;

  const HomeShell({super.key, required this.controller});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

final class _HomeShellState extends State<HomeShell> {
  int _tabIndex = 0;

  static const _tabs = [
    (label: '概览与设备', icon: Icons.hub_outlined, activeIcon: Icons.hub),
    (label: '冲突处理', icon: Icons.warning_amber_outlined, activeIcon: Icons.warning_amber),
    (label: '版本历史', icon: Icons.history_outlined, activeIcon: Icons.history),
    (label: '同步规则', icon: Icons.tune_outlined, activeIcon: Icons.tune),
    (label: '本机设置', icon: Icons.settings_outlined, activeIcon: Icons.settings),
  ];

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final isWide = MediaQuery.sizeOf(context).width >= 840;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final openConflicts = ctrl.conflicts.length;

    final body = AnimatedSwitcher(
      duration: reducedMotion ? Duration.zero : const Duration(milliseconds: 140),
      child: KeyedSubtree(
        key: ValueKey<String>('tab-$_tabIndex-${ctrl.selectedGroupId ?? 'none'}'),
        child: _buildTabBody(ctrl),
      ),
    );

    final feedback = (ctrl.errorMessage != null || ctrl.statusMessage != null)
        ? InlineFeedbackBar(
            message: ctrl.errorMessage ?? ctrl.statusMessage ?? '',
            isError: ctrl.errorMessage != null,
            onClose: ctrl.clearMessages,
          )
        : null;

    if (isWide) {
      return Scaffold(
        backgroundColor: AppPalette.canvas,
        body: Row(
          children: [
            SizedBox(
              width: 268,
              child: _GroupRail(
                controller: ctrl,
                onCreateGroup: () => _showGroupDialog(context, isJoin: false),
                onJoinGroup: () => _showGroupDialog(context, isJoin: true),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _DesktopCommandHeader(
                    controller: ctrl,
                    selectedTabIndex: _tabIndex,
                    conflictCount: openConflicts,
                    tabs: _tabs,
                    onSelectTab: (i) => setState(() => _tabIndex = i),
                  ),
                  if (feedback != null) feedback,
                  Expanded(child: body),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppPalette.canvas,
      appBar: AppBar(
        titleSpacing: 8,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              ctrl.selectedGroup?.name ?? 'ItemSync',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (ctrl.selectedGroup != null)
              Text(
                ctrl.selectedGroup!.id,
                style: AppTypography.mono(size: 11, color: AppPalette.muted),
              ),
          ],
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1),
        ),
        actions: [
          IconButton(
            tooltip: '刷新状态',
            onPressed: ctrl.busy ? null : ctrl.refreshAll,
            icon: const Icon(Icons.refresh, size: 20),
          ),
          IconButton(
            tooltip: '锁定界面',
            onPressed: ctrl.lock,
            icon: const Icon(Icons.lock_outline, size: 20),
          ),
        ],
      ),
      drawer: Drawer(
        backgroundColor: AppPalette.rail,
        child: SafeArea(
          child: _GroupRail(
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
          if (feedback != null) feedback,
          Expanded(child: body),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppPalette.border)),
        ),
        child: NavigationBar(
          height: 64,
          selectedIndex: _tabIndex,
          onDestinationSelected: (i) => setState(() => _tabIndex = i),
          destinations: _tabs.indexed.map((entry) {
            final (idx, t) = entry;
            final showBadge = idx == 1 && openConflicts > 0;
            return NavigationDestination(
              icon: Badge(
                isLabelVisible: showBadge,
                label: Text('$openConflicts'),
                backgroundColor: AppPalette.crimson,
                child: Icon(t.icon),
              ),
              selectedIcon: Badge(
                isLabelVisible: showBadge,
                label: Text('$openConflicts'),
                backgroundColor: AppPalette.crimson,
                child: Icon(t.activeIcon),
              ),
              label: t.label,
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildTabBody(AppController ctrl) => switch (_tabIndex) {
        0 => OverviewDevicesPanel(
            controller: ctrl,
            onCreateGroup: () => _showGroupDialog(context, isJoin: false),
            onJoinGroup: () => _showGroupDialog(context, isJoin: true),
          ),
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

/// 桌面端右侧顶栏：左侧展示当前组标识与快捷复制，右侧为全局控制；下沿是紧凑内嵌分段标签轨。
final class _DesktopCommandHeader extends StatelessWidget {
  final AppController controller;
  final int selectedTabIndex;
  final int conflictCount;
  final List<({String label, IconData icon, IconData activeIcon})> tabs;
  final ValueChanged<int> onSelectTab;

  const _DesktopCommandHeader({
    required this.controller,
    required this.selectedTabIndex,
    required this.conflictCount,
    required this.tabs,
    required this.onSelectTab,
  });

  @override
  Widget build(BuildContext context) {
    final group = controller.selectedGroup;
    final running = controller.groupStatus?['running'] == true;

    return Container(
      decoration: const BoxDecoration(
        color: AppPalette.surface,
        border: Border(bottom: BorderSide(color: AppPalette.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 14, 20, 12),
            child: Row(
              children: [
                if (group != null) ...[
                  Flexible(
                    child: Text(
                      group.name,
                      style: Theme.of(context).textTheme.titleLarge,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 10),
                  InkWell(
                    borderRadius: BorderRadius.circular(4),
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: group.id));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('已复制同步组 ID：${group.id}')),
                      );
                    },
                    child: Tooltip(
                      message: '点击复制同步组 ID',
                      child: MonoTag(group.id),
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (running)
                    const StatusPill.signal('运行中')
                  else
                    const StatusPill.neutral('已停用'),
                ] else
                  Text(
                    '工作台',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                const Spacer(),
                if (controller.busy)
                  const Padding(
                    padding: EdgeInsets.only(right: 12),
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                IconButton(
                  tooltip: '刷新状态',
                  onPressed: controller.busy ? null : controller.refreshAll,
                  icon: const Icon(Icons.refresh, size: 19),
                ),
                const SizedBox(width: 4),
                OutlinedButton.icon(
                  onPressed: controller.busy ? null : controller.syncAll,
                  icon: const Icon(Icons.sync, size: 16),
                  label: const Text('同步全部'),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: '锁定界面',
                  onPressed: controller.lock,
                  icon: const Icon(Icons.lock_outline, size: 19),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: tabs.indexed.map((entry) {
                final (idx, tab) = entry;
                final active = idx == selectedTabIndex;
                final badge = idx == 1 && conflictCount > 0 ? conflictCount : null;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: InkWell(
                    onTap: () => onSelectTab(idx),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: active ? AppPalette.cobalt : Colors.transparent,
                            width: 2.5,
                          ),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            active ? tab.activeIcon : tab.icon,
                            size: 16,
                            color: active ? AppPalette.cobalt : AppPalette.muted,
                          ),
                          const SizedBox(width: 7),
                          Text(
                            tab.label,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                              color: active ? AppPalette.cobaltDark : AppPalette.muted,
                            ),
                          ),
                          if (badge != null) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(
                                color: AppPalette.crimson,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '$badge',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}

/// 左侧深石板锚定栏：展示品牌、同步组列表（带激活态钴蓝指示条与启停状态点）及底部建组/入组入口。
final class _GroupRail extends StatelessWidget {
  final AppController controller;
  final VoidCallback onCreateGroup;
  final VoidCallback onJoinGroup;
  final VoidCallback? onSelected;

  const _GroupRail({
    required this.controller,
    required this.onCreateGroup,
    required this.onJoinGroup,
    this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final groups = controller.groups;
    final displayName = controller.nodeStatus?['displayName'] as String?;

    return Container(
      color: AppPalette.rail,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: AppPalette.cobalt,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Icon(Icons.sync_alt, size: 17, color: Colors.white),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'ItemSync',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: AppPalette.railInk,
                          letterSpacing: -0.2,
                        ),
                      ),
                      if (displayName != null && displayName.isNotEmpty)
                        Text(
                          displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5, color: AppPalette.railMuted),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(color: AppPalette.railBorder, height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
            child: Text(
              '同步组 (${groups.length}/5)',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppPalette.railMuted,
              ),
            ),
          ),
          Expanded(
            child: groups.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 20),
                      child: Text(
                        '暂无同步组\n可在下方新建或加入已有同步组',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: AppPalette.railMuted, height: 1.5),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    itemCount: groups.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 4),
                    itemBuilder: (_, index) {
                      final g = groups[index];
                      final selected = g.id == controller.selectedGroupId;
                      return Material(
                        color: selected ? AppPalette.railActive : Colors.transparent,
                        borderRadius: BorderRadius.circular(6),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(6),
                          hoverColor: AppPalette.railHover,
                          onTap: () {
                            controller.selectGroup(g.id);
                            onSelected?.call();
                          },
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(6),
                              border: selected
                                  ? Border.all(color: const Color(0xFF3E78A3))
                                  : null,
                            ),
                            padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
                            child: Row(
                              children: [
                                Container(
                                  width: 3,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? const Color(0xFF6BB2DF)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        g.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight:
                                              selected ? FontWeight.w600 : FontWeight.w500,
                                          color: AppPalette.railInk,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Row(
                                        children: [
                                          Container(
                                            width: 6,
                                            height: 6,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: g.enabled
                                                  ? const Color(0xFF39A67A)
                                                  : AppPalette.railMuted,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            g.id,
                                            style: AppTypography.mono(
                                              size: 11.5,
                                              color: AppPalette.railMuted,
                                            ),
                                          ),
                                          if (!g.enabled) ...[
                                            const SizedBox(width: 6),
                                            const Text(
                                              '已停用',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: AppPalette.railMuted,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          const Divider(color: AppPalette.railBorder, height: 1),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  key: const Key('create_group_button'),
                  onPressed: controller.busy ? null : onCreateGroup,
                  icon: const Icon(Icons.add, size: 17),
                  label: const Text('新建同步组'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const Key('join_group_button'),
                  onPressed: controller.busy ? null : onJoinGroup,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppPalette.railInk,
                    side: const BorderSide(color: AppPalette.railBorder),
                    backgroundColor: AppPalette.railHover.withValues(alpha: 0.45),
                  ),
                  icon: const Icon(Icons.group_add_outlined, size: 17),
                  label: const Text('加入已有组'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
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
        content: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.isJoin
                    ? '输入另一台设备显示的 8 位组 ID，并指定本机存放文件的同步根目录。'
                    : '新建组将生成 8 位组 ID；同组其他设备输入该 ID 并建立双向信任即可同步。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              if (widget.isJoin) ...[
                TextField(
                  key: const Key('group_id_field'),
                  controller: _idCtrl,
                  style: AppTypography.mono(size: 13.5),
                  decoration: const InputDecoration(
                    labelText: '8 位同步组 ID',
                    hintText: '例如 abcd1234',
                  ),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                key: const Key('group_name_field'),
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: '同步组名称',
                  hintText: '例如 课程设计资料',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('group_root_field'),
                controller: _rootCtrl,
                style: AppTypography.mono(size: 13),
                decoration: const InputDecoration(
                  labelText: '本地同步根目录路径',
                  hintText: r'例如 D:\Sync\Project',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
            key: const Key('group_dialog_submit'),
            onPressed: () => Navigator.pop(
              context,
              (id: _idCtrl.text, name: _nameCtrl.text, root: _rootCtrl.text),
            ),
            child: Text(widget.isJoin ? '加入同步组' : '创建同步组'),
          ),
        ],
      );
}
