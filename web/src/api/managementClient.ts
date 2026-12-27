/**
 * ItemSync 管理接口客户端层。
 *
 * 本文件同时提供两种实现，并对外暴露相同的业务方法集合，供 `useManagement` 组合式状态层统一调用：
 *
 * 1. `createLiveClient()`：直连桌面端 Dart `ManagementHttpServer` 的回环 HTTP 接口。该实现严格遵循
 *    `docs/管理接口契约.md`：请求体为 `text/plain;charset=UTF-8`，认证接口返回会话令牌纯文本，
 *    业务接口返回 JSON，错误状态被映射为带 `status` 的 Error 对象。
 * 2. `createDemoClient()`：离线课程设计演示客户端。它不再把业务数据保存在浏览器内存，而是通过
 *    `fetch('/api/...')` 发送真实网络请求到 Vite 中间件托管的 mock API，请求与响应均为标准 JSON。
 *    这样默认 `npm run dev` 模式也能满足课程“必须发送网络请求完成前后端数据交互”的要求。
 *
 * 测试通过向两个工厂函数注入 `fetchImpl` 来验证请求路径、请求头、请求体与错误处理，不依赖真实网络。
 *
 * 契约差异说明：
 * - live 模式请求根路径（如 `/state`、`/groups`），请求体为纯文本；仅认证接口返回令牌文本，
 *   其余业务响应均为 JSON；
 * - demo 模式请求 `/api/...` 前缀，请求体与响应均为 JSON，认证接口返回 `{ token }`；
 *   会话令牌通过 `X-ItemSync-Session` 请求头传递，mock API 会校验该头。
 *
 * 错误约定：
 * - 所有非 2xx 响应统一转换为带 `status` 属性的 Error，供 `useManagement` 判断 401 并回到锁定界面；
 * - demo 模式优先使用 mock API 返回的 `error` 字段文案，实时模式遵循原有错误映射；
 * - 任何客户端方法都不返回裸 Response，而是返回已经解析完毕的领域对象或字符串。
 */

import type {
  AuthState,
  ConflictChoice,
  ConflictListResponse,
  DataDirResponse,
  DeviceListResponse,
  GroupEnabledResponse,
  GroupIdResponse,
  GroupRootResponse,
  GroupStatus,
  GroupSummary,
  HistoryListResponse,
  ManagementClient,
  ManagementMode,
  NodeStatus,
  PickDirectoryResponse,
  RuleConfigInput,
  RulesResponse,
  SyncCounters,
  VersionsResponse,
} from '../types/management.ts';

/** 可注入的 fetch 函数签名，便于测试中使用确定性桩函数替代真实网络。 */
export type FetchLike = (input: RequestInfo | URL, init?: RequestInit) => Promise<Response>;

/** 默认 fetch 实现，延迟到调用时读取全局 fetch，避免测试环境替换全局对象后仍引用旧值。 */
const defaultFetch: FetchLike = (input, init) => fetch(input, init);

/**
 * 两种客户端的会话令牌均保存在各自工厂函数闭包的 `token` 变量中：
 * - 解锁/设置密码成功后写入；
 * - release 或收到 401 时清空；
 * - 每个需要认证的请求在发送前读取并写入 `X-ItemSync-Session` 请求头。
 * 令牌不暴露到组件层，也不持久化到 localStorage，符合本机回环管理接口的轻量定位。
 */

/** live 与 demo 客户端统一抛出的接口错误：附带 HTTP 状态码供状态层判断是否应重新锁定。 */
export type ApiError = Error & { status?: number };

/** 契约中认证类接口的文本请求内容类型，必须与 Dart 端校验保持一致。 */
const TEXT_UTF8 = 'text/plain;charset=UTF-8';

/** demo/mock API 使用的 JSON 请求内容类型。 */
const JSON_UTF8 = 'application/json; charset=utf-8';

