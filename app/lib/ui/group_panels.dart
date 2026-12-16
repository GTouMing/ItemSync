import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:itemsync_core/itemsync_core.dart';

import '../state/app_controller.dart';

/// 概览与设备信任面板。
final class OverviewDevicesPanel extends StatelessWidget {
  final AppController controller;

  const OverviewDevicesPanel({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final group = controller.selectedGroup;
    final status = controller.groupStatus;
    if (group == null || status == null) {
      return const _EmptyGroupHint();
    }

    final running = status['running'] == true;
    final trustWarning = status['trustWarning'] == true;
    final lastError = status['lastError'] as String?;
    final lastRun = status['lastRun'] as Map<String, Object?>?;
    final theme = Theme.of(context);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(group.name, style: theme.textTheme.titleLarge),
                    Chip(
                      label: Text(group.id),
                      avatar: const Icon(Icons.tag, size: 16),
                    ),
                    Chip(
                      label: Text(running ? '运行中' : '已停用'),
                      backgroundColor: running
                          ? theme.colorScheme.primaryContainer
                          : theme.colorScheme.surfaceContainerHighest,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text('同步目录：${status['root'] ?? ''}'),
                if (running) ...[
                  const SizedBox(height: 4),
                  Text('监听端口：${status['port'] ?? '-'}  |  未解决冲突：${status['openConflicts'] ?? 0}'),
                ],
                if (lastRun != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    '最近同步：拉取 ${lastRun['pulled']} / 删除 ${lastRun['deleted']} / 冲突 ${lastRun['conflicts']} / 待推送 ${lastRun['pendingPush']}',
                  ),
                ],
                if (trustWarning) ...[
                  const SizedBox(height: 8),
                  Text(
                    '检测到局域网在线设备，但当前组尚未信任任何设备，请在下方开启信任开关。',
                    style: TextStyle(color: theme.colorScheme.tertiary),
                  ),
                ],
                if (lastError != null && lastError.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('最近错误：$lastError', style: TextStyle(color: theme.colorScheme.error)),
                ],
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      key: const Key('sync_group_button'),
                      onPressed: (!running || controller.busy) ? null : controller.syncSelectedGroup,
                      icon: const Icon(Icons.sync),
                      label: const Text('立即同步'),
                    ),
                    OutlinedButton.icon(
                      onPressed: controller.busy ? null : () => _showRenameDialog(context, group.name),
                      icon: const Icon(Icons.edit),
                      label: const Text('重命名'),
                    ),
                    OutlinedButton.icon(
                      onPressed: controller.busy
                          ? null
                          : () => _showChangeRootDialog(context, (status['root'] as String?) ?? ''),
                      icon: const Icon(Icons.folder_open),
                      label: const Text('更换目录'),
                    ),
                    OutlinedButton.icon(
                      onPressed: controller.busy
                          ? null
                          : () => controller.setSelectedGroupEnabled(!group.enabled),
                      icon: Icon(group.enabled ? Icons.pause : Icons.play_arrow),
                      label: Text(group.enabled ? '停用同步组' : '启用同步组'),
                    ),
                    TextButton.icon(
                      onPressed: controller.busy ? null : () => _confirmDelete(context, group.name),
                      icon: Icon(Icons.delete_outline, color: theme.colorScheme.error),
                      label: Text('移除同步组', style: TextStyle(color: theme.colorScheme.error)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text('局域网设备与成对信任', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        if (controller.devices.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('暂未发现同组局域网设备。确保对端已加入相同同步组 ID 且处于同一局域网。'),
            ),
          )
        else
          ...controller.devices.map(
            (dev) => Card(
              child: SwitchListTile(
                title: Text(dev.name),
                subtitle: Text('ID: ${dev.id}  |  状态: ${_presenceLabel(dev.presence)}'),
                secondary: Icon(
                  dev.presence == 'ONLINE' ? Icons.devices : Icons.devices_other,
                  color: dev.presence == 'ONLINE' ? theme.colorScheme.primary : null,
                ),
                value: dev.locallyTrusted,
                onChanged: controller.busy
                    ? null
                    : (val) => controller.setDeviceTrust(dev.id, val),
              ),
            ),
          ),
      ],
    );
  }

  static String _presenceLabel(String raw) => switch (raw) {
        'ONLINE' => '在线',
        'OFFLINE' => '离线',
        _ => '未检查',
      };

  Future<void> _showRenameDialog(BuildContext context, String currentName) async {
    final next = await showDialog<String>(
      context: context,
      builder: (_) => _SingleTextDialog(
        title: '重命名同步组',
        label: '同步组名称',
        initialValue: currentName,
        confirmText: '保存',
      ),
    );
    if (next != null && next.trim().isNotEmpty) {
      await controller.renameSelectedGroup(next);
    }
  }

