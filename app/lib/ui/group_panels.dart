import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:itemsync_core/itemsync_core.dart';

import '../l10n/generated/app_localizations.dart';
import '../state/app_controller.dart';
import '../state/locale_preference.dart';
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
    final l10n = AppLocalizations.of(context)!;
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
    final portText = running ? '${status['port'] ?? '-'}' : l10n.telemetryNotListening;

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
                            Text(
                              l10n.labelSyncRoot,
                              style: const TextStyle(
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
                          label: Text(l10n.actionSyncNow),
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
                      _TelemetryCell(
                        label: l10n.telemetryRunState,
                        value: running ? l10n.telemetryListening : l10n.telemetryDisabled,
                      ),
                      _TelemetryCell(label: l10n.telemetrySyncPort, value: portText, mono: true),
                      _TelemetryCell(
                        label: l10n.telemetryOpenConflicts,
                        value: l10n.telemetryConflictsCount(openConflicts),
                        mono: true,
                        highlightColor: openConflicts > 0 ? AppPalette.crimson : null,
                      ),
                      _TelemetryCell(
                        label: l10n.telemetryKnownDevices,
                        value: l10n.telemetryDevicesCount(controller.devices.length),
                        mono: true,
                      ),
                      if (lastRun != null)
                        _TelemetryCell(
                          label: l10n.telemetryLastSync,
                          value: l10n.telemetryLastSyncValue(
                            (lastRun['pulled'] as int?) ?? 0,
                            (lastRun['deleted'] as int?) ?? 0,
                            (lastRun['conflicts'] as int?) ?? 0,
                            (lastRun['pendingPush'] as int?) ?? 0,
                          ),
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
                      text: l10n.trustWarningBanner,
                    ),
                  ],
                  if (lastError != null && lastError.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _CalloutStrip(
                      icon: Icons.error_outline,
                      foreground: AppPalette.crimson,
                      background: AppPalette.crimsonSoft,
                      text: l10n.lastErrorBanner(lastError),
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
                          label: Text(l10n.actionSyncNow),
                        ),
                      OutlinedButton.icon(
                        onPressed:
                            controller.busy ? null : () => _showRenameDialog(context, group.name),
                        icon: const Icon(Icons.edit_outlined, size: 16),
                        label: Text(l10n.actionRename),
                      ),
                      OutlinedButton.icon(
                        onPressed: controller.busy
                            ? null
                            : () => _showChangeRootDialog(context, rootPath),
                        icon: const Icon(Icons.folder_open_outlined, size: 16),
                        label: Text(l10n.actionChangeRoot),
                      ),
                      OutlinedButton.icon(
                        onPressed: controller.busy
                            ? null
                            : () => controller.setSelectedGroupEnabled(!group.enabled),
                        icon: Icon(
                          group.enabled ? Icons.pause_circle_outline : Icons.play_circle_outline,
                          size: 16,
                        ),
                        label: Text(
                          group.enabled ? l10n.actionDisableGroup : l10n.actionEnableGroup,
                        ),
                      ),
                      TextButton.icon(
                        onPressed:
                            controller.busy ? null : () => _confirmDelete(context, group.name),
                        style: TextButton.styleFrom(foregroundColor: AppPalette.crimson),
                        icon: const Icon(Icons.delete_outline, size: 17),
                        label: Text(l10n.actionDeleteGroup),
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
                Text(l10n.sectionPeerTrustTitle, style: Theme.of(context).textTheme.titleMedium),
                Text(
                  l10n.sectionPeerTrustSubtitle,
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
    final l10n = AppLocalizations.of(context)!;
    final next = await showDialog<String>(
      context: context,
      builder: (_) => _SingleTextDialog(
        title: l10n.dialogRenameTitle,
        label: l10n.fieldGroupNameLabel,
        initialValue: currentName,
        confirmText: l10n.actionSaveName,
      ),
    );
    if (next != null && next.trim().isNotEmpty) {
      await controller.renameSelectedGroup(next);
    }
  }

  Future<void> _showChangeRootDialog(BuildContext context, String currentRoot) async {
    final l10n = AppLocalizations.of(context)!;
    final next = await showDialog<String>(
      context: context,
      builder: (_) => _SingleTextDialog(
        title: l10n.dialogChangeRootTitle,
        label: l10n.fieldNewRootLabel,
        initialValue: currentRoot,
        confirmText: l10n.actionConfirmChange,
        mono: true,
      ),
    );
    if (next != null && next.trim().isNotEmpty) {
      await controller.changeSelectedGroupRoot(next);
    }
  }

  Future<void> _confirmDelete(BuildContext context, String name) async {
    final l10n = AppLocalizations.of(context)!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.dialogDeleteGroupTitle),
        content: Text(l10n.dialogDeleteGroupContent(name)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.actionCancel)),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: AppPalette.crimson),
            child: Text(l10n.actionConfirmDelete),
          ),
        ],
      ),
    );
    if (ok == true) {
      await controller.deleteSelectedGroup();
    }
  }
}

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
    final l10n = AppLocalizations.of(context)!;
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
                  Text(
                    l10n.peersEmptyTitle,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    groupEnabled ? l10n.peersEmptyEnabledHint : l10n.peersEmptyDisabledHint,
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
              child: Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: Text(
                      l10n.colDeviceIdentity,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppPalette.muted,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      l10n.colPresence,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppPalette.muted,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      l10n.colLocalTrust,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppPalette.muted,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      l10n.colRemoteTrustAndLink,
                      style: const TextStyle(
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
    final l10n = AppLocalizations.of(context)!;
    final presencePill = _presencePill(l10n, device.presence, groupEnabled);
    final localStatus = device.locallyTrusted ? l10n.trustTrusted : l10n.trustUntrusted;
    final remoteText = _remoteTrustText(l10n, device.remoteTrust, groupEnabled);
    final summary = _trustSummary(l10n, device.locallyTrusted, device.remoteTrust, groupEnabled);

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
                  Flexible(
                    child: Text(
                      localStatus,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: device.locallyTrusted ? AppPalette.signal : AppPalette.muted,
                      ),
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
                    l10n.remoteTrustLabel(remoteText),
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
                label: l10n.localTrustLabel(localStatus),
                foreground: device.locallyTrusted ? AppPalette.signal : AppPalette.muted,
                background:
                    device.locallyTrusted ? AppPalette.signalSoft : AppPalette.surfaceSubtle,
              ),
              StatusPill.neutral(l10n.remoteTrustLabel(remoteText)),
            ],
          ),
          const SizedBox(height: 6),
          Text(summary, style: const TextStyle(fontSize: 12, color: AppPalette.muted)),
        ],
      ),
    );
  }

  static Widget _presencePill(AppLocalizations l10n, String raw, bool enabled) {
    if (!enabled) return StatusPill.neutral(l10n.presenceDisabled);
    return switch (raw) {
      'ONLINE' => StatusPill.signal(l10n.presenceOnline),
      'OFFLINE' => StatusPill.neutral(l10n.presenceOffline),
      _ => StatusPill.neutral(l10n.presenceUnchecked),
    };
  }

  static String _remoteTrustText(AppLocalizations l10n, String raw, bool enabled) {
    if (!enabled) return l10n.remoteUnknown;
    return switch (raw) {
      'TRUSTED' => l10n.remoteTrusted,
      'NOT_TRUSTED' || 'UNTRUSTED' => l10n.remoteUntrusted,
      _ => l10n.remoteUnknown,
    };
  }

  static String _trustSummary(AppLocalizations l10n, bool local, String remote, bool enabled) {
    final effectiveRemote = enabled ? remote : 'UNKNOWN';
    if (local && effectiveRemote == 'TRUSTED') return l10n.trustSummaryMutual;
    if (local && (effectiveRemote == 'NOT_TRUSTED' || effectiveRemote == 'UNTRUSTED')) {
      return l10n.trustSummaryLocalOnly;
    }
    if (local) return l10n.trustSummaryLocalUnknownRemote;
    if (effectiveRemote == 'TRUSTED') return l10n.trustSummaryRemoteOnly;
    return l10n.trustSummaryNeither;
  }
}