/** 构造带状态码的 API 错误对象。 */
function apiError(status: number, message?: string): ApiError {
  const error = new Error(message || `请求失败（HTTP ${status}）`) as ApiError;
  error.status = status;
  return error;
}

/** 从错误响应体中尽量提取后端返回的错误说明，解析失败时回退到默认文案。 */
async function errorMessage(response: Response, fallback: string): Promise<string> {
  try {
    const text = await response.text();
    if (!text) return fallback;
    try {
      const parsed = JSON.parse(text) as { error?: unknown; message?: unknown };
      const message = parsed.error ?? parsed.message;
      return typeof message === 'string' && message.trim() ? message : text;
    } catch {
      return text.trim() || fallback;
    }
  } catch {
    return fallback;
  }
}

/**
 * 创建直连 Dart ManagementHttpServer 的实机客户端。
 *
 * `fetchImpl` 默认使用全局 fetch；测试可注入桩函数验证每次请求的路径、请求头与请求体。
 * 客户端持有内存会话令牌，解锁成功后自动附加到后续请求的 `X-ItemSync-Session` 头。
 */
export function createLiveClient(fetchImpl: FetchLike = defaultFetch): ManagementClient {
  let token = '';

  /**
   * 发送一次 POST 请求并统一映射 HTTP 错误状态。
   *
   * - 401：清除本地令牌，提示会话锁定或密码错误。
   * - 423：系统锁屏状态。
   * - 429：密码校验限速，提示稍后重试。
   * - 其它非 2xx：抛出带状态码的通用错误。
   */
  async function post(
    path: string,
    body: string | undefined = undefined,
    { requireAuth = true }: { requireAuth?: boolean } = {}
  ): Promise<Response> {
    const headers: Record<string, string> = {};
    if (requireAuth && token) {
      headers['X-ItemSync-Session'] = token;
    }
    if (body !== undefined) {
      headers['Content-Type'] = TEXT_UTF8;
    }
    const res = await fetchImpl(path, {
      method: 'POST',
      cache: 'no-store',
      credentials: 'omit',
      headers,
      body,
    });
    if (res.status === 401) {
      token = '';
      throw apiError(401, '会话已锁定或密码错误');
    }
    if (res.status === 423) {
      throw apiError(423, '系统处于锁屏状态，暂不可解锁');
    }
    if (res.status === 429) {
      throw apiError(429, '操作过于频繁，请 1 秒后再试');
    }
    if (!res.ok) {
      throw apiError(res.status, `服务端返回状态码 ${res.status}`);
    }
    return res;
  }

  /**
   * 以下方法顺序与 docs/管理接口契约.md 的章节顺序保持一致，便于对照维护。
   *
   * 分组顺序依次为：认证、同步组管理、设备信任、手动同步、冲突处理、版本历史、
   * 同步规则与数据目录，与后端 `ManagementHttpServer` 的路由分组一致。
   * 除认证与 state 外，每个请求都会在 `post` 中自动附带会话令牌。
   */
  return {
    mode: 'live',
    get isAuthenticated() {
      return Boolean(token);
    },
    /**
     * 查询认证状态：返回 locked 或 setup。
     *
     * state 接口不需要会话令牌，成功响应为纯文本；这里将任何非 setup 的结果归一化为 locked，
     * 防止后端返回未知文本时界面误进入设置流程。
     */
    async checkState(): Promise<'setup' | 'locked'> {
      const res = await post('/state', undefined, { requireAuth: false });
      const state = (await res.text()).trim();
      return state === 'setup' ? 'setup' : 'locked';
    },
    /** 首次设置本机密码并保存返回的会话令牌。 */
    async setupPassword(password: string): Promise<string> {
      const res = await post('/setup', password, { requireAuth: false });
      token = (await res.text()).trim();
      return token;
    },
    /** 使用本机密码解锁并保存会话令牌。 */
    async unlock(password: string): Promise<string> {
      const res = await post('/unlock', password, { requireAuth: false });
      token = (await res.text()).trim();
      return token;
    },
    /** 注销当前会话；网络失败时静默忽略，确保本地状态仍能退出。 */
    async release(): Promise<void> {
      if (!token) return;
      const old = token;
      token = '';
      try {
        await fetchImpl('/release', {
          method: 'POST',
          credentials: 'omit',
          headers: { 'X-ItemSync-Session': old },
        });
      } catch {
        // 离线或已超时时静默忽略
      }
    },
    /**
     * 读取全部同步组列表。
     *
     * 响应体直接是 JSON 数组；状态层会在 loadAll 中与节点状态、数据目录并行加载。
     */
    async listGroups(): Promise<GroupSummary[]> {
      const res = await post('/groups');
      return (await res.json()) as GroupSummary[];
    },
    /** 请求桌面端宿主弹出系统目录选择器并轮询结果。 */
    async pickDirectory(): Promise<string | null> {
      const first = await post('/root/pick');
      if (first.status !== 202) return null;
      for (let i = 0; i < 120; i++) {
        await new Promise((resolve) => setTimeout(resolve, 400));
        const poll = await post('/root/result');
        if (poll.status === 202) continue;
        if (poll.status === 204) return null;
        return (await poll.text()).trim();
      }
      throw apiError(408, '等待目录选择超时');
    },
    /** 新建同步组；有根目录时发送 JSON 字符串，否则发送名称纯文本以兼容旧宿主。 */
    async createGroup(name: string, rootPath = ''): Promise<string> {
      const trimmedPath = rootPath ? rootPath.trim() : '';
      const payload = trimmedPath
        ? JSON.stringify({ name: name.trim(), rootPath: trimmedPath })
        : name.trim();
      const res = await post('/groups/create', payload);
      return (await res.text()).trim();
    },
    /** 按 8 位组 ID 加入已有同步组。 */
    async joinGroup(groupId: string, name: string, rootPath = ''): Promise<string> {
      const trimmedPath = rootPath ? rootPath.trim() : '';
      const payload = trimmedPath
        ? JSON.stringify({ name: name.trim(), rootPath: trimmedPath })
        : name.trim();
      const res = await post(
        `/groups/join/${encodeURIComponent(groupId.trim().toLowerCase())}`,
        payload
      );
      return (await res.text()).trim();
    },
    /** 重命名同步组。 */
    async renameGroup(groupId: string, newName: string): Promise<string> {
      const res = await post(`/groups/${encodeURIComponent(groupId)}/rename`, newName.trim());
      return (await res.text()).trim();
    },
    /** 修改同步组根目录，返回更新后的根路径信息。 */
    async changeGroupRoot(groupId: string, newRootPath: string): Promise<GroupRootResponse> {
      const res = await post(`/groups/${encodeURIComponent(groupId)}/root`, newRootPath.trim());
      return (await res.json()) as GroupRootResponse;
    },
    /** 启用或停用同步组。 */
    async setGroupEnabled(groupId: string, enabled: boolean): Promise<GroupEnabledResponse> {
      const res = await post(
        `/groups/${encodeURIComponent(groupId)}/enabled`,
        String(Boolean(enabled))
      );
      return (await res.json()) as GroupEnabledResponse;
    },
    /** 删除同步组元数据；磁盘目录保留。 */
    async deleteGroup(groupId: string): Promise<void> {
      await post(`/groups/${encodeURIComponent(groupId)}/delete`, '');
    },
    /** 读取本机节点身份与端口信息。 */
    async nodeStatus(): Promise<NodeStatus> {
      const res = await post('/status');
      return (await res.json()) as NodeStatus;
    },
    /** 读取指定同步组运行状态。 */
    async groupStatus(groupId: string): Promise<GroupStatus> {
      const res = await post(`/status/${encodeURIComponent(groupId)}`);
      return (await res.json()) as GroupStatus;
    },
    /** 读取组内已知设备列表。 */
    async listDevices(groupId: string): Promise<DeviceListResponse> {
      const res = await post(`/devices/${encodeURIComponent(groupId)}`);
      return (await res.json()) as DeviceListResponse;
    },
    /** 切换某台设备的本地信任开关。 */
    async setDeviceTrust(
      groupId: string,
      deviceId: string,
      trusted: boolean
    ): Promise<DeviceListResponse> {
      const res = await post(
        `/devices/${encodeURIComponent(groupId)}/${encodeURIComponent(deviceId)}/trust`,
        String(Boolean(trusted))
      );
      return (await res.json()) as DeviceListResponse;
    },
    /** 手动同步指定同步组。 */
    async syncGroup(groupId: string): Promise<SyncCounters[]> {
      const res = await post(`/groups/${encodeURIComponent(groupId)}/sync`, '');
      return (await res.json()) as SyncCounters[];
    },
    /** 手动同步全部已启用同步组。 */
    async syncAll(): Promise<SyncCounters[]> {
      const res = await post('/sync/all', '');
      return (await res.json()) as SyncCounters[];
    },
    /** 读取指定组未解决冲突列表。 */
    async listConflicts(groupId: string): Promise<ConflictListResponse> {
      const res = await post(`/conflicts/${encodeURIComponent(groupId)}`, '');
      return (await res.json()) as ConflictListResponse;
    },
    /** 提交冲突裁决。 */
    async resolveConflict(
      groupId: string,
      conflictId: string,
      choice: ConflictChoice
    ): Promise<ConflictListResponse> {
      const res = await post(
        `/conflicts/${encodeURIComponent(groupId)}/${encodeURIComponent(conflictId)}/resolve`,
        choice
      );
      return (await res.json()) as ConflictListResponse;
    },
    /** 读取存在历史版本的文件列表。 */
    async listHistory(groupId: string): Promise<HistoryListResponse> {
      const res = await post(`/history/${encodeURIComponent(groupId)}`, '');
      return (await res.json()) as HistoryListResponse;
    },
    /** 读取指定文件历史版本快照。 */
    async listVersions(groupId: string, itemId: string): Promise<VersionsResponse> {
      const res = await post(
        `/versions/${encodeURIComponent(groupId)}/${encodeURIComponent(itemId)}`,
        ''
      );
      return (await res.json()) as VersionsResponse;
    },
    /** 将指定历史版本恢复为新的本地版本。 */
    async restoreVersion(
      groupId: string,
      itemId: string,
      versionId: string
    ): Promise<VersionsResponse> {
      const res = await post(
        `/versions/${encodeURIComponent(groupId)}/${encodeURIComponent(itemId)}/${encodeURIComponent(versionId)}/restore`,
        ''
      );
      return (await res.json()) as VersionsResponse;
    },
    /** 读取同步规则列表。 */
    async listRules(groupId: string): Promise<RulesResponse> {
      const res = await post(`/rules/${encodeURIComponent(groupId)}`, '');
      return (await res.json()) as RulesResponse;
    },
    /** 新增同步规则。 */
    async addRule(groupId: string, config: RuleConfigInput): Promise<RulesResponse> {
      const res = await post(`/rules/${encodeURIComponent(groupId)}/add`, JSON.stringify(config));
      return (await res.json()) as RulesResponse;
    },
    /** 启用或停用同步规则。 */
    async setRuleEnabled(
      groupId: string,
      ruleId: string,
      enabled: boolean
    ): Promise<RulesResponse> {
      const res = await post(
        `/rules/${encodeURIComponent(groupId)}/${encodeURIComponent(ruleId)}/enabled`,
        String(Boolean(enabled))
      );
      return (await res.json()) as RulesResponse;
    },
    /** 删除同步规则。 */
    async deleteRule(groupId: string, ruleId: string): Promise<RulesResponse> {
      const res = await post(
        `/rules/${encodeURIComponent(groupId)}/${encodeURIComponent(ruleId)}/delete`,
        ''
      );
      return (await res.json()) as RulesResponse;
    },
    /** 读取本机数据目录路径。 */
    async dataDir(): Promise<DataDirResponse> {
      const res = await post('/data-dir');
      return (await res.json()) as DataDirResponse;
    },
  };
}

