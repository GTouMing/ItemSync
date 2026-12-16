import { ref, computed } from 'vue';
import { createDemoClient, createLiveClient } from '../api/managementClient.js';
import { syncSummary } from '../sync.js';

/**
 * 统一管理控制台组合式状态层：屏蔽离线演示与实机联调差异，供各 SFC 视图与组件复用。
 */
export function useManagement() {
  const mode = ref('demo'); // 'demo' | 'live'
  let client = createDemoClient();

  const authState = ref('checking'); // 'checking' | 'setup' | 'locked' | 'unlocked'
  const busy = ref(false);
  const error = ref('');
  const notice = ref('');

  const nodeStatus = ref(null);
  const dataDirPath = ref('');
  const groups = ref([]);
  const selectedGroupId = ref(null);
  const groupStatus = ref(null);
  const devices = ref([]);
  const conflicts = ref([]);
  const historyItems = ref([]);
  const selectedItemVersions = ref({ itemId: null, path: '', versions: [] });
  const rules = ref([]);

  const selectedGroup = computed(
    () => groups.value.find((g) => g.id === selectedGroupId.value) || null,
  );

  function clearFeedback() {
    error.value = '';
    notice.value = '';
  }

  async function initMode(nextMode) {
    if (client.isAuthenticated) {
      await client.release();
    }
    mode.value = nextMode;
    client = nextMode === 'live' ? createLiveClient() : createDemoClient();
    groups.value = [];
    selectedGroupId.value = null;
    groupStatus.value = null;
    devices.value = [];
    conflicts.value = [];
    historyItems.value = [];
    selectedItemVersions.value = { itemId: null, path: '', versions: [] };
    rules.value = [];
    clearFeedback();
    authState.value = 'checking';

    try {
      const state = await client.checkState();
      authState.value = state === 'setup' ? 'setup' : 'locked';
    } catch {
      if (nextMode === 'live') {
        error.value = '未检测到同源本机 Dart 管理服务，请通过 Flutter 桌面端提供的回环地址访问，或切回离线演示模式。';
      }
      authState.value = 'locked';
    }
  }

  /** 启动时自动探测是否由 Dart ManagementHttpServer 同源托管，否则默认进入离线演示模式。 */
  async function bootstrap() {
    if (typeof window !== 'undefined' && window.location.hostname === '127.0.0.1') {
      const probe = createLiveClient();
      try {
        const state = await probe.checkState();
        if (state === 'setup' || state === 'locked') {
          mode.value = 'live';
          client = probe;
          authState.value = state;
          return;
        }
      } catch {
        // 常规 Vite dev/preview 时回退为离线演示模式
      }
    }
    await initMode('demo');
  }

  async function runGuarded(action) {
    busy.value = true;
    error.value = '';
    try {
      await action();
      return true;
    } catch (err) {
      if (err?.status === 401) {
        authState.value = 'locked';
      }
      error.value = err?.message || '操作失败';
      return false;
    } finally {
      busy.value = false;
    }
  }

  async function submitPassword(password) {
    return runGuarded(async () => {
      if (authState.value === 'setup') {
        await client.setupPassword(password);
        notice.value = '已设置本机密码并进入控制台';
      } else {
        await client.unlock(password);
        notice.value = '';
      }
      authState.value = 'unlocked';
      await loadAll();
    });
  }

  async function lock() {
    await client.release();
    authState.value = 'locked';
    clearFeedback();
  }

  async function loadAll() {
    const [groupList, status, dir] = await Promise.all([
      client.listGroups(),
      client.nodeStatus(),
      client.dataDir().catch(() => ({ path: '' })),
    ]);
    groups.value = groupList;
    nodeStatus.value = status;
    dataDirPath.value = dir?.path || '';

    if (groupList.length === 0) {
      selectedGroupId.value = null;
      groupStatus.value = null;
      devices.value = [];
      conflicts.value = [];
      historyItems.value = [];
      rules.value = [];
      return;
    }
    if (!selectedGroupId.value || !groupList.some((g) => g.id === selectedGroupId.value)) {
      selectedGroupId.value = groupList[0].id;
    }
    await loadSelectedGroup();
  }

  async function loadSelectedGroup() {
    const id = selectedGroupId.value;
    if (!id) return;
    const [status, devRes, confRes, histRes, ruleRes] = await Promise.all([
      client.groupStatus(id),
      client.listDevices(id),
      client.listConflicts(id),
      client.listHistory(id),
      client.listRules(id),
    ]);
    groupStatus.value = status;
    devices.value = devRes.devices || [];
    conflicts.value = confRes.conflicts || [];
    historyItems.value = histRes.items || [];
    rules.value = ruleRes.rules || [];
    selectedItemVersions.value = { itemId: null, path: '', versions: [] };
  }

  async function selectGroup(groupId) {
    selectedGroupId.value = groupId;
    clearFeedback();
    await runGuarded(loadSelectedGroup);
  }

  async function refreshAll() {
    await runGuarded(loadAll);
  }

  async function pickRootDirectory() {
    let picked = null;
    await runGuarded(async () => {
      picked = await client.pickDirectory();
    });
    return picked;
  }

  async function createGroup(name, rootPath) {
    return runGuarded(async () => {
      const id = await client.createGroup(name, rootPath);
      selectedGroupId.value = id;
      notice.value = `已创建同步组 ${id}`;
      await loadAll();
    });
  }

  async function joinGroup(groupId, name, rootPath) {
    return runGuarded(async () => {
      const id = await client.joinGroup(groupId, name, rootPath);
      selectedGroupId.value = id;
      notice.value = `已加入同步组 ${id}`;
      await loadAll();
    });
  }

  async function renameSelectedGroup(newName) {
    if (!selectedGroupId.value) return false;
    return runGuarded(async () => {
      const saved = await client.renameGroup(selectedGroupId.value, newName);
      notice.value = `已将同步组重命名为「${saved}」`;
      await loadAll();
    });
  }

  async function toggleGroupEnabled() {
    if (!selectedGroup.value) return false;
    const next = !selectedGroup.value.enabled;
    return runGuarded(async () => {
      await client.setGroupEnabled(selectedGroup.value.id, next);
      notice.value = next ? '已启用该同步组' : '已停用该同步组';
      await loadAll();
    });
  }

  async function deleteSelectedGroup() {
    if (!selectedGroupId.value) return false;
    return runGuarded(async () => {
      await client.deleteGroup(selectedGroupId.value);
      selectedGroupId.value = null;
      notice.value = '已移除同步组（本地目录文件已保留）';
      await loadAll();
    });
  }

  async function setDeviceTrust(deviceId, trusted) {
    if (!selectedGroupId.value) return false;
    return runGuarded(async () => {
      const res = await client.setDeviceTrust(selectedGroupId.value, deviceId, trusted);
      devices.value = res.devices || [];
      groupStatus.value = await client.groupStatus(selectedGroupId.value);
      notice.value = trusted ? `已信任设备 ${deviceId}` : `已取消信任设备 ${deviceId}`;
    });
  }

  async function syncSelectedGroup() {
    if (!selectedGroupId.value) return false;
    return runGuarded(async () => {
      const runs = await client.syncGroup(selectedGroupId.value);
      notice.value = `本组同步结果：${syncSummary(runs)}`;
      await loadSelectedGroup();
    });
  }

  async function syncAllGroups() {
    return runGuarded(async () => {
      const runs = await client.syncAll();
      notice.value = `全部同步结果：${syncSummary(runs)}`;
      await loadAll();
    });
  }

  async function resolveConflict(conflictId, choice) {
    if (!selectedGroupId.value) return false;
    return runGuarded(async () => {
      const res = await client.resolveConflict(selectedGroupId.value, conflictId, choice);
      conflicts.value = res.conflicts || [];
      groupStatus.value = await client.groupStatus(selectedGroupId.value);
      notice.value = '冲突处理决定已保存';
    });
  }

  async function inspectVersions(item) {
    if (!selectedGroupId.value) return false;
    return runGuarded(async () => {
      const res = await client.listVersions(selectedGroupId.value, item.id);
      selectedItemVersions.value = {
        itemId: item.id,
        path: item.path,
        versions: res.versions || [],
      };
    });
  }

  async function restoreVersion(itemId, versionId) {
    if (!selectedGroupId.value) return false;
    return runGuarded(async () => {
      const res = await client.restoreVersion(selectedGroupId.value, itemId, versionId);
      selectedItemVersions.value = {
        ...selectedItemVersions.value,
        versions: res.versions || [],
      };
      notice.value = '已从 CAS 版本库恢复所选历史快照';
    });
  }

  async function addRule(config) {
    if (!selectedGroupId.value) return false;
    return runGuarded(async () => {
      const res = await client.addRule(selectedGroupId.value, config);
      rules.value = res.rules || [];
      notice.value = '已新增同步触发规则';
    });
  }

  async function setRuleEnabled(ruleId, enabled) {
    if (!selectedGroupId.value) return false;
    return runGuarded(async () => {
      const res = await client.setRuleEnabled(selectedGroupId.value, ruleId, enabled);
      rules.value = res.rules || [];
    });
  }

  async function deleteRule(ruleId) {
    if (!selectedGroupId.value) return false;
    return runGuarded(async () => {
      const res = await client.deleteRule(selectedGroupId.value, ruleId);
      rules.value = res.rules || [];
      notice.value = '已删除同步触发规则';
    });
  }

  return {
    mode,
    authState,
    busy,
    error,
    notice,
    nodeStatus,
    dataDirPath,
    groups,
    selectedGroupId,
    selectedGroup,
    groupStatus,
    devices,
    conflicts,
    historyItems,
    selectedItemVersions,
    rules,
    bootstrap,
    initMode,
    clearFeedback,
    submitPassword,
    lock,
    selectGroup,
    refreshAll,
    pickRootDirectory,
    createGroup,
    joinGroup,
    renameSelectedGroup,
    toggleGroupEnabled,
    deleteSelectedGroup,
    setDeviceTrust,
    syncSelectedGroup,
    syncAllGroups,
    resolveConflict,
    inspectVersions,
    restoreVersion,
    addRule,
    setRuleEnabled,
    deleteRule,
  };
}
