import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:itemsync_core/itemsync_core.dart';
import 'package:path/path.dart' as p;

import '../l10n/generated/app_localizations.dart';
import '../state/app_controller.dart';
import 'design_tokens.dart';
import 'group_panels.dart';
import 'window_chrome.dart';

enum _GroupMenuAction { rename, changeRoot, toggleEnabled, delete }

/// 极简内外双层主界面：
/// - 左侧浅灰边栏（同步组外）：本机全局操作、同步组管理（新建/加入/重命名/换目录/启停/移除）、本机设置与锁定。
/// - 右侧纯白主区（同步组内）：当前选中同步组的设备与信任、冲突处理、版本历史与同步规则；或在选中“本机设置”时展示本机配置。
final class HomeShell extends StatefulWidget {
  final AppController controller;

  const HomeShell({super.key, required this.controller});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

final class _HomeShellState extends State<HomeShell> {
  int _groupTabIndex = 0;
  bool _showingSettings = false;

  List<({String label, IconData icon, IconData activeIcon})> _groupTabs(AppLocalizations l10n) => [
        (label: l10n.tabOverviewDevices, icon: Icons.devices_outlined, activeIcon: Icons.devices),
        (label: l10n.tabConflicts, icon: Icons.warning_amber_outlined, activeIcon: Icons.warning_amber),
        (label: l10n.tabHistory, icon: Icons.history_outlined, activeIcon: Icons.history),
        (label: l10n.tabRules, icon: Icons.tune_outlined, activeIcon: Icons.tune),
      ];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final ctrl = widget.controller;
    final groupTabs = _groupTabs(l10n);
    final isWide = MediaQuery.sizeOf(context).width >= 840;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final openConflicts = ctrl.conflicts.length;

    final fb = ctrl.feedback;
    final feedback = fb != null
        ? InlineFeedbackBar(
            message: fb.resolve(l10n),
            isError: fb.isError,
            closeLabel: l10n.actionClose,
            onClose: ctrl.clearMessages,
          )
        : null;

    final Widget mainContent = AnimatedSwitcher(
      duration: reducedMotion ? Duration.zero : const Duration(milliseconds: 130),
      child: _showingSettings
          ? KeyedSubtree(
              key: const ValueKey<String>('scope-settings'),
              child: SettingsPanel(controller: ctrl),
            )
          : KeyedSubtree(
              key: ValueKey<String>('scope-group-$_groupTabIndex-${ctrl.selectedGroupId ?? 'none'}'),
              child: _buildGroupTabBody(ctrl),
            ),
    );