/// 冲突处理面板。
final class ConflictsPanel extends StatelessWidget {
  final AppController controller;

  const ConflictsPanel({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (controller.selectedGroup == null) {
      return _SelectGroupPlaceholder(message: l10n.conflictsSelectGroupHint);
    }
    final conflicts = controller.conflicts;
    if (conflicts.isEmpty) {
      return _QuietEmptyState(
        icon: Icons.verified_outlined,
        title: l10n.conflictsEmptyTitle,
        description: l10n.conflictsEmptyDesc,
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
        final detectedAt = _formatIsoTime(item['detectedAt'] as String?, l10n.timeUnknown);
        return BenchSurface(
          topAccent: AppPalette.crimson,
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  StatusPill.crimson(l10n.conflictBadgeOpen),
                  Text(
                    l10n.conflictDetectedAt(detectedAt),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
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
                  l10n.conflictLocalCopy(copyPath),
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
                    child: Text(l10n.actionKeepLocal),
                  ),
                  OutlinedButton(
                    onPressed: controller.busy
                        ? null
                        : () =>
                            controller.resolveConflict(conflictId, ConflictResolution.keepRemote),
                    child: Text(l10n.actionKeepRemote),
                  ),
                  TextButton(
                    onPressed: controller.busy
                        ? null
                        : () =>
                            controller.resolveConflict(conflictId, ConflictResolution.keepBoth),
                    child: Text(l10n.actionKeepBoth),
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
    final l10n = AppLocalizations.of(context)!;
    final ctrl = widget.controller;
    if (ctrl.selectedGroup == null) {
      return _SelectGroupPlaceholder(message: l10n.historySelectGroupHint);
    }
    final items = ctrl.historyItems;
    if (items.isEmpty) {
      return _QuietEmptyState(
        icon: Icons.history,
        title: l10n.historyEmptyTitle,
        description: l10n.historyEmptyDesc,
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
                          l10n.historyTrackedFiles(items.length),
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
                          l10n.historySnapshotsHeader(selectedPath),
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
                            ? Center(
                                child: Text(
                                  l10n.historyNoSnapshots,
                                  style: const TextStyle(color: AppPalette.muted),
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
                                                    StatusPill.signal(
                                                      l10n.historyCurrentVersion,
                                                      showDot: false,
                                                    ),
                                                  ],
                                                ],
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                l10n.historyRecordedAt(
                                                  _formatIsoTime(
                                                    v['createdAt'] as String?,
                                                    l10n.timeUnknown,
                                                  ),
                                                ),
                                                style: Theme.of(context).textTheme.bodySmall,
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        OutlinedButton.icon(
                                          onPressed: ctrl.busy
                                              ? null
                                              : () =>
                                                  ctrl.restoreVersion(validSelection, versionId),
                                          icon: const Icon(Icons.restore, size: 16),
                                          label: Text(l10n.actionRestoreVersion),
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
    final l10n = AppLocalizations.of(context)!;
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
            Text(
              l10n.historySheetTitle(path),
              style: AppTypography.mono(size: 14, weight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            if (versions.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(l10n.historyNoSnapshots),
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
                      subtitle: Text(
                        l10n.historyRecordedAt(
                          _formatIsoTime(v['createdAt'] as String?, l10n.timeUnknown),
                        ),
                      ),
                      trailing: OutlinedButton(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await widget.controller.restoreVersion(itemId, versionId);
                        },
                        child: Text(l10n.actionRestoreVersion),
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
    final l10n = AppLocalizations.of(context)!;
    if (controller.selectedGroup == null) {
      return _SelectGroupPlaceholder(message: l10n.rulesSelectGroupHint);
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
                  Text(
                    l10n.rulesHeader(rules.length),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    l10n.rulesSubtitle,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            FilledButton.icon(
              onPressed: controller.busy ? null : () => _showAddRuleDialog(context),
              icon: const Icon(Icons.add, size: 17),
              label: Text(l10n.actionAddRule),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (rules.isEmpty)
          BenchSurface(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
            child: Text(
              l10n.rulesEmptyHint,
              style: const TextStyle(color: AppPalette.muted),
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
    final l10n = AppLocalizations.of(context)!;
    final isDirectory = rule['kind'] == 'directory';
    final enabled = rule['enabled'] == true;
    final title = _localizeRuleTitle(l10n, rule);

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
                  title,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 2),
                Text(
                  isDirectory ? l10n.ruleDirectoryKind : l10n.ruleAlarmKind,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          Switch(value: enabled, onChanged: busy ? null : onToggle),
          const SizedBox(width: 4),
          IconButton(
            tooltip: l10n.tooltipDeleteRule,
            icon: const Icon(Icons.delete_outline, size: 19, color: AppPalette.muted),
            onPressed: busy ? null : onDelete,
          ),
        ],
      ),
    );
  }

  static String _localizeRuleTitle(AppLocalizations l10n, Map<String, Object?> rule) {
    if (rule['kind'] == 'directory') return l10n.ruleDirectoryDesc;
    final cfg = rule['config'];
    if (cfg is Map<String, Object?>) {
      final rawDays = (cfg['days'] as List?)?.cast<String>() ?? const [];
      final mappedDays = rawDays.map((d) => _weekdayLabel(l10n, d)).join(', ');
      final time = (cfg['time'] as String?) ?? '';
      final zone = (cfg['zone'] as String?) ?? '';
      if (mappedDays.isNotEmpty && time.isNotEmpty) {
        return l10n.ruleAlarmDesc(mappedDays, time, zone);
      }
    }
    return (rule['readable'] as String?) ?? l10n.ruleAlarmKind;
  }

  static String _weekdayLabel(AppLocalizations l10n, String code) => switch (code.toUpperCase()) {
        'MONDAY' => l10n.weekdayMon,
        'TUESDAY' => l10n.weekdayTue,
        'WEDNESDAY' => l10n.weekdayWed,
        'THURSDAY' => l10n.weekdayThu,
        'FRIDAY' => l10n.weekdayFri,
        'SATURDAY' => l10n.weekdaySat,
        'SUNDAY' => l10n.weekdaySun,
        _ => code,
      };
}

/// 节点规格、显示语言与本机设置面板（含本地回环 HTTP 演示地址）。
final class SettingsPanel extends StatelessWidget {
  final AppController controller;

  const SettingsPanel({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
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
              Text(l10n.settingsAppearanceTitle, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(l10n.settingsLanguageDesc, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 14),
              Wrap(
                spacing: 16,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 124,
                    child: Text(
                      l10n.settingsLanguageLabel,
                      style: const TextStyle(fontSize: 13, color: AppPalette.muted),
                    ),
                  ),
                  SegmentedButton<AppLanguage>(
                    key: const Key('settings_language_selector'),
                    segments: [
                      ButtonSegment(value: AppLanguage.system, label: Text(l10n.langSystem)),
                      ButtonSegment(value: AppLanguage.zh, label: Text(l10n.langZh)),
                      ButtonSegment(value: AppLanguage.en, label: Text(l10n.langEn)),
                    ],
                    selected: {controller.language},
                    onSelectionChanged: (next) => controller.setLanguage(next.first),
                  ),
                ],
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
              Text(l10n.settingsNodeIdentityTitle, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 14),
              _SpecRow(label: l10n.settingsNodeName, value: '${status['displayName'] ?? '-'}'),
              const Divider(height: 20),
              _SpecRow(label: l10n.settingsNodeId, value: '${status['nodeId'] ?? '-'}', mono: true),
              const Divider(height: 20),
              _SpecRow(
                label: l10n.settingsDeviceId,
                value: '${status['deviceId'] ?? '-'}',
                mono: true,
              ),
              const Divider(height: 20),
              _SpecRow(label: l10n.settingsSyncPort, value: '${status['port'] ?? '-'}', mono: true),
              const Divider(height: 20),
              _SpecRow(
                label: l10n.settingsTlsFingerprint,
                value: fingerprint,
                mono: true,
                trailing: IconButton(
                  tooltip: l10n.tooltipCopyFingerprint,
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: fingerprint));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(l10n.snackbarFingerprintCopied)),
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
              Text(l10n.settingsStorageTitle, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 14),
              _SpecRow(
                label: l10n.settingsDataDir,
                value: controller.dataDirPath,
                mono: true,
                trailing: OutlinedButton.icon(
                  onPressed: controller.openDataDir,
                  icon: const Icon(Icons.folder_open_outlined, size: 16),
                  label: Text(l10n.actionOpenDir),
                ),
              ),
              if (httpOrigin != null) ...[
                const Divider(height: 24),
                _SpecRow(
                  label: l10n.settingsLocalHttp,
                  value: httpOrigin.toString(),
                  mono: true,
                  trailing: OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: httpOrigin.toString()));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(l10n.snackbarHttpOriginCopied)),
                      );
                    },
                    icon: const Icon(Icons.copy, size: 16),
                    label: Text(l10n.actionCopyAddress),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.settingsLocalHttpDesc,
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
            width: 148,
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
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Center(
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
                Text(l10n.emptyZeroGroupsTitle, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                Text(
                  l10n.emptyZeroGroupsDesc,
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
                          label: Text(l10n.actionCreateGroup),
                        ),
                      if (onJoinGroup != null)
                        OutlinedButton.icon(
                          onPressed: onJoinGroup,
                          icon: const Icon(Icons.group_add_outlined, size: 17),
                          label: Text(l10n.actionJoinGroup),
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
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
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
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.actionCancel)),
        FilledButton(
          onPressed: () => Navigator.pop(context, _ctrl.text),
          child: Text(widget.confirmText),
        ),
      ],
    );
  }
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

  @override
  void dispose() {
    _timeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dayLabels = {
      'MONDAY': l10n.weekdayMon,
      'TUESDAY': l10n.weekdayTue,
      'WEDNESDAY': l10n.weekdayWed,
      'THURSDAY': l10n.weekdayThu,
      'FRIDAY': l10n.weekdayFri,
      'SATURDAY': l10n.weekdaySat,
      'SUNDAY': l10n.weekdaySun,
    };

    return AlertDialog(
      title: Text(l10n.dialogAddRuleTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 360),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'directory', label: Text(l10n.ruleSegmentDirectory)),
                ButtonSegment(value: 'alarm', label: Text(l10n.ruleSegmentAlarm)),
              ],
              selected: {_mode},
              onSelectionChanged: (next) => setState(() => _mode = next.first),
            ),
            if (_mode == 'alarm') ...[
              const SizedBox(height: 16),
              TextField(
                controller: _timeCtrl,
                style: AppTypography.mono(size: 13.5),
                decoration: InputDecoration(labelText: l10n.fieldAlarmTimeLabel),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: dayLabels.entries.map((entry) {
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
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.actionCancel)),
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
          child: Text(l10n.actionAddRule),
        ),
      ],
    );
  }
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
}

String _formatIsoTime(String? iso, String unknownLabel) {
  if (iso == null || iso.isEmpty) return unknownLabel;
  final dt = DateTime.tryParse(iso)?.toLocal();
  if (dt == null) return iso;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
}
