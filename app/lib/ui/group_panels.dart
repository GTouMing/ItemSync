import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:itemsync_core/itemsync_core.dart';

import '../state/app_controller.dart';
import 'design_tokens.dart';

/// 概览与局域网成对信任矩阵面板。
final class OverviewDevicesPanel extends StatelessWidget {
  final AppController controller;
  final VoidCallback? onCreateGroup;
  final VoidCallback? onJoinGroup;

  const OverviewDevicesPanel({
    super.key,
    required this.controller,
    this.onCreateGroup,
    this.onJoinGroup,
  });

  @override
  Widget build(BuildContext context) {
    final group = controller.selectedGroup;
    final status = controller.groupStatus;
    if (group == null || status == null) {
      return _ZeroGroupEmptyState(
        onCreateGroup: onCreateGroup,
        onJoinGroup: onJoinGroup,
      );
    }

    final running = status['running'] == true;
    final trustWarning = status['trustWarning'] == true;
    final lastError = status['lastError'] as String?;
    final lastRun = status['lastRun'] as Map<String, Object?>?;
    final openConflicts = (status['openConflicts'] as int?) ?? 0;
    final rootPath = (status['root'] as String?) ?? '';
    final portText = running ? '${status['port'] ?? '-'}' : '未监听';

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 720;
        return ListView(
          padding: EdgeInsets.all(isWide ? 24 : 16),
          children: [
            BenchSurface(
              topAccent: running ? AppPalette.signal : AppPalette.borderStrong,
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '同步根目录',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppPalette.muted,
                              ),
                            ),
                            const SizedBox(height: 4),
                            SelectableText(
                              rootPath,
                              style: AppTypography.mono(size: 13.5, weight: FontWeight.w500),
                            ),
                          ],
                        ),
                      ),
                      if (isWide) ...[
                        const SizedBox(width: 16),
                        FilledButton.icon(
                          key: const Key('sync_group_button'),
                          onPressed:
                              (!running || controller.busy) ? null : controller.syncSelectedGroup,
                          icon: const Icon(Icons.sync, size: 17),
                          label: const Text('立即同步'),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Divider(height: 1),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 28,
                    runSpacing: 12,
                    children: [
                      _TelemetryCell(label: '运行状态', value: running ? '正在监听' : '已停用'),
                      _TelemetryCell(label: '同步端口', value: portText, mono: true),
                      _TelemetryCell(
                        label: '未处理冲突',
                        value: '$openConflicts 项',
                        mono: true,
                        highlightColor: openConflicts > 0 ? AppPalette.crimson : null,
                      ),
                      _TelemetryCell(
                        label: '局域网已知设备',
                        value: '${controller.devices.length} 台',
                        mono: true,
                      ),
                      if (lastRun != null)
                        _TelemetryCell(
                          label: '最近同步计数',
                          value:
                              '拉取 ${lastRun['pulled']} / 删除 ${lastRun['deleted']} / 冲突 ${lastRun['conflicts']} / 待推 ${lastRun['pendingPush']}',
                          mono: true,
                        ),
                    ],
                  ),
                  if (trustWarning) ...[
                    const SizedBox(height: 14),
                    _CalloutStrip(
                      icon: Icons.gpp_maybe_outlined,
                      foreground: AppPalette.amber,
                      background: AppPalette.amberSoft,
                      text: '检测到同组局域网在线设备，但当前尚未信任任何设备。请在下方成对信任列表中核对设备 ID 后开启信任。',
                    ),
                  ],
                  if (lastError != null && lastError.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _CalloutStrip(
                      icon: Icons.error_outline,
                      foreground: AppPalette.crimson,
                      background: AppPalette.crimsonSoft,
                      text: '最近同步错误：$lastError',
                    ),
                  ],
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (!isWide)
                        FilledButton.icon(
                          key: const Key('sync_group_button'),
                          onPressed:
                              (!running || controller.busy) ? null : controller.syncSelectedGroup,
                          icon: const Icon(Icons.sync, size: 17),
                          label: const Text('立即同步'),
                        ),
                      OutlinedButton.icon(
                        onPressed:
                            controller.busy ? null : () => _showRenameDialog(context, group.name),
                        icon: const Icon(Icons.edit_outlined, size: 16),
                        label: const Text('重命名'),
                      ),
                      OutlinedButton.icon(
                        onPressed: controller.busy
                            ? null
                            : () => _showChangeRootDialog(context, rootPath),
                        icon: const Icon(Icons.folder_open_outlined, size: 16),
                        label: const Text('更换目录'),
                      ),
                      OutlinedButton.icon(
                        onPressed: controller.busy
                            ? null
                            : () => controller.setSelectedGroupEnabled(!group.enabled),
                        icon: Icon(
                          group.enabled ? Icons.pause_circle_outline : Icons.play_circle_outline,
                          size: 16,
                        ),
                        label: Text(group.enabled ? '停用同步组' : '启用同步组'),
                      ),
                      TextButton.icon(
                        onPressed:
                            controller.busy ? null : () => _confirmDelete(context, group.name),
                        style: TextButton.styleFrom(foregroundColor: AppPalette.crimson),
                        icon: const Icon(Icons.delete_outline, size: 17),
                        label: const Text('移除同步组'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 10,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('局域网设备与成对信任', style: Theme.of(context).textTheme.titleMedium),
                Text(
                  '两端各自确认信任后才允许交换清单与文件',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            const SizedBox(height: 10),
            _PeerTrustMatrix(
              devices: controller.devices,
              groupEnabled: group.enabled,
              busy: controller.busy,
              isWide: isWide,
              onToggleTrust: (deviceId, trusted) => controller.setDeviceTrust(deviceId, trusted),
            ),
          ],
        );
      },
    );
  }

  Future<void> _showRenameDialog(BuildContext context, String currentName) async {
    final next = await showDialog<String>(
      context: context,
      builder: (_) => _SingleTextDialog(
        title: '重命名同步组',
        label: '同步组名称',
        initialValue: currentName,
        confirmText: '保存名称',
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
        mono: true,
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
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: AppPalette.crimson),
            child: const Text('确认移除'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await controller.deleteSelectedGroup();
    }
  }
}