    if (isWide) {
      return Scaffold(
        backgroundColor: AppPalette.canvas,
        body: Row(
          children: [
            SizedBox(
              width: 256,
              child: _OuterSidebar(
                controller: ctrl,
                showingSettings: _showingSettings,
                onSelectGroup: _selectGroup,
                onOpenSettings: () => setState(() => _showingSettings = true),
                onCreateGroup: () => _showGroupDialog(context, isJoin: false),
                onJoinGroup: () => _showGroupDialog(context, isJoin: true),
                onGroupAction: (g, act) => _handleGroupAction(context, g, act),
              ),
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_showingSettings)
                    _SettingsHeader(
                      hasGroup: ctrl.selectedGroup != null,
                      onBackToGroup: () => setState(() => _showingSettings = false),
                    )
                  else
                    _GroupWorkspaceHeader(
                      controller: ctrl,
                      tabs: groupTabs,
                      selectedTabIndex: _groupTabIndex,
                      conflictCount: openConflicts,
                      onSelectTab: (i) => setState(() => _groupTabIndex = i),
                    ),
                  if (feedback != null) feedback,
                  Expanded(child: mainContent),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final group = ctrl.selectedGroup;
    final running = ctrl.groupStatus?['running'] == true;

    return Scaffold(
      backgroundColor: AppPalette.canvas,
      appBar: AppBar(
        titleSpacing: 4,
        title: WindowDragArea(
          child: SizedBox(
            width: double.infinity,
            child: _showingSettings
                ? Text(l10n.tabSettings)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group?.name ?? l10n.appTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (group != null)
                        Text(
                          group.id,
                          style: AppTypography.mono(size: 11, color: AppPalette.muted),
                        ),
                    ],
                  ),
          ),
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1),
        ),
        actions: [
          if (!_showingSettings && group != null)
            IconButton(
              key: const Key('sync_group_button'),
              tooltip: l10n.actionSyncNow,
              visualDensity: VisualDensity.compact,
              onPressed: (!running || ctrl.busy) ? null : ctrl.syncSelectedGroup,
              icon: const Icon(Icons.sync, size: 19),
            ),
          IconButton(
            tooltip: l10n.tooltipRefreshStatus,
            visualDensity: VisualDensity.compact,
            onPressed: ctrl.busy ? null : ctrl.refreshAll,
            icon: const Icon(Icons.refresh, size: 19),
          ),
          IconButton(
            tooltip: l10n.tooltipLockUi,
            visualDensity: VisualDensity.compact,
            onPressed: ctrl.lock,
            icon: const Icon(Icons.lock_outline, size: 19),
          ),
          const WindowCaptionButtons(height: kToolbarHeight),
        ],
      ),
      drawer: Drawer(
        backgroundColor: AppPalette.rail,
        child: SafeArea(
          child: _OuterSidebar(
            controller: ctrl,
            showingSettings: _showingSettings,
            onSelectGroup: (id) {
              Navigator.pop(context);
              _selectGroup(id);
            },
            onOpenSettings: () {
              Navigator.pop(context);
              setState(() => _showingSettings = true);
            },
            onCreateGroup: () {
              Navigator.pop(context);
              _showGroupDialog(context, isJoin: false);
            },
            onJoinGroup: () {
              Navigator.pop(context);
              _showGroupDialog(context, isJoin: true);
            },
            onGroupAction: (g, act) {
              Navigator.pop(context);
              _handleGroupAction(context, g, act);
            },
          ),
        ),
      ),
      body: Column(
        children: [
          if (feedback != null) feedback,
          Expanded(child: mainContent),
        ],
      ),
      bottomNavigationBar: _showingSettings || group == null
          ? null
          : Container(
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppPalette.line)),
              ),
              child: NavigationBar(
                height: 62,
                selectedIndex: _groupTabIndex,
                onDestinationSelected: (i) => setState(() => _groupTabIndex = i),
                destinations: groupTabs.indexed.map((entry) {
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

  void _selectGroup(String groupId) {
    setState(() => _showingSettings = false);
    widget.controller.selectGroup(groupId);
  }

  Widget _buildGroupTabBody(AppController ctrl) => switch (_groupTabIndex) {
        0 => OverviewDevicesPanel(
            controller: ctrl,
            onCreateGroup: () => _showGroupDialog(context, isJoin: false),
            onJoinGroup: () => _showGroupDialog(context, isJoin: true),
          ),
        1 => ConflictsPanel(controller: ctrl),
        2 => HistoryPanel(controller: ctrl),
        _ => RulesPanel(controller: ctrl),
      };

  Future<void> _showGroupDialog(BuildContext context, {required bool isJoin}) async {
    final result = await showDialog<({String id, String name, String root})>(
      context: context,
      builder: (_) => _GroupFormDialog(
        isJoin: isJoin,
        onPickDirectory: (initial) => widget.controller.pickDirectory(initialDirectory: initial),
      ),
    );
    if (result == null) return;
    final ok = isJoin
        ? await widget.controller.joinGroup(result.id, result.name, result.root)
        : await widget.controller.createGroup(result.name, result.root);
    if (ok && mounted) {
      setState(() => _showingSettings = false);
    }
  }

  Future<void> _handleGroupAction(
    BuildContext context,
    ManagementGroupRow group,
    _GroupMenuAction action,
  ) async {
    final ctrl = widget.controller;
    if (ctrl.selectedGroupId != group.id) {
      await ctrl.selectGroup(group.id);
    }
    if (!context.mounted) return;
    final l10n = AppLocalizations.of(context)!;

    switch (action) {
      case _GroupMenuAction.rename:
        final next = await showDialog<String>(
          context: context,
          builder: (_) => _SingleTextDialog(
            title: l10n.dialogRenameTitle,
            label: l10n.fieldGroupNameLabel,
            initialValue: group.name,
            confirmText: l10n.actionSaveName,
          ),
        );
        if (next != null && next.trim().isNotEmpty) {
          await ctrl.renameSelectedGroup(next);
        }
      case _GroupMenuAction.changeRoot:
        final currentRoot = (ctrl.groupStatus?['root'] as String?) ?? '';
        final next = await showDialog<String>(
          context: context,
          builder: (_) => _SingleTextDialog(
            title: l10n.dialogChangeRootTitle,
            label: l10n.fieldNewRootLabel,
            initialValue: currentRoot,
            confirmText: l10n.actionConfirmChange,
            mono: true,
            onPickDirectory: (initial) => ctrl.pickDirectory(initialDirectory: initial),
          ),
        );
        if (next != null && next.trim().isNotEmpty) {
          await ctrl.changeSelectedGroupRoot(next);
        }
      case _GroupMenuAction.toggleEnabled:
        await ctrl.setSelectedGroupEnabled(!group.enabled);
      case _GroupMenuAction.delete:
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(l10n.dialogDeleteGroupTitle),
            content: Text(l10n.dialogDeleteGroupContent(group.name)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(l10n.actionCancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: FilledButton.styleFrom(backgroundColor: AppPalette.crimson),
                child: Text(l10n.actionConfirmDelete),
              ),
            ],
          ),
        );
        if (ok == true) {
          await ctrl.deleteSelectedGroup();
        }
    }
  }
}

/// 左侧边栏（同步组外）：本机品牌与全局同步、同步组列表与组操作菜单、本机设置与锁定入口。
final class _OuterSidebar extends StatelessWidget {
  final AppController controller;
  final bool showingSettings;
  final ValueChanged<String> onSelectGroup;
  final VoidCallback onOpenSettings;
  final VoidCallback onCreateGroup;
  final VoidCallback onJoinGroup;
  final void Function(ManagementGroupRow group, _GroupMenuAction action) onGroupAction;