  Future<void> _showChangeRootDialog(BuildContext context, String currentRoot) async {
    final next = await showDialog<String>(
      context: context,
      builder: (_) => _SingleTextDialog(
        title: '更换同步根目录',
        label: '新同步目录路径',
        initialValue: currentRoot,
        confirmText: '确认更换',
      ),
    );
    if (next != null && next.trim().isNotEmpty) {
      await controller.changeSelectedGroupRoot(next);
    }
  }

  Future<void> _confirmDelete(BuildContext context, String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认移除同步组'),
        content: Text('将移除同步组“$name”的配置、历史元数据与设备信任记录，磁盘上的同步目录文件会被保留。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('确认移除')),
        ],
      ),
    );
    if (ok == true) {
      await controller.deleteSelectedGroup();
    }
  }
}

/// 冲突处理面板。
final class ConflictsPanel extends StatelessWidget {
  final AppController controller;

  const ConflictsPanel({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    if (controller.selectedGroup == null) return const _EmptyGroupHint();
    final conflicts = controller.conflicts;
    if (conflicts.isEmpty) {
      return const Center(child: Text('当前同步组没有未处理的冲突。'));
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: conflicts.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final item = conflicts[index];
        final conflictId = item['id'] as String;
        final path = item['path'] as String;
        final copyPath = item['copyPath'] as String?;
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(path, style: Theme.of(context).textTheme.titleMedium),
                if (copyPath != null) ...[
                  const SizedBox(height: 4),
                  Text('冲突副本：$copyPath'),
                ],
                const SizedBox(height: 4),
                Text('检测时间：${item['detectedAt']}'),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      onPressed: controller.busy
                          ? null
                          : () => controller.resolveConflict(conflictId, ConflictResolution.keepLocal),
                      child: const Text('保留本地'),
                    ),
                    OutlinedButton(
                      onPressed: controller.busy
                          ? null
                          : () => controller.resolveConflict(conflictId, ConflictResolution.keepRemote),
                      child: const Text('保留远端'),
                    ),
                    TextButton(
                      onPressed: controller.busy
                          ? null
                          : () => controller.resolveConflict(conflictId, ConflictResolution.keepBoth),
                      child: const Text('保留两份'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// CAS 文件级版本历史与恢复面板。
final class HistoryPanel extends StatelessWidget {
  final AppController controller;

  const HistoryPanel({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    if (controller.selectedGroup == null) return const _EmptyGroupHint();
    final items = controller.historyItems;
    if (items.isEmpty) {
      return const Center(child: Text('暂无已索引的文件版本，点击“立即同步”扫描本地目录后可查看版本历史。'));
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 6),
      itemBuilder: (context, index) {
        final item = items[index];
        final itemId = item['id'] as String;
        final path = item['path'] as String;
        return Card(
          child: ListTile(
            leading: const Icon(Icons.history),
            title: Text(path),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _showVersionsSheet(context, itemId, path),
          ),
        );
      },
    );
  }

  Future<void> _showVersionsSheet(BuildContext context, String itemId, String path) async {
    final versions = controller.versionsOf(itemId);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('历史版本：$path', style: Theme.of(ctx).textTheme.titleMedium),
            const SizedBox(height: 12),
            if (versions.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('该文件尚无历史快照。'),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: versions.length,
                  itemBuilder: (_, idx) {
                    final v = versions[idx];
                    final versionId = v['id'] as String;
                    return ListTile(
                      title: Text('大小 ${v['size']} 字节'),
                      subtitle: Text('记录时间：${v['createdAt']}'),
                      trailing: FilledButton.tonal(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await controller.restoreVersion(itemId, versionId);
                        },
                        child: const Text('恢复此版本'),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 同步触发规则面板（目录变更 + 定时闹钟）。
final class RulesPanel extends StatelessWidget {
  final AppController controller;

  const RulesPanel({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    if (controller.selectedGroup == null) return const _EmptyGroupHint();
    final rules = controller.rules;

    return Scaffold(
      body: rules.isEmpty
          ? const Center(child: Text('尚未配置自动触发规则，可点击右下角添加目录监听或定时闹钟。'))
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: rules.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final rule = rules[index];
                final id = rule['id'] as String;
                final enabled = rule['enabled'] == true;
                return Card(
                  child: ListTile(
                    leading: Icon(
                      rule['kind'] == 'directory' ? Icons.folder_copy : Icons.alarm,
                    ),
                    title: Text(rule['readable'] as String),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Switch(
                          value: enabled,
                          onChanged: controller.busy
                              ? null
                              : (val) => controller.setRuleEnabled(id, val),
                        ),
                        IconButton(
                          tooltip: '删除规则',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: controller.busy ? null : () => controller.deleteRule(id),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: controller.busy ? null : () => _showAddRuleDialog(context),
        icon: const Icon(Icons.add),
        label: const Text('添加规则'),
      ),
    );
  }

  Future<void> _showAddRuleDialog(BuildContext context) async {
    final config = await showDialog<TriggerConfig>(
      context: context,
      builder: (_) => const _AddRuleDialog(),
    );
    if (config != null) {
      await controller.addRule(config);
    }
  }
}

final class _SingleTextDialog extends StatefulWidget {
  final String title;
  final String label;
  final String initialValue;
  final String confirmText;

  const _SingleTextDialog({
    required this.title,
    required this.label,
    required this.initialValue,
    required this.confirmText,
  });

  @override
  State<_SingleTextDialog> createState() => _SingleTextDialogState();
}

final class _SingleTextDialogState extends State<_SingleTextDialog> {
  late final TextEditingController _ctrl;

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

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          controller: _ctrl,
          decoration: InputDecoration(labelText: widget.label, border: const OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(context, _ctrl.text),
            child: Text(widget.confirmText),
          ),
        ],
      );
}

final class _AddRuleDialog extends StatefulWidget {
  const _AddRuleDialog();

  @override
  State<_AddRuleDialog> createState() => _AddRuleDialogState();
}

final class _AddRuleDialogState extends State<_AddRuleDialog> {
  String _mode = 'directory';
  final _timeCtrl = TextEditingController(text: '23:00');
  final Set<String> _selectedDays = {'MONDAY', 'WEDNESDAY', 'FRIDAY'};

  static const _dayLabels = {
    'MONDAY': '周一',
    'TUESDAY': '周二',
    'WEDNESDAY': '周三',
    'THURSDAY': '周四',
    'FRIDAY': '周五',
    'SATURDAY': '周六',
    'SUNDAY': '周日',
  };

  @override
  void dispose() {
    _timeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('新增同步触发规则'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'directory', label: Text('目录变更')),
                ButtonSegment(value: 'alarm', label: Text('定时闹钟')),
              ],
              selected: {_mode},
              onSelectionChanged: (next) => setState(() => _mode = next.first),
            ),
            if (_mode == 'alarm') ...[
              const SizedBox(height: 16),
              TextField(
                controller: _timeCtrl,
                decoration: const InputDecoration(
                  labelText: '触发时间 (HH:mm)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _dayLabels.entries.map((entry) {
                  final selected = _selectedDays.contains(entry.key);
                  return FilterChip(
                    label: Text(entry.value),
                    selected: selected,
                    onSelected: (v) => setState(() {
                      if (v) {
                        _selectedDays.add(entry.key);
                      } else if (_selectedDays.length > 1) {
                        _selectedDays.remove(entry.key);
                      }
                    }),
                  );
                }).toList(),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
            onPressed: () {
              final TriggerConfig config = _mode == 'directory'
                  ? const DirectoryTriggerConfig()
                  : AlarmTriggerConfig(
                      days: _selectedDays,
                      time: _timeCtrl.text.trim(),
                      zone: DateTime.now().timeZoneName,
                    );
              Navigator.pop(context, config);
            },
            child: const Text('添加'),
          ),
        ],
      );
}

/// 节点状态与本机设置面板（包含供 Vue 演示端联调的本地 HTTP 地址）。
final class SettingsPanel extends StatelessWidget {
  final AppController controller;

  const SettingsPanel({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final status = controller.nodeStatus ?? const {};
    final httpOrigin = controller.managementHttpOrigin;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('本机节点身份', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                Text('节点名称：${status['displayName'] ?? '-'}'),
                Text('Node ID：${status['nodeId'] ?? '-'}'),
                Text('Device ID：${status['deviceId'] ?? '-'}'),
                Text('同步端口：${status['port'] ?? '-'}'),
                const SizedBox(height: 4),
                SelectableText('指纹：${status['fingerprint'] ?? '-'}'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('数据目录与 Vue 演示端联调', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                SelectableText('数据目录：${controller.dataDirPath}'),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: controller.openDataDir,
                  icon: const Icon(Icons.folder),
                  label: const Text('打开数据目录'),
                ),
                if (httpOrigin != null) ...[
                  const Divider(height: 24),
                  SelectableText('本地管理 HTTP 服务：$httpOrigin'),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: httpOrigin.toString()));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已复制本地管理服务地址')),
                      );
                    },
                    icon: const Icon(Icons.copy),
                    label: const Text('复制地址'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

final class _EmptyGroupHint extends StatelessWidget {
  const _EmptyGroupHint();

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('请先在左侧新建或加入一个同步组。'),
        ),
      );
}