/// 成对信任矩阵：宽屏表格式四列对齐，窄屏分行清晰呈现「在线 / 本机信任 / 远端信任」三项独立状态。
final class _PeerTrustMatrix extends StatelessWidget {
  final List<ManagementDeviceRow> devices;
  final bool groupEnabled;
  final bool busy;
  final bool isWide;
  final void Function(String deviceId, bool trusted) onToggleTrust;

  const _PeerTrustMatrix({
    required this.devices,
    required this.groupEnabled,
    required this.busy,
    required this.isWide,
    required this.onToggleTrust,
  });

  @override
  Widget build(BuildContext context) {
    if (devices.isEmpty) {
      return BenchSurface(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: AppPalette.surfaceSubtle,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppPalette.border),
              ),
              child: const Icon(Icons.radar, size: 20, color: AppPalette.muted),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '暂未发现同组局域网设备',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    groupEnabled
                        ? '请确认另一台设备已加入相同的 8 位同步组 ID，且位于同一局域网并允许 UDP 组播发现。'
                        : '当前同步组已停用，启用后将恢复局域网设备发现。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return BenchSurface(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isWide)
            Container(
              color: AppPalette.surfaceSubtle,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              child: const Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: Text(
                      '设备与标识',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppPalette.muted,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      '在线状态',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppPalette.muted,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      '本机信任对方',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppPalette.muted,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      '对方信任与链路状态',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppPalette.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          for (var i = 0; i < devices.length; i++) ...[
            if (isWide || i > 0) const Divider(height: 1),
            _PeerRow(
              device: devices[i],
              groupEnabled: groupEnabled,
              busy: busy,
              isWide: isWide,
              onToggleTrust: (v) => onToggleTrust(devices[i].id, v),
            ),
          ],
        ],
      ),
    );
  }
}

