/**
 * 统一管理控制台组合式状态层。
 *
 * 该组合式函数屏蔽了离线 mock API 演示模式与桌面端实机联调模式的差异：组件只读取响应式状态并调用
 * 这里暴露的动作函数，不直接接触 fetch、URL 或错误码。所有网络交互由 `ManagementClient` 实现
 * （见 `api/managementClient.ts`），本层负责：
 *
 * - 模式探测：由 `bootstrap` 自动判断当前是实机联调还是演示模式；
 * - 鉴权状态机：checking → setup / locked → unlocked；
 * - 数据加载：同步组列表、节点状态、组状态、设备、冲突、历史与规则；
 * - 操作反馈：以中文提示文案反馈成功或失败，并维护单一 `busy` 并发标记；
 * - 401 统一处理：接口会话失效时自动回到锁定界面。
 */

import { ref, computed } from 'vue';
import { createDemoClient, createLiveClient, type ApiError } from '../api/managementClient.ts';
import { syncSummary } from '../sync.ts';
import type {
  AuthState,
  ConflictChoice,
  ConflictRow,
  DeviceRow,
  GroupStatus,
  GroupSummary,
  HistoryItem,
  ManagementClient,
  ManagementMode,
  NodeStatus,
  RuleConfigInput,
  RuleRow,
  SelectedItemVersions,
} from '../types/management.ts';

/** 读取接口错误对象中的 HTTP 状态码，用于识别 401 会话失效。 */
function errorStatus(error: unknown): number | undefined {
  if (error && typeof error === 'object' && 'status' in error) {
    const status = (error as ApiError).status;
    return typeof status === 'number' ? status : undefined;
  }
  return undefined;
}

/** 把未知异常转换为可展示的错误文本。 */
function errorText(error: unknown, fallback = '操作失败'): string {
  if (error instanceof Error && error.message) return error.message;
  if (typeof error === 'string' && error) return error;
  return fallback;
}

/**
 * 创建并返回管理控制台状态。
 *
 * 返回值包含响应式 ref、计算属性以及全部业务动作，由 `App.vue` 解构后向子组件透传 props/events。
 * 所有函数都遵循以下约定：
 *
 * 1. 响应式状态只由本组合式函数写入，组件通过 props 读取、通过事件请求变更；
 * 2. 可能失败的动作统一返回 Promise<boolean>，由 `runGuarded` 捕获异常并写入顶部错误提示；
 * 3. 每次写操作成功后主动刷新相关数据，避免组件自行拼装局部状态导致页面与后端不一致；
 * 4. 认证状态为 401 时统一回退到 locked，组件不需要感知具体 HTTP 状态码；
 * 5. `busy` 在整个页面维度互斥，请求进行中禁用所有主要操作按钮以防止重复提交。
 */