/**
 * 创建离线演示客户端。
 *
 * 与旧版内存演示客户端不同，这里所有业务操作都通过 `fetchImpl` 请求 `/api/*` mock API，
 * 解锁后附带的会话令牌、请求方法、JSON 请求体与响应解析路径与真实网络交互保持一致。
 * 若未注入 `fetchImpl`，浏览器中的默认实现会由 Vite mock 插件处理。
 */
export function createDemoClient(
  fetchImpl: FetchLike = defaultFetch
): ManagementClient & { demoPasswordHint: string } {
  let token = '';

  /**
   * demo 客户端向 mock API 发送 JSON POST 请求的内部实现。
   *
   * 与 live 客户端的 `post` 相比有三点契约差异：
   * 1. 请求路径统一增加 `/api` 前缀，避免与实时联调模式的根路径混用；
   * 2. 请求体使用 `JSON.stringify` 序列化并设置 `application/json; charset=utf-8`；
   * 3. 错误响应优先读取 mock API 的 `{ error }` 字段作为提示文案。
   *
   * 401 时同样清空本地令牌，使状态层回到锁定界面；204 响应返回 undefined 以适配删除类接口。
   */
  async function post<T>(
    path: string,
    body: unknown = undefined,
    { requireAuth = true }: { requireAuth?: boolean } = {}
  ): Promise<T> {
    const headers: Record<string, string> = {};
    if (requireAuth && token) {
      headers['X-ItemSync-Session'] = token;
    }
    if (body !== undefined) {
      headers['Content-Type'] = JSON_UTF8;
    }
    const res = await fetchImpl(`/api${path}`, {
      method: 'POST',
      cache: 'no-store',
      credentials: 'omit',
      headers,
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    if (res.status === 401) {
      token = '';
      throw apiError(401, await errorMessage(res, '管理界面已锁定或密码错误'));
    }
    if (res.status === 429) {
      throw apiError(429, await errorMessage(res, '操作过于频繁，请稍后再试'));
    }
    if (!res.ok) {
      throw apiError(res.status, await errorMessage(res, `请求失败（HTTP ${res.status}）`));
    }
    if (res.status === 204) {
      return undefined as T;
    }
    const text = await res.text();
    if (!text) return undefined as T;
    const parsed: unknown = JSON.parse(text);
    return parsed as T;
  }

  /**
   * demo 客户端对外暴露与 live 客户端完全一致的 ManagementClient 接口，
   * 因此 `useManagement` 切换模式时不需要分支处理；额外提供 `demoPasswordHint`
   * 供说明文档或后续界面使用。所有业务操作都经过 `post` 发起 `/api` 请求，
   * 浏览器 Network 面板可直接观察到每一步网络交互。
   */
  return {
    mode: 'demo',
    /** 离线演示默认密码提示，供界面或文档展示。 */
    demoPasswordHint: 'itemsync',
    get isAuthenticated() {
      return Boolean(token);
    },
    /**
     * 查询 mock 认证状态：mock 后端初始化时始终为已锁定状态。
     *
     * 与 live 模式的文本响应不同，demo 接口响应为 JSON `{ state }`，
     * 由 demo 后端的初始密码和设置流程共同维护该状态。
     */
    async checkState(): Promise<'setup' | 'locked'> {
      const res = await post<{ state: AuthState }>('/state', undefined, { requireAuth: false });
      return res.state === 'setup' ? 'setup' : 'locked';
    },
    /** 调用 mock 设置密码接口并保存返回的会话令牌。 */
    async setupPassword(password: string): Promise<string> {
      const res = await post<{ token: string }>('/setup', { password }, { requireAuth: false });
      token = res.token;
      return token;
    },
    /** 调用 mock 解锁接口并保存返回的会话令牌。 */
    async unlock(password: string): Promise<string> {
      const res = await post<{ token: string }>('/unlock', { password }, { requireAuth: false });
      token = res.token;
      return token;
    },
    /** 注销 mock 会话并清空本地令牌。 */
    async release(): Promise<void> {
      if (!token) return;
      const old = token;
      token = '';
      try {
        await fetchImpl('/api/release', {
          method: 'POST',
          credentials: 'omit',
          headers: { 'X-ItemSync-Session': old },
        });
      } catch {
        // mock 调用失败时仍保持已退出状态
      }
    },
    /** 请求 mock 同步组列表。 */
    async listGroups(): Promise<GroupSummary[]> {
      return post<GroupSummary[]>('/groups');
    },
    /** 请求 mock 生成一个演示目录路径。 */
    async pickDirectory(): Promise<string | null> {
      const res = await post<PickDirectoryResponse>('/root/pick');
      return res.path || null;
    },
    /** 请求 mock 新建同步组并返回新组 ID。 */
    async createGroup(name: string, rootPath = ''): Promise<string> {
      const res = await post<GroupIdResponse>('/groups/create', {
        name: name.trim(),
        rootPath: rootPath.trim(),
      });
      return res.id;
    },
    /** 请求 mock 加入已有同步组。 */
    async joinGroup(groupId: string, name: string, rootPath = ''): Promise<string> {
      const res = await post<GroupIdResponse>(
        `/groups/join/${encodeURIComponent(groupId.trim().toLowerCase())}`,
        { name: name.trim(), rootPath: rootPath.trim() }
      );
      return res.id;
    },
    /** 请求 mock 重命名同步组并返回保存后的名称。 */
    async renameGroup(groupId: string, newName: string): Promise<string> {
      const res = await post<{ name: string }>(`/groups/${encodeURIComponent(groupId)}/rename`, {
        name: newName.trim(),
      });
      return res.name;
    },
    /** 请求 mock 修改同步组根目录。 */
    async changeGroupRoot(groupId: string, newRootPath: string): Promise<GroupRootResponse> {
      return post<GroupRootResponse>(`/groups/${encodeURIComponent(groupId)}/root`, {
        rootPath: newRootPath.trim(),
      });
    },
    /** 请求 mock 启用或停用同步组。 */
    async setGroupEnabled(groupId: string, enabled: boolean): Promise<GroupEnabledResponse> {
      return post<GroupEnabledResponse>(`/groups/${encodeURIComponent(groupId)}/enabled`, {
        enabled: Boolean(enabled),
      });
    },
    /** 请求 mock 删除同步组。 */
    async deleteGroup(groupId: string): Promise<void> {
      await post<void>(`/groups/${encodeURIComponent(groupId)}/delete`);
    },
    /** 读取 mock 节点状态。 */
    async nodeStatus(): Promise<NodeStatus> {
      return post<NodeStatus>('/status');
    },
    /** 读取 mock 同步组运行状态。 */
    async groupStatus(groupId: string): Promise<GroupStatus> {
      return post<GroupStatus>(`/status/${encodeURIComponent(groupId)}`);
    },
    /** 读取 mock 设备列表。 */
    async listDevices(groupId: string): Promise<DeviceListResponse> {
      return post<DeviceListResponse>(`/devices/${encodeURIComponent(groupId)}`);
    },
    /** 设置 mock 设备本地信任状态。 */
    async setDeviceTrust(
      groupId: string,
      deviceId: string,
      trusted: boolean
    ): Promise<DeviceListResponse> {
      return post<DeviceListResponse>(
        `/devices/${encodeURIComponent(groupId)}/${encodeURIComponent(deviceId)}/trust`,
        { trusted: Boolean(trusted) }
      );
    },
    /** 请求 mock 同步单个组。 */
    async syncGroup(groupId: string): Promise<SyncCounters[]> {
      return post<SyncCounters[]>(`/groups/${encodeURIComponent(groupId)}/sync`);
    },
    /** 请求 mock 同步全部已启用组。 */
    async syncAll(): Promise<SyncCounters[]> {
      return post<SyncCounters[]>('/sync/all');
    },
    /** 读取 mock 未解决冲突。 */
    async listConflicts(groupId: string): Promise<ConflictListResponse> {
      return post<ConflictListResponse>(`/conflicts/${encodeURIComponent(groupId)}`);
    },
    /** 提交 mock 冲突裁决。 */
    async resolveConflict(
      groupId: string,
      conflictId: string,
      choice: ConflictChoice
    ): Promise<ConflictListResponse> {
      return post<ConflictListResponse>(
        `/conflicts/${encodeURIComponent(groupId)}/${encodeURIComponent(conflictId)}/resolve`,
        { choice }
      );
    },
    /** 读取 mock 历史文件列表。 */
    async listHistory(groupId: string): Promise<HistoryListResponse> {
      return post<HistoryListResponse>(`/history/${encodeURIComponent(groupId)}`);
    },
    /** 读取 mock 文件历史版本。 */
    async listVersions(groupId: string, itemId: string): Promise<VersionsResponse> {
      return post<VersionsResponse>(
        `/versions/${encodeURIComponent(groupId)}/${encodeURIComponent(itemId)}`
      );
    },
    /** 请求 mock 恢复历史版本。 */
    async restoreVersion(
      groupId: string,
      itemId: string,
      versionId: string
    ): Promise<VersionsResponse> {
      return post<VersionsResponse>(
        `/versions/${encodeURIComponent(groupId)}/${encodeURIComponent(itemId)}/${encodeURIComponent(versionId)}/restore`
      );
    },
    /** 读取 mock 同步规则。 */
    async listRules(groupId: string): Promise<RulesResponse> {
      return post<RulesResponse>(`/rules/${encodeURIComponent(groupId)}`);
    },
    /** 新增 mock 同步规则。 */
    async addRule(groupId: string, config: RuleConfigInput): Promise<RulesResponse> {
      return post<RulesResponse>(`/rules/${encodeURIComponent(groupId)}/add`, config);
    },
    /** 启用或停用 mock 同步规则。 */
    async setRuleEnabled(
      groupId: string,
      ruleId: string,
      enabled: boolean
    ): Promise<RulesResponse> {
      return post<RulesResponse>(
        `/rules/${encodeURIComponent(groupId)}/${encodeURIComponent(ruleId)}/enabled`,
        { enabled: Boolean(enabled) }
      );
    },
    /** 删除 mock 同步规则。 */
    async deleteRule(groupId: string, ruleId: string): Promise<RulesResponse> {
      return post<RulesResponse>(
        `/rules/${encodeURIComponent(groupId)}/${encodeURIComponent(ruleId)}/delete`
      );
    },
    /** 读取 mock 数据目录路径。 */
    async dataDir(): Promise<DataDirResponse> {
      return post<DataDirResponse>('/data-dir');
    },
  };
}

/**
 * 按运行模式选择对应客户端工厂。
 *
 * - `mode === 'live'` 时创建直连 Dart ManagementHttpServer 的客户端；
 * - 其余情况创建走 `/api` mock 中间件的演示客户端；
 * - 两个工厂都接受可选的 `fetchImpl`，`useManagement` 使用默认全局 fetch，
 *   单元测试可注入记录请求的桩函数。
 */
export function createManagementClient(
  mode: ManagementMode,
  fetchImpl: FetchLike = defaultFetch
): ManagementClient {
  return mode === 'live' ? createLiveClient(fetchImpl) : createDemoClient(fetchImpl);
}