final class _PeerRow extends StatelessWidget {
  final ManagementDeviceRow device;
  final bool groupEnabled;
  final bool busy;
  final bool isWide;
  final ValueChanged<bool> onToggleTrust;

  const _PeerRow({
    required this.device,
    required this.groupEnabled,
    required this.busy,
    required this.isWide,
    required this.onToggleTrust,
  });

  @override
  Widget build(BuildContext context) {
    final presencePill = _presencePill(device.presence, groupEnabled);
    final remoteText = _remoteTrustText(device.remoteTrust, groupEnabled);
    final summary = _trustSummary(device.locallyTrusted, device.remoteTrust, groupEnabled);

    if (isWide) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Row(
          children: [
            Expanded(
              flex: 4,
              child: Row(
                children: [
                  Icon(
                    device.presence == 'ONLINE' ? Icons.devices : Icons.devices_other,
                    size: 19,
                    color: device.presence == 'ONLINE' ? AppPalette.cobalt : AppPalette.muted,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          device.name,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          device.id,
                          style: AppTypography.mono(size: 11.5, color: AppPalette.muted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(flex: 2, child: Align(alignment: Alignment.centerLeft, child: presencePill)),
            Expanded(
              flex: 2,
              child: Row(
                children: [
                  Switch(
                    value: device.locallyTrusted,
                    onChanged: busy ? null : onToggleTrust,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    device.locallyTrusted ? '已信任' : '未信任',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: device.locallyTrusted ? AppPalette.signal : AppPalette.muted,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '对方：$remoteText',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    summary,
                    style: const TextStyle(fontSize: 12, color: AppPalette.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      device.name,
                      style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      device.id,
                      style: AppTypography.mono(size: 11.5, color: AppPalette.muted),
                    ),
                  ],
                ),
              ),
              Switch(
                value: device.locallyTrusted,
                onChanged: busy ? null : onToggleTrust,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              presencePill,
              StatusPill(
                label: '本机：${device.locallyTrusted ? '已信任' : '未信任'}',
                foreground: device.locallyTrusted ? AppPalette.signal : AppPalette.muted,
                background: device.locallyTrusted ? AppPalette.signalSoft : AppPalette.surfaceSubtle,
              ),
              StatusPill.neutral('对方：$remoteText'),
            ],
          ),
          const SizedBox(height: 6),
          Text(summary, style: const TextStyle(fontSize: 12, color: AppPalette.muted)),
        ],
      ),
    );
  }

  static Widget _presencePill(String raw, bool enabled) {
    if (!enabled) return const StatusPill.neutral('未检测（组已停用）');
    return switch (raw) {
      'ONLINE' => const StatusPill.signal('在线'),
      'OFFLINE' => const StatusPill.neutral('离线'),
      _ => const StatusPill.neutral('未检测'),
    };
  }

  static String _remoteTrustText(String raw, bool enabled) {
    if (!enabled) return '未知';
    return switch (raw) {
      'TRUSTED' => '已信任本机',
      'NOT_TRUSTED' || 'UNTRUSTED' => '未信任本机',
      _ => '未知',
    };
  }

  static String _trustSummary(bool local, String remote, bool enabled) {
    final effectiveRemote = enabled ? remote : 'UNKNOWN';
    if (local && effectiveRemote == 'TRUSTED') return '双方均已确认信任';
    if (local && (effectiveRemote == 'NOT_TRUSTED' || effectiveRemote == 'UNTRUSTED')) {
      return '本机已信任，等待对方确认';
    }
    if (local) return '本机已信任，对方信任状态未知';
    if (effectiveRemote == 'TRUSTED') return '对方已信任本机，本机尚未开启信任';
    return '本机未信任该设备，不会同步文件';
  }
}

/// 冲突处理面板。
final class ConflictsPanel extends StatelessWidget {
  final AppController controller;

  const ConflictsPanel({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    if (controller.selectedGroup == null) {
      return const _SelectGroupPlaceholder(message: '请先选择或创建一个同步组以查看冲突记录。');
    }
    final conflicts = controller.conflicts;
    if (conflicts.isEmpty) {
      return const _QuietEmptyState(
        icon: Icons.verified_outlined,
        title: '当前同步组没有未处理的冲突',
        description: '当两台设备同时修改同一文件时，系统会自动保留冲突副本并在此列出，供你决定保留哪一版。',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(24),
      itemCount: conflicts.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final item = conflicts[index];
        final conflictId = item['id'] as String;
        final path = item['path'] as String;
        final copyPath = item['copyPath'] as String?;
        final detectedAt = _formatIsoTime(item['detectedAt'] as String?);
        return BenchSurface(
          topAccent: AppPalette.crimson,
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const StatusPill.crimson('待处理冲突'),
                  const SizedBox(width: 10),
                  Text('发现时间：$detectedAt', style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
              const SizedBox(height: 10),
              SelectableText(
                path,
                style: AppTypography.mono(size: 14, weight: FontWeight.w600),
              ),
              if (copyPath != null) ...[
                const SizedBox(height: 6),
                Text(
                  '本地冲突副本：$copyPath',
                  style: AppTypography.mono(size: 12.5, color: AppPalette.muted),
                ),
              ],
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: controller.busy
                        ? null
                        : () =>
                            controller.resolveConflict(conflictId, ConflictResolution.keepLocal),
                    child: const Text('保留本地'),
                  ),
                  OutlinedButton(
                    onPressed: controller.busy
                        ? null
                        : () =>
                            controller.resolveConflict(conflictId, ConflictResolution.keepRemote),
                    child: const Text('保留远端'),
                  ),
                  TextButton(
                    onPressed: controller.busy
                        ? null
                        : () =>
                            controller.resolveConflict(conflictId, ConflictResolution.keepBoth),
                    child: const Text('保留两份'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// CAS 文件级版本历史面板：宽屏采用左右双栏实时检视快照，窄屏点击文件滑出底部快照列表。
final class HistoryPanel extends StatefulWidget {
  final AppController controller;

  const HistoryPanel({super.key, required this.controller});

  @override
  State<HistoryPanel> createState() => _HistoryPanelState();
}

final class _HistoryPanelState extends State<HistoryPanel> {
  String? _selectedItemId;

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    if (ctrl.selectedGroup == null) {
      return const _SelectGroupPlaceholder(message: '请先选择或创建一个同步组以查看文件版本历史。');
    }
    final items = ctrl.historyItems;
    if (items.isEmpty) {
      return const _QuietEmptyState(
        icon: Icons.history,
        title: '暂无已索引的文件版本',
        description: '回到「概览与设备」点击“立即同步”扫描本地根目录后，文件快照会自动记录到 CAS 版本库。',
      );
    }

    final validSelection = items.any((i) => i['id'] == _selectedItemId)
        ? _selectedItemId
        : (items.first['id'] as String);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 760;
        if (!isWide) {
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final item = items[index];
              final itemId = item['id'] as String;
              final path = item['path'] as String;
              return BenchSurface(
                padding: EdgeInsets.zero,
                child: ListTile(
                  leading: const Icon(Icons.description_outlined, color: AppPalette.cobalt),
                  title: Text(path, style: AppTypography.mono(size: 13)),
                  trailing: const Icon(Icons.chevron_right, color: AppPalette.muted),
                  onTap: () => _showVersionsSheet(context, itemId, path),
                ),
              );
            },
          );
        }

        final selectedItem = items.firstWhere((i) => i['id'] == validSelection);
        final selectedPath = selectedItem['path'] as String;
        final versions = ctrl.versionsOf(validSelection!);

        return Padding(
          padding: const EdgeInsets.all(24),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 5,
                child: BenchSurface(
                  padding: EdgeInsets.zero,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        color: AppPalette.surfaceSubtle,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                        child: Text(
                          '已追踪文件 (${items.length})',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppPalette.muted,
                          ),
                        ),
                      ),
                      const Divider(height: 1),
                      Expanded(
                        child: ListView.separated(
                          itemCount: items.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, index) {
                            final item = items[index];
                            final id = item['id'] as String;
                            final path = item['path'] as String;
                            final active = id == validSelection;
                            return Material(
                              color: active ? AppPalette.cobaltSoft : AppPalette.surface,
                              child: InkWell(
                                onTap: () => setState(() => _selectedItemId = id),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.description_outlined,
                                        size: 17,
                                        color: active ? AppPalette.cobalt : AppPalette.muted,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          path,
                                          style: AppTypography.mono(
                                            size: 13,
                                            weight: active ? FontWeight.w600 : FontWeight.w400,
                                            color: active ? AppPalette.cobaltDark : AppPalette.ink,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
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
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                flex: 6,
                child: BenchSurface(
                  padding: EdgeInsets.zero,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        color: AppPalette.surfaceSubtle,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                        child: Text(
                          'CAS 历史快照：$selectedPath',
                          style: AppTypography.mono(
                            size: 12.5,
                            weight: FontWeight.w600,
                            color: AppPalette.ink,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const Divider(height: 1),
                      Expanded(
                        child: versions.isEmpty
                            ? const Center(
                                child: Text(
                                  '该文件尚无历史快照。',
                                  style: TextStyle(color: AppPalette.muted),
                                ),
                              )
                            : ListView.separated(
                                padding: const EdgeInsets.all(16),
                                itemCount: versions.length,
                                separatorBuilder: (_, __) => const SizedBox(height: 10),
                                itemBuilder: (_, idx) {
                                  final v = versions[idx];
                                  final versionId = v['id'] as String;
                                  final isLatest = idx == 0;
                                  return Container(
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: AppPalette.surfaceSubtle,
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: AppPalette.border),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Text(
                                                    _formatBytes((v['size'] as int?) ?? 0),
                                                    style: AppTypography.mono(
                                                      size: 13.5,
                                                      weight: FontWeight.w600,
                                                    ),
                                                  ),
                                                  if (isLatest) ...[
                                                    const SizedBox(width: 8),
                                                    const StatusPill.signal('当前版本', showDot: false),
                                                  ],
                                                ],
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                '记录时间：${_formatIsoTime(v['createdAt'] as String?)}',
                                                style: Theme.of(context).textTheme.bodySmall,
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        OutlinedButton.icon(
                                          onPressed: ctrl.busy
                                              ? null
                                              : () => ctrl.restoreVersion(validSelection, versionId),
                                          icon: const Icon(Icons.restore, size: 16),
                                          label: const Text('恢复此版本'),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showVersionsSheet(BuildContext context, String itemId, String path) async {
    final versions = widget.controller.versionsOf(itemId);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppPalette.surface,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('历史版本：$path', style: AppTypography.mono(size: 14, weight: FontWeight.w600)),
            const SizedBox(height: 12),
            if (versions.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('该文件尚无历史快照。'),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: versions.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, idx) {
                    final v = versions[idx];
                    final versionId = v['id'] as String;
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        _formatBytes((v['size'] as int?) ?? 0),
                        style: AppTypography.mono(size: 13.5, weight: FontWeight.w600),
                      ),
                      subtitle: Text('记录时间：${_formatIsoTime(v['createdAt'] as String?)}'),
                      trailing: OutlinedButton(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await widget.controller.restoreVersion(itemId, versionId);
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

/// 同步触发规则面板（目录变更 + 定时闹钟），顶栏内置“添加规则”按钮，避免悬浮按钮遮挡列表。
final class RulesPanel extends StatelessWidget {
  final AppController controller;

  const RulesPanel({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    if (controller.selectedGroup == null) {
      return const _SelectGroupPlaceholder(message: '请先选择或创建一个同步组以配置同步规则。');
    }
    final rules = controller.rules;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('自动触发规则 (${rules.length})',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 2),
                  Text(
                    '支持目录文件变更防抖触发，或按周与固定时间定时同步。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            FilledButton.icon(
              onPressed: controller.busy ? null : () => _showAddRuleDialog(context),
              icon: const Icon(Icons.add, size: 17),
              label: const Text('添加规则'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (rules.isEmpty)
          const BenchSurface(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 28),
            child: Text(
              '尚未配置自动触发规则，可点击右上角“添加规则”启用目录监听或定时闹钟。',
              style: TextStyle(color: AppPalette.muted),
            ),
          )
        else
          BenchSurface(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < rules.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  _RuleRow(
                    rule: rules[i],
                    busy: controller.busy,
                    onToggle: (v) => controller.setRuleEnabled(rules[i]['id'] as String, v),
                    onDelete: () => controller.deleteRule(rules[i]['id'] as String),
                  ),
                ],
              ],
            ),
          ),
      ],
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

final class _RuleRow extends StatelessWidget {
  final Map<String, Object?> rule;
  final bool busy;
  final ValueChanged<bool> onToggle;
  final VoidCallback onDelete;

  const _RuleRow({
    required this.rule,
    required this.busy,
    required this.onToggle,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final isDirectory = rule['kind'] == 'directory';
    final enabled = rule['enabled'] == true;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: enabled ? AppPalette.cobaltSoft : AppPalette.surfaceSubtle,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Icon(
              isDirectory ? Icons.folder_copy_outlined : Icons.alarm,
              size: 18,
              color: enabled ? AppPalette.cobalt : AppPalette.muted,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  rule['readable'] as String,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 2),
                Text(
                  isDirectory ? '目录变更触发' : '定时闹钟触发',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          Switch(value: enabled, onChanged: busy ? null : onToggle),
          const SizedBox(width: 4),
          IconButton(
            tooltip: '删除规则',
            icon: const Icon(Icons.delete_outline, size: 19, color: AppPalette.muted),
            onPressed: busy ? null : onDelete,
          ),
        ],
      ),
    );
  }
}

/// 节点规格与本机设置面板（含本地回环 HTTP 演示地址）。
final class SettingsPanel extends StatelessWidget {
  final AppController controller;

  const SettingsPanel({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final status = controller.nodeStatus ?? const {};
    final httpOrigin = controller.managementHttpOrigin;
    final fingerprint = (status['fingerprint'] as String?) ?? '-';

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        BenchSurface(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('本机节点身份', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 14),
              _SpecRow(label: '节点名称', value: '${status['displayName'] ?? '-'}'),
              const Divider(height: 20),
              _SpecRow(label: 'Node ID', value: '${status['nodeId'] ?? '-'}', mono: true),
              const Divider(height: 20),
              _SpecRow(label: 'Device ID', value: '${status['deviceId'] ?? '-'}', mono: true),
              const Divider(height: 20),
              _SpecRow(label: '局域网同步端口', value: '${status['port'] ?? '-'}', mono: true),
              const Divider(height: 20),
              _SpecRow(
                label: 'TLS 证书指纹',
                value: fingerprint,
                mono: true,
                trailing: IconButton(
                  tooltip: '复制证书指纹',
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: fingerprint));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已复制证书指纹')),
                    );
                  },
                  icon: const Icon(Icons.copy, size: 17),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        BenchSurface(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('数据存储与 Web 演示端联调', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 14),
              _SpecRow(
                label: '本地数据目录',
                value: controller.dataDirPath,
                mono: true,
                trailing: OutlinedButton.icon(
                  onPressed: controller.openDataDir,
                  icon: const Icon(Icons.folder_open_outlined, size: 16),
                  label: const Text('打开目录'),
                ),
              ),
              if (httpOrigin != null) ...[
                const Divider(height: 24),
                _SpecRow(
                  label: '本地管理 HTTP 服务',
                  value: httpOrigin.toString(),
                  mono: true,
                  trailing: OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: httpOrigin.toString()));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已复制本地管理服务地址')),
                      );
                    },
                    icon: const Icon(Icons.copy, size: 16),
                    label: const Text('复制地址'),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '该地址仅绑定本机回环 127.0.0.1，用于连接标准 Vue 3 课程设计演示端。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

final class _TelemetryCell extends StatelessWidget {
  final String label;
  final String value;
  final bool mono;
  final Color? highlightColor;

  const _TelemetryCell({
    required this.label,
    required this.value,
    this.mono = false,
    this.highlightColor,
  });

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: AppPalette.muted)),
          const SizedBox(height: 3),
          Text(
            value,
            style: mono
                ? AppTypography.mono(
                    size: 13.5,
                    weight: FontWeight.w600,
                    color: highlightColor ?? AppPalette.ink,
                  )
                : TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: highlightColor ?? AppPalette.ink,
                  ),
          ),
        ],
      );
}

final class _CalloutStrip extends StatelessWidget {
  final IconData icon;
  final Color foreground;
  final Color background;
  final String text;

  const _CalloutStrip({
    required this.icon,
    required this.foreground,
    required this.background,
    required this.text,
  });

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: foreground.withValues(alpha: 0.28)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, size: 17, color: foreground),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: TextStyle(fontSize: 13, color: foreground, height: 1.45),
              ),
            ),
          ],
        ),
      );
}

final class _SpecRow extends StatelessWidget {
  final String label;
  final String value;
  final bool mono;
  final Widget? trailing;

  const _SpecRow({
    required this.label,
    required this.value,
    this.mono = false,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, color: AppPalette.muted),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: mono
                  ? AppTypography.mono(size: 13, color: AppPalette.ink)
                  : const TextStyle(fontSize: 13.5, color: AppPalette.ink),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 12),
            trailing!,
          ],
        ],
      );
}

final class _ZeroGroupEmptyState extends StatelessWidget {
  final VoidCallback? onCreateGroup;
  final VoidCallback? onJoinGroup;

  const _ZeroGroupEmptyState({this.onCreateGroup, this.onJoinGroup});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: BenchSurface(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppPalette.cobaltSoft,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.folder_shared_outlined, color: AppPalette.cobalt),
                  ),
                  const SizedBox(height: 16),
                  Text('尚未配置同步组', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Text(
                    '每个同步组绑定本机一个独立根目录，并生成 8 位组 ID。你可以新建一个同步组，或输入另一台设备的组 ID 加入同步。',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: AppPalette.muted,
                        ),
                  ),
                  if (onCreateGroup != null || onJoinGroup != null) ...[
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        if (onCreateGroup != null)
                          FilledButton.icon(
                            onPressed: onCreateGroup,
                            icon: const Icon(Icons.add, size: 17),
                            label: const Text('新建同步组'),
                          ),
                        if (onJoinGroup != null)
                          OutlinedButton.icon(
                            onPressed: onJoinGroup,
                            icon: const Icon(Icons.group_add_outlined, size: 17),
                            label: const Text('加入已有组'),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
}

final class _SelectGroupPlaceholder extends StatelessWidget {
  final String message;

  const _SelectGroupPlaceholder({required this.message});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(message, style: const TextStyle(color: AppPalette.muted)),
        ),
      );
}

final class _QuietEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;

  const _QuietEmptyState({
    required this.icon,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 34, color: AppPalette.muted),
                const SizedBox(height: 12),
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 6),
                Text(
                  description,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      );
}

final class _SingleTextDialog extends StatefulWidget {
  final String title;
  final String label;
  final String initialValue;
  final String confirmText;
  final bool mono;

  const _SingleTextDialog({
    required this.title,
    required this.label,
    required this.initialValue,
    required this.confirmText,
    this.mono = false,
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
        content: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 340),
          child: TextField(
            controller: _ctrl,
            style: widget.mono ? AppTypography.mono(size: 13) : null,
            decoration: InputDecoration(labelText: widget.label),
          ),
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
        content: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 360),
          child: Column(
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
                  style: AppTypography.mono(size: 13.5),
                  decoration: const InputDecoration(labelText: '触发时间 (HH:mm)'),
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
            child: const Text('添加规则'),
          ),
        ],
      );
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
}

String _formatIsoTime(String? iso) {
  if (iso == null || iso.isEmpty) return '时间未知';
  final dt = DateTime.tryParse(iso)?.toLocal();
  if (dt == null) return iso;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
}