export function useManagement() {
  // 核心响应式状态：先声明运行模式与当前客户端，再声明认证状态、反馈文案与页面数据。
  // 客户端对象本身不是响应式的，切换模式时会重建并重置 authState 与全部数据缓存。
  const mode = ref<ManagementMode>('demo');
  let client: ManagementClient = createDemoClient();

  const authState = ref<AuthState>('checking');
  const busy = ref(false);
  const error = ref('');
  const notice = ref('');

  // 页面业务数据缓存：每个 ref 对应一类界面数据，加载成功后整批替换而不是局部猜测更新。
  // - nodeStatus / dataDirPath：本机设置面板展示；
  // - groups / selectedGroupId / selectedGroup / groupStatus：侧边栏与概览面板；
  // - devices / conflicts / historyItems / selectedItemVersions / rules：右侧各标签页；
  // 所有请求都通过当前 client 发出，切换模式时会统一清空，防止跨模式串用旧数据。
  const nodeStatus = ref<NodeStatus | null>(null);
  const dataDirPath = ref('');
  const groups = ref<GroupSummary[]>([]);
  const selectedGroupId = ref<string | null>(null);
  const groupStatus = ref<GroupStatus | null>(null);
  const devices = ref<DeviceRow[]>([]);
  const conflicts = ref<ConflictRow[]>([]);
  const historyItems = ref<HistoryItem[]>([]);
  const selectedItemVersions = ref<SelectedItemVersions>({
    itemId: null,
    path: '',
    versions: [],
  });
  const rules = ref<RuleRow[]>([]);

  /**
   * 当前选中的同步组摘要。
   *
   * 以 `selectedGroupId` 为唯一来源在 `groups` 中查找，避免再维护一份重复的选中组对象；
   * 当选中 ID 被删除或列表尚未加载时返回 null，模板据此显示空状态提示。
   */
  const selectedGroup = computed(
    () => groups.value.find((group) => group.id === selectedGroupId.value) || null
  );

  /**
   * 关闭顶部错误与成功提示条。
   *
   * 每次执行新动作前 runGuarded 也会主动清空错误；这里供用户手动点击“关闭”按钮调用，
   * 同时清空 error 与 notice 两类反馈，保持顶部提示区域状态一致。
   */
  function clearFeedback(): void {
    error.value = '';
    notice.value = '';
  }

  /**
   * 切换运行模式并重新探测认证状态。
   *
   * 切换前先注销旧客户端会话，避免旧令牌继续被 mock 或真实后端接受；
   * 随后重建对应模式的客户端并清空所有缓存数据。
   *
   * 切换后的探测失败处理：
   * - live 模式失败时写入提示文案，引导用户通过桌面端回环地址访问或切回演示模式；
   * - demo 模式失败（例如静态部署缺少 mock 中间件）只回到 locked，不额外覆盖提示；
   * - 无论成功失败，最终 authState 都会离开 checking，避免界面停留在加载占位。
   */
  async function initMode(nextMode: ManagementMode): Promise<void> {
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
        error.value =
          '未检测到同源本机 Dart 管理服务，请通过 Flutter 桌面端提供的回环地址访问，或切回离线演示模式。';
      }
      authState.value = 'locked';
    }
  }

  /**
   * 启动时自动探测模式：同源 127.0.0.1 且存在 Dart 管理服务时进入 live，否则进入 demo。
   *
   * demo 客户端同样通过 fetch 请求 `/api/*`，Vite 开发/预览服务器的 mock 中间件负责响应，
   * 因此两种模式在浏览器 Network 面板中都能观察到真实网络交互。
   *
   * 探测细节：
   * - 仅当 hostname 为 127.0.0.1 时尝试 live，避免普通 localhost 开发地址误判；
   * - 探测请求 `/state` 失败或返回非 setup/locked 时静默回退 demo；
   * - bootstrap 只在首次挂载调用一次，用户之后可手动通过顶栏按钮切换模式。
   */
  async function bootstrap(): Promise<void> {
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

  /**
   * 统一动作守卫：维护 busy 标记，捕获错误并映射到顶部提示，401 时回到锁定状态。
   *
   * 所有会改动后端状态或刷新关键数据的动作都通过此函数执行，避免各动作重复写 try/catch。
   */
  async function runGuarded(action: () => Promise<void>): Promise<boolean> {
    busy.value = true;
    error.value = '';
    try {
      await action();
      return true;
    } catch (err) {
      if (errorStatus(err) === 401) {
        authState.value = 'locked';
      }
      error.value = errorText(err);
      return false;
    } finally {
      busy.value = false;
    }
  }

  /**
   * 提交本机密码：首次设置或解锁。
   *
   * 根据当前 authState 选择调用 setupPassword 或 unlock：setup 状态成功后展示设置提示，
   * locked 状态成功后清空提示；无论哪种路径，成功后都切换为 unlocked 并加载全部管理数据。
   */
  async function submitPassword(password: string): Promise<boolean> {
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

  /**
   * 主动锁定界面并注销会话令牌。
   *
   * 先调用客户端 release 通知后端注销会话（失败也不阻塞退出），再切换为 locked 并清理提示。
   * 锁定只影响管理界面，不停止桌面端后台同步核心，与项目“本机密码仅锁界面”的定位一致。
   */
  async function lock(): Promise<void> {
    await client.release();
    authState.value = 'locked';
    clearFeedback();
  }

  /**
   * 并行加载同步组列表、节点状态与数据目录，再加载当前选中组详情。
   *
   * 数据目录接口使用 catch 回退为空路径，避免某个可选接口失败导致整个首页无法进入。
   * 当同步组列表为空时清空所有组内数据并将选中组置空；否则保持原选中组或默认选择第一组。
   */
  async function loadAll(): Promise<void> {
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
    if (!selectedGroupId.value || !groupList.some((group) => group.id === selectedGroupId.value)) {
      selectedGroupId.value = groupList[0].id;
    }
    await loadSelectedGroup();
  }

  /**
   * 并行刷新当前选中组的运行状态、设备、冲突、历史文件与同步规则。
   *
   * 切换组或刷新后都会重置右侧历史版本面板的选中项，避免把 A 组的版本列表显示在 B 组下。
   */
  async function loadSelectedGroup(): Promise<void> {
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

  /**
   * 切换选中的同步组并加载该组详情。
   *
   * 主动切换组时先清空顶部反馈，避免上一个组的操作成功文案继续误导当前组；
   * 详情加载走 runGuarded，网络失败时在顶部显示错误并保留原有状态。
   */
  async function selectGroup(groupId: string): Promise<void> {
    selectedGroupId.value = groupId;
    clearFeedback();
    await runGuarded(loadSelectedGroup);
  }

  /** 手动刷新全部状态：供顶部“刷新”按钮调用，适合在对面设备上线或修改配置后同步页面。 */
  async function refreshAll(): Promise<void> {
    await runGuarded(loadAll);
  }

  /**
   * 调用宿主目录选择器，供新建/加入组弹窗回填同步根目录。
   *
   * 选择器取消或宿主不支持时返回 null；错误由 runGuarded 写入顶部提示。
   */
  async function pickRootDirectory(): Promise<string | null> {
    let picked: string | null = null;
    await runGuarded(async () => {
      picked = await client.pickDirectory();
    });
    return picked;
  }

  /**
   * 新建同步组，成功后自动选中新组并刷新全部数据。
   *
   * 新组 ID 由后端生成，这里保存到 selectedGroupId，使弹窗关闭后右侧立即展示新组详情。
   */
  async function createGroup(name: string, rootPath: string): Promise<boolean> {
    return runGuarded(async () => {
      const id = await client.createGroup(name, rootPath);
      selectedGroupId.value = id;
      notice.value = `已创建同步组 ${id}`;
      await loadAll();
    });
  }

  /**
   * 加入已有同步组，成功后自动选中该组并刷新全部数据。
   *
   * 与新建流程相同，加入接口返回 8 位组 ID；状态层将选中组切换到该 ID 以便展示、
   * 并在后续刷新中保持当前组不丢失。
   */
  async function joinGroup(groupId: string, name: string, rootPath: string): Promise<boolean> {
    return runGuarded(async () => {
      const id = await client.joinGroup(groupId, name, rootPath);
      selectedGroupId.value = id;
      notice.value = `已加入同步组 ${id}`;
      await loadAll();
    });
  }

  /** 重命名当前选中的同步组。 */
  async function renameSelectedGroup(newName: string): Promise<boolean> {
    const id = selectedGroupId.value;
    if (!id) return false;
    return runGuarded(async () => {
      const saved = await client.renameGroup(id, newName);
      notice.value = `已将同步组重命名为「${saved}」`;
      await loadAll();
    });
  }

  /**
   * 修改当前选中同步组的本地同步根目录。
   *
   * 成功后刷新全部数据，使概览面板显示新的根目录，并保持当前组处于选中状态。
   * 根目录与已有组重叠时由后端校验拒绝，错误文案会显示在顶部反馈条。
   */
  async function changeSelectedGroupRoot(newRootPath: string): Promise<boolean> {
    const id = selectedGroupId.value;
    if (!id) return false;
    return runGuarded(async () => {
      const res = await client.changeGroupRoot(id, newRootPath);
      notice.value = `已更新同步根目录为「${res.root}」`;
      await loadAll();
    });
  }

  /**
   * 切换当前选中同步组的启用状态。
   */
  async function toggleGroupEnabled(): Promise<boolean> {
    const group = selectedGroup.value;
    if (!group) return false;
    const next = !group.enabled;
    return runGuarded(async () => {
      await client.setGroupEnabled(group.id, next);
      notice.value = next ? '已启用该同步组' : '已停用该同步组';
      await loadAll();
    });
  }

  /** 移除当前同步组元数据（磁盘目录保留）。 */
  async function deleteSelectedGroup(): Promise<boolean> {
    const id = selectedGroupId.value;
    if (!id) return false;
    return runGuarded(async () => {
      await client.deleteGroup(id);
      selectedGroupId.value = null;
      notice.value = '已移除同步组（本地目录文件已保留）';
      await loadAll();
    });
  }

  /** 切换某台设备的本地信任开关，并刷新组状态中的信任告警。 */
  async function setDeviceTrust(deviceId: string, trusted: boolean): Promise<boolean> {
    const id = selectedGroupId.value;
    if (!id) return false;
    return runGuarded(async () => {
      const res = await client.setDeviceTrust(id, deviceId, trusted);
      devices.value = res.devices || [];
      groupStatus.value = await client.groupStatus(id);
      notice.value = trusted ? `已信任设备 ${deviceId}` : `已取消信任设备 ${deviceId}`;
    });
  }

  /** 手动同步当前选中组，并汇总最近一次同步计数。 */
  async function syncSelectedGroup(): Promise<boolean> {
    const id = selectedGroupId.value;
    if (!id) return false;
    return runGuarded(async () => {
      const runs = await client.syncGroup(id);
      notice.value = `本组同步结果：${syncSummary(runs)}`;
      await loadSelectedGroup();
    });
  }

  /** 手动同步全部已启用组。 */
  async function syncAllGroups(): Promise<boolean> {
    return runGuarded(async () => {
      const runs = await client.syncAll();
      notice.value = `全部同步结果：${syncSummary(runs)}`;
      await loadAll();
    });
  }

  /** 提交冲突裁决，并用服务端返回的最新冲突列表替换页面数据。 */
  async function resolveConflict(conflictId: string, choice: ConflictChoice): Promise<boolean> {
    const id = selectedGroupId.value;
    if (!id) return false;
    return runGuarded(async () => {
      const res = await client.resolveConflict(id, conflictId, choice);
      conflicts.value = res.conflicts || [];
      groupStatus.value = await client.groupStatus(id);
      notice.value = '冲突处理决定已保存';
    });
  }

  /** 读取指定文件的历史版本列表，供右侧版本面板展示。 */
  async function inspectVersions(item: HistoryItem): Promise<boolean> {
    const id = selectedGroupId.value;
    if (!id) return false;
    return runGuarded(async () => {
      const res = await client.listVersions(id, item.id);
      selectedItemVersions.value = {
        itemId: item.id,
        path: item.path,
        versions: res.versions || [],
      };
    });
  }

  /** 将指定历史版本恢复为新的本地版本，并刷新该文件的版本列表。 */
  async function restoreVersion(itemId: string, versionId: string): Promise<boolean> {
    const id = selectedGroupId.value;
    if (!id) return false;
    return runGuarded(async () => {
      const res = await client.restoreVersion(id, itemId, versionId);
      selectedItemVersions.value = {
        ...selectedItemVersions.value,
        versions: res.versions || [],
      };
      notice.value = '已从 CAS 版本库恢复所选历史快照';
    });
  }

  /** 为当前组新增同步规则。 */
  async function addRule(config: RuleConfigInput): Promise<boolean> {
    const id = selectedGroupId.value;
    if (!id) return false;
    return runGuarded(async () => {
      const res = await client.addRule(id, config);
      rules.value = res.rules || [];
      notice.value = '已新增同步触发规则';
    });
  }

  /** 启用或停用一条同步规则。 */
  async function setRuleEnabled(ruleId: string, enabled: boolean): Promise<boolean> {
    const id = selectedGroupId.value;
    if (!id) return false;
    return runGuarded(async () => {
      const res = await client.setRuleEnabled(id, ruleId, enabled);
      rules.value = res.rules || [];
    });
  }

  /** 删除一条同步规则。 */
  async function deleteRule(ruleId: string): Promise<boolean> {
    const id = selectedGroupId.value;
    if (!id) return false;
    return runGuarded(async () => {
      const res = await client.deleteRule(id, ruleId);
      rules.value = res.rules || [];
      notice.value = '已删除同步触发规则';
    });
  }

  // 以下动作函数按业务流程分组返回：认证、组管理、设备信任、同步、冲突、版本、规则。
  // 返回值保持与旧版 JS 相同的字段与方法名，模板通过 `mgmt.xxx.value` 访问响应式状态。
  return {
    // 运行模式与认证状态
    mode,
    authState,
    busy,
    error,
    notice,
    // 节点与同步组基础数据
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
    // 生命周期与刷新动作
    bootstrap,
    initMode,
    clearFeedback,
    submitPassword,
    lock,
    selectGroup,
    refreshAll,
    // 同步组与设备信任动作
    pickRootDirectory,
    createGroup,
    joinGroup,
    renameSelectedGroup,
    changeSelectedGroupRoot,
    toggleGroupEnabled,
    deleteSelectedGroup,
    setDeviceTrust,
    // 同步、冲突与版本历史动作
    syncSelectedGroup,
    syncAllGroups,
    resolveConflict,
    inspectVersions,
    restoreVersion,
    // 同步规则动作
    addRule,
    setRuleEnabled,
    deleteRule,
  };
}