  const _OuterSidebar({
    required this.controller,
    required this.showingSettings,
    required this.onSelectGroup,
    required this.onOpenSettings,
    required this.onCreateGroup,
    required this.onJoinGroup,
    required this.onGroupAction,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final groups = controller.groups;
    final displayName = controller.nodeStatus?['displayName'] as String?;

    return Container(
      color: AppPalette.rail,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WindowDragArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: AppPalette.accent,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Icon(Icons.sync_alt, size: 15, color: Colors.white),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.appTitle,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: AppPalette.ink,
                          ),
                        ),
                        if (displayName != null && displayName.isNotEmpty)
                          Text(
                            displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5, color: AppPalette.muted),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: l10n.actionSyncAll,
                    onPressed: controller.busy ? null : controller.syncAll,
                    icon: const Icon(Icons.sync, size: 18, color: AppPalette.muted),
                    visualDensity: VisualDensity.compact,
                  ),
                  IconButton(
                    tooltip: l10n.tooltipRefreshStatus,
                    onPressed: controller.busy ? null : controller.refreshAll,
                    icon: const Icon(Icons.refresh, size: 18, color: AppPalette.muted),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 6),
            child: Text(
              l10n.sidebarGroupsTitle(groups.length),
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppPalette.muted,
              ),
            ),
          ),
          Expanded(
            child: groups.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Text(
                        l10n.sidebarEmptyHint,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppPalette.muted,
                          height: 1.5,
                        ),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    itemCount: groups.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 3),
                    itemBuilder: (_, index) {
                      final g = groups[index];
                      final selected = !showingSettings && g.id == controller.selectedGroupId;
                      return _SidebarGroupItem(
                        group: g,
                        selected: selected,
                        busy: controller.busy,
                        onTap: () => onSelectGroup(g.id),
                        onAction: (act) => onGroupAction(g, act),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: const Key('create_group_button'),
                    onPressed: controller.busy ? null : onCreateGroup,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                    ),
                    icon: const Icon(Icons.add, size: 16),
                    label: Text(
                      l10n.actionCreateGroup,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('join_group_button'),
                    onPressed: controller.busy ? null : onJoinGroup,
                    style: OutlinedButton.styleFrom(
                      backgroundColor: AppPalette.canvas,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                    ),
                    icon: const Icon(Icons.group_add_outlined, size: 15),
                    label: Text(
                      l10n.actionJoinGroup,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                  child: Text(
                    l10n.sidebarGlobalSection,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppPalette.muted,
                    ),
                  ),
                ),
                _SidebarNavRow(
                  key: const Key('sidebar_settings_button'),
                  icon: showingSettings ? Icons.settings : Icons.settings_outlined,
                  label: l10n.tabSettings,
                  selected: showingSettings,
                  onTap: onOpenSettings,
                ),
                const SizedBox(height: 2),
                Tooltip(
                  message: l10n.tooltipLockUi,
                  child: _SidebarNavRow(
                    icon: Icons.lock_outline,
                    label: l10n.tooltipLockUi,
                    selected: false,
                    onTap: controller.lock,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

final class _SidebarGroupItem extends StatelessWidget {
  final ManagementGroupRow group;
  final bool selected;
  final bool busy;
  final VoidCallback onTap;
  final ValueChanged<_GroupMenuAction> onAction;

  const _SidebarGroupItem({
    required this.group,
    required this.selected,
    required this.busy,
    required this.onTap,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Material(
      color: selected ? AppPalette.railActive : Colors.transparent,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        hoverColor: AppPalette.railHover,
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: selected ? Border.all(color: AppPalette.line) : null,
          ),
          padding: const EdgeInsets.fromLTRB(8, 8, 2, 8),
          child: Row(
            children: [
              Container(
                width: 3,
                height: 26,
                decoration: BoxDecoration(
                  color: selected ? AppPalette.accent : Colors.transparent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      group.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                        color: AppPalette.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: group.enabled ? AppPalette.signal : AppPalette.lineStrong,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          group.id,
                          style: AppTypography.mono(size: 11.5, color: AppPalette.muted),
                        ),
                        if (!group.enabled) ...[
                          const SizedBox(width: 6),
                          Text(
                            l10n.statusDisabled,
                            style: const TextStyle(fontSize: 11, color: AppPalette.muted),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              PopupMenuButton<_GroupMenuAction>(
                enabled: !busy,
                tooltip: l10n.tooltipGroupActions,
                icon: const Icon(Icons.more_horiz, size: 17, color: AppPalette.muted),
                padding: EdgeInsets.zero,
                onSelected: onAction,
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: _GroupMenuAction.rename,
                    child: Text(l10n.actionRename),
                  ),
                  PopupMenuItem(
                    value: _GroupMenuAction.changeRoot,
                    child: Text(l10n.actionChangeRoot),
                  ),
                  PopupMenuItem(
                    value: _GroupMenuAction.toggleEnabled,
                    child: Text(
                      group.enabled ? l10n.actionDisableGroup : l10n.actionEnableGroup,
                    ),
                  ),
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    value: _GroupMenuAction.delete,
                    child: Text(
                      l10n.actionDeleteGroup,
                      style: const TextStyle(color: AppPalette.crimson),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class _SidebarNavRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SidebarNavRow({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Material(
        color: selected ? AppPalette.railActive : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          hoverColor: AppPalette.railHover,
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              border: selected ? Border.all(color: AppPalette.line) : null,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 17,
                  color: selected ? AppPalette.accent : AppPalette.muted,
                ),
                const SizedBox(width: 10),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? AppPalette.ink : AppPalette.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

/// 右侧「同步组内」顶栏：仅呈现当前组标识、运行态、立即同步与 4 个组内分页。
final class _GroupWorkspaceHeader extends StatelessWidget {
  final AppController controller;
  final List<({String label, IconData icon, IconData activeIcon})> tabs;
  final int selectedTabIndex;
  final int conflictCount;
  final ValueChanged<int> onSelectTab;

  const _GroupWorkspaceHeader({
    required this.controller,
    required this.tabs,
    required this.selectedTabIndex,
    required this.conflictCount,
    required this.onSelectTab,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final group = controller.selectedGroup;
    final running = controller.groupStatus?['running'] == true;

    if (group == null) {
      return Container(
        decoration: const BoxDecoration(
          color: AppPalette.canvas,
          border: Border(bottom: BorderSide(color: AppPalette.line)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: WindowDragArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(28, 14, 16, 14),
                  child: Text(l10n.headerWorkbench, style: Theme.of(context).textTheme.titleLarge),
                ),
              ),
            ),
            const WindowCaptionButtons(height: 40),
          ],
        ),
      );
    }

    return Container(
      decoration: const BoxDecoration(
        color: AppPalette.canvas,
        border: Border(bottom: BorderSide(color: AppPalette.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: WindowDragArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(28, 12, 16, 10),
                    child: Row(
                      children: [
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
                              SnackBar(content: Text(l10n.snackbarGroupIdCopied(group.id))),
                            );
                          },
                          child: Tooltip(
                            message: l10n.tooltipCopyGroupId,
                            child: MonoTag(group.id),
                          ),
                        ),
                        const SizedBox(width: 10),
                        if (running)
                          StatusPill.signal(l10n.statusRunning)
                        else
                          StatusPill.neutral(l10n.statusDisabled),
                        const Spacer(),
                        if (controller.busy)
                          const Padding(
                            padding: EdgeInsets.only(right: 12),
                            child: SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        FilledButton.icon(
                          key: const Key('sync_group_button'),
                          onPressed:
                              (!running || controller.busy) ? null : controller.syncSelectedGroup,
                          icon: const Icon(Icons.sync, size: 16),
                          label: Text(l10n.actionSyncNow),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const WindowCaptionButtons(height: 40),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: tabs.indexed.map((entry) {
                  final (idx, tab) = entry;
                  final active = idx == selectedTabIndex;
                  final badge = idx == 1 && conflictCount > 0 ? conflictCount : null;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: InkWell(
                      onTap: () => onSelectTab(idx),
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: active ? AppPalette.accent : Colors.transparent,
                              width: 2,
                            ),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              active ? tab.activeIcon : tab.icon,
                              size: 16,
                              color: active ? AppPalette.accent : AppPalette.muted,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              tab.label,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                                color: active ? AppPalette.ink : AppPalette.muted,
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
          ),
        ],
      ),
    );
  }
}

final class _SettingsHeader extends StatelessWidget {
  final bool hasGroup;
  final VoidCallback onBackToGroup;

  const _SettingsHeader({required this.hasGroup, required this.onBackToGroup});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Container(
      decoration: const BoxDecoration(
        color: AppPalette.canvas,
        border: Border(bottom: BorderSide(color: AppPalette.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: WindowDragArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(28, 12, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(l10n.tabSettings, style: Theme.of(context).textTheme.titleLarge),
                          const SizedBox(height: 2),
                          Text(l10n.settingsSubtitle, style: Theme.of(context).textTheme.bodySmall),
                        ],
                      ),
                    ),
                    if (hasGroup)
                      OutlinedButton.icon(
                        onPressed: onBackToGroup,
                        icon: const Icon(Icons.arrow_back, size: 15),
                        label: Text(l10n.tooltipBackToGroup),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const WindowCaptionButtons(height: 40),
        ],
      ),
    );
  }
}

final class _GroupFormDialog extends StatefulWidget {
  final bool isJoin;
  final Future<String?> Function(String? initialDirectory) onPickDirectory;

  const _GroupFormDialog({
    required this.isJoin,
    required this.onPickDirectory,
  });

  @override
  State<_GroupFormDialog> createState() => _GroupFormDialogState();
}

final class _GroupFormDialogState extends State<_GroupFormDialog> {
  final _idCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _rootCtrl = TextEditingController();
  bool _picking = false;
  String? _pickError;

  @override
  void dispose() {
    _idCtrl.dispose();
    _nameCtrl.dispose();
    _rootCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickRoot() async {
    if (_picking) return;
    setState(() {
      _picking = true;
      _pickError = null;
    });
    try {
      final picked = await widget.onPickDirectory(_rootCtrl.text.trim());
      if (!mounted || picked == null || picked.isEmpty) return;
      setState(() {
        _rootCtrl.text = picked;
        if (_nameCtrl.text.trim().isEmpty) {
          final folderName = p.basename(picked).trim();
          if (folderName.isNotEmpty) {
            _nameCtrl.text = folderName;
          }
        }
      });
    } on PlatformException catch (e) {
      if (mounted) {
        setState(() => _pickError = e.message ?? e.code);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _pickError = e.toString());
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(widget.isJoin ? l10n.dialogJoinGroupTitle : l10n.dialogCreateGroupTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.isJoin ? l10n.dialogJoinGroupDesc : l10n.dialogCreateGroupDesc,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 16),
                if (widget.isJoin) ...[
                  TextField(
                    key: const Key('group_id_field'),
                    controller: _idCtrl,
                    style: AppTypography.mono(size: 13.5),
                    decoration: InputDecoration(
                      labelText: l10n.fieldGroupIdLabel,
                      hintText: l10n.fieldGroupIdHint,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  key: const Key('group_name_field'),
                  controller: _nameCtrl,
                  decoration: InputDecoration(
                    labelText: l10n.fieldGroupNameLabel,
                    hintText: l10n.fieldGroupNameHint,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('group_root_field'),
                        controller: _rootCtrl,
                        style: AppTypography.mono(size: 13),
                        decoration: InputDecoration(
                          labelText: l10n.fieldGroupRootLabel,
                          hintText: l10n.fieldGroupRootHint,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 44,
                      child: OutlinedButton.icon(
                        key: const Key('pick_root_directory_button'),
                        onPressed: _picking ? null : _pickRoot,
                        icon: const Icon(Icons.folder_open_outlined, size: 17),
                        label: Text(l10n.actionBrowseFolder),
                      ),
                    ),
                  ],
                ),
                if (_pickError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _pickError!,
                    key: const Key('group_pick_error'),
                    style: const TextStyle(fontSize: 12, color: AppPalette.crimson),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.actionCancel)),
        FilledButton(
          key: const Key('group_dialog_submit'),
          onPressed: _picking
              ? null
              : () => Navigator.pop(
                    context,
                    (id: _idCtrl.text, name: _nameCtrl.text, root: _rootCtrl.text),
                  ),
          child: Text(widget.isJoin ? l10n.actionJoinGroupSubmit : l10n.actionCreateGroupSubmit),
        ),
      ],
    );
  }
}

final class _SingleTextDialog extends StatefulWidget {
  final String title;
  final String label;
  final String initialValue;
  final String confirmText;
  final bool mono;
  final Future<String?> Function(String? initialDirectory)? onPickDirectory;

  const _SingleTextDialog({
    required this.title,
    required this.label,
    required this.initialValue,
    required this.confirmText,
    this.mono = false,
    this.onPickDirectory,
  });

  @override
  State<_SingleTextDialog> createState() => _SingleTextDialogState();
}

final class _SingleTextDialogState extends State<_SingleTextDialog> {
  late final TextEditingController _ctrl;
  bool _picking = false;
  String? _pickError;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _pickDir() async {
    final picker = widget.onPickDirectory;
    if (picker == null || _picking) return;
    setState(() {
      _picking = true;
      _pickError = null;
    });
    try {
      final picked = await picker(_ctrl.text.trim());
      if (!mounted || picked == null || picked.isEmpty) return;
      setState(() => _ctrl.text = picked);
    } on PlatformException catch (e) {
      if (mounted) {
        setState(() => _pickError = e.message ?? e.code);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _pickError = e.toString());
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final field = TextField(
      controller: _ctrl,
      style: widget.mono ? AppTypography.mono(size: 13) : null,
      decoration: InputDecoration(labelText: widget.label),
    );
    return AlertDialog(
      title: Text(widget.title),
      content: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: widget.onPickDirectory != null ? 440 : 340),
        child: SizedBox(
          width: double.maxFinite,
          child: widget.onPickDirectory == null
              ? field
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: field),
                        const SizedBox(width: 8),
                        SizedBox(
                          height: 44,
                          child: OutlinedButton.icon(
                            key: const Key('pick_single_directory_button'),
                            onPressed: _picking ? null : _pickDir,
                            icon: const Icon(Icons.folder_open_outlined, size: 17),
                            label: Text(l10n.actionBrowseFolder),
                          ),
                        ),
                      ],
                    ),
                    if (_pickError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _pickError!,
                        style: const TextStyle(fontSize: 12, color: AppPalette.crimson),
                      ),
                    ],
                  ],
                ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.actionCancel)),
        FilledButton(
          onPressed: _picking ? null : () => Navigator.pop(context, _ctrl.text),
          child: Text(widget.confirmText),
        ),
      ],
    );
  }
}
