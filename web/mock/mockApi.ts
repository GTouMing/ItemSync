/**
 * 离线课程设计演示使用的模拟后端 API。
 *
 * 该模块在内存中维护同步组、设备、冲突、历史版本与规则状态，并以标准 Fetch `Request` / `Response`
 * 接口暴露 `/api/*` 端点。Vite 开发服务器通过中间件把浏览器请求转发到这里，使默认演示模式也能
 * 产生真实的 `fetch` 网络请求与 JSON 响应，满足“必须发送网络请求完成前后端数据交互”的考核要求。
 * 每个 `createMockApi()` 实例拥有独立状态，便于单元测试重复创建互不干扰的环境。
 */

import type {
  ConflictRow,
  DeviceRow,
  GroupSummary,
  HistoryItem,
  RuleConfigInput,
  RuleRow,
  VersionRow,
} from '../src/types/management.ts';
import {
  sampleConflicts,
  sampleDevices,
  sampleGroups,
  sampleHistoryByGroup,
  sampleRulesByGroup,
  sampleVersionsByItem,
} from '../src/fixtures.ts';

/** mock 后端使用的固定会话令牌；demo 客户端解锁成功后携带该请求头。 */
const DEMO_TOKEN = 'demo-token';

/** 增量 ID 生成器的起始序号，与原离线演示客户端保持一致。 */
const INITIAL_SEQ = 100;

/** 默认演示密码，与 LockCard 中展示的提示和 README 说明保持一致。 */
const DEFAULT_PASSWORD = 'itemsync';

/** 预置同步根目录，让 status 接口在首次打开时就有真实感较强的路径文案。 */
const INITIAL_ROOTS: Record<string, string> = {
  work2026: 'D:\\Sync\\CourseDesign',
  home2026: 'D:\\Sync\\FamilyPhotos',
  arch2026: 'D:\\Sync\\Archive',
};

/** 把错误状态包装成带 status 属性的异常，供统一路由错误处理转换成 JSON 响应。 */
const httpError = (status: number, message: string): Error =>
  Object.assign(new Error(message), { status });

/** 创建标准 JSON 响应；所有 mock 接口都使用 application/json，符合课程考核的 JSON 数据格式要求。 */
const json = (data: unknown, status = 200): Response =>
  new Response(JSON.stringify(data), {
    status,
    headers: { 'Content-Type': 'application/json; charset=utf-8' },
  });

/** 创建统一的错误 JSON 响应。 */
const fail = (status: number, message: string): Response => json({ error: message }, status);

/** 读取并解析 JSON 请求体；空请求体返回空对象，非法 JSON 返回 400。 */
async function readJsonBody<T extends Record<string, unknown>>(request: Request): Promise<T> {
  const raw = await request.text();
  if (!raw.trim()) return {} as T;
  try {
    const parsed: unknown = JSON.parse(raw);
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
      throw new Error('not object');
    }
    return parsed as T;
  } catch {
    throw httpError(400, '请求体必须是合法 JSON 对象');
  }
}

/** 复制组摘要数组，避免响应对象直接暴露内部可变状态。 */
const cloneGroups = (groups: GroupSummary[]): GroupSummary[] =>
  groups.map((group) => ({ ...group }));

/** 复制设备行数组。 */
const cloneDevices = (devices: DeviceRow[]): DeviceRow[] =>
  devices.map((device) => ({ ...device }));

/** 复制冲突行数组。 */
const cloneConflicts = (conflicts: ConflictRow[]): ConflictRow[] =>
  conflicts.map((row) => ({ ...row }));

/** 复制文件历史条目。 */
const cloneHistory = (items: HistoryItem[]): HistoryItem[] => items.map((item) => ({ ...item }));

/** 复制版本快照条目。 */
const cloneVersions = (versions: VersionRow[]): VersionRow[] =>
  versions.map((version) => ({ ...version }));

/** 复制同步规则条目。 */
const cloneRules = (rules: RuleRow[]): RuleRow[] => rules.map((rule) => ({ ...rule }));

/** mock 路由处理函数类型。 */
export type MockApiHandler = (request: Request) => Promise<Response>;

/**
 * 创建一份独立的 mock 后端状态。
 *
 * 返回的处理函数接收标准 Request 并返回 Response，可直接由 Vite 中间件调用；
 * 测试中也可以注入给 demo 客户端作为 fetch 实现，从而在不启动真实端口的情况下验证网络交互。
 */
export function createMockApi(): MockApiHandler {
  let password = DEFAULT_PASSWORD;
  let authorized = false;
  let seq = INITIAL_SEQ;

  // 所有可变业务数据都在闭包内初始化，每次调用 createMockApi 都得到互不干扰的一份快照。
  const groups: GroupSummary[] = cloneGroups(sampleGroups);
  const roots = new Map<string, string>(Object.entries(INITIAL_ROOTS));
  const devicesByGroup = new Map<string, DeviceRow[]>(
    groups.map((group) => [group.id, sampleDevices(group.id)])
  );
  const conflictsByGroup = new Map<string, ConflictRow[]>(
    groups.map((group) => [group.id, sampleConflicts(group.id)])
  );
  const historyByGroup = new Map<string, HistoryItem[]>(
    groups.map((group) => [group.id, cloneHistory(sampleHistoryByGroup[group.id] ?? [])])
  );
  const versionsByItem = new Map<string, VersionRow[]>(
    Object.entries(sampleVersionsByItem).map(([itemId, versions]) => [
      itemId,
      cloneVersions(versions),
    ])
  );
  const rulesByGroup = new Map<string, RuleRow[]>(
    groups.map((group) => [group.id, cloneRules(sampleRulesByGroup[group.id] ?? [])])
  );
  const lastRunByGroup = new Map<string, Record<string, unknown>>();

  /** 校验会话令牌；未携带或错误时抛出 401，由顶层处理器转为 JSON 错误。 */
  function requireAuth(request: Request): void {
    const token = request.headers.get('X-ItemSync-Session');
    if (!authorized || token !== DEMO_TOKEN) {
      throw httpError(401, '管理界面已锁定');
    }
  }

  /** 按 ID 查找同步组，不存在时返回 404。 */
  function findGroup(groupId: string): GroupSummary {
    const group = groups.find((item) => item.id === groupId);
    if (!group) throw httpError(404, '未找到该同步组');
    return group;
  }

  /** 计算组运行状态摘要；停用组只返回静态信息，启用组附带设备统计与最近同步结果。 */
  function buildGroupStatus(group: GroupSummary): Record<string, unknown> {
    if (!group.enabled) {
      return { running: false, group: group.id, name: group.name, root: roots.get(group.id) ?? '' };
    }
    const devices = devicesByGroup.get(group.id) ?? [];
    const onlineCount = devices.filter((device) => device.presence === 'ONLINE').length;
    const trustedCount = devices.filter((device) => device.locallyTrusted).length;
    return {
      running: true,
      group: group.id,
      name: group.name,
      nodeId: 'demo-node-windows-01',
      fingerprint: 'a94e0c8b3d082f6a52855a189d352c171b1e343a3d686c6cf1ede4e8e1d4fbf9',
      port: 47800,
      root: roots.get(group.id) ?? '',
      openConflicts: (conflictsByGroup.get(group.id) ?? []).length,
      trustWarning: onlineCount > 0 && trustedCount === 0,
      lastError: null,
      lastRun: lastRunByGroup.get(group.id) ?? null,
    };
  }

  /** 执行单个组的同步模拟；无在线可信设备时不做任何变更，否则返回固定计数。 */
  function runGroupSync(
    groupId: string
  ): Array<{ pulled: number; deleted: number; conflicts: number; pendingPush: number }> {
    const group = findGroup(groupId);
    if (!group.enabled) throw httpError(409, '同步组已停用');
    const trustedOnline = (devicesByGroup.get(groupId) ?? []).filter(
      (device) => device.presence === 'ONLINE' && device.locallyTrusted
    );
    if (trustedOnline.length === 0) return [];
    const result = { pulled: 2, deleted: 0, conflicts: 0, pendingPush: 1 };
    lastRunByGroup.set(groupId, { ...result, at: new Date().toISOString() });
    return [result];
  }

  /**
   * 处理一次 HTTP 请求。
   *
   * 路径约定：浏览器端的 demo 客户端统一请求 `/api/...`，本函数去掉 `/api` 前缀后进行路由匹配，
   * 避免与实时联调模式同源根路径 `/groups`、`/state` 等接口发生混淆。
   */
  async function route(request: Request): Promise<Response> {
    const url = new URL(request.url);
    const rawPath = url.pathname;
    if (!rawPath.startsWith('/api/') && rawPath !== '/api') {
      throw httpError(404, '未找到 mock 接口');
    }
    const path = rawPath.slice(4) || '/';

    // 公开接口：状态探测、设置密码与解锁不需要已有会话令牌。
    if (path === '/state') {
      return json({ state: password ? 'locked' : 'setup' });
    }
    if (path === '/setup') {
      const body = await readJsonBody<{ password?: string }>(request);
      if (!body.password) return fail(401, '密码不能为空');
      password = body.password;
      authorized = true;
      return json({ token: DEMO_TOKEN });
    }
    if (path === '/unlock') {
      const body = await readJsonBody<{ password?: string }>(request);
      if (body.password !== password) return fail(401, '密码错误（离线演示默认密码为 itemsync）');
      authorized = true;
      return json({ token: DEMO_TOKEN });
    }
    if (path === '/release') {
      authorized = false;
      return new Response(null, { status: 204 });
    }

    // 除以上公开入口外，所有业务接口都要求携带有效会话令牌。
    requireAuth(request);

    if (path === '/groups') {
      return json(cloneGroups(groups));
    }
    if (path === '/root/pick') {
      return json({ path: `D:\\Sync\\DemoFolder_${++seq}` });
    }
    if (path === '/groups/create') {
      const body = await readJsonBody<{ name?: string; rootPath?: string }>(request);
      const name = (body.name ?? '').trim();
      if (!name) return fail(400, '同步组名称不能为空');
      if (groups.length >= 5) return fail(422, '已达到本机 5 个同步组上限');
      const id = Math.random().toString(36).slice(2, 10).padEnd(8, '0');
      const rootPath = (body.rootPath ?? '').trim() || `D:\\Sync\\${name}`;
      groups.push({ id, name, enabled: true });
      roots.set(id, rootPath);
      devicesByGroup.set(id, []);
      conflictsByGroup.set(id, []);
      historyByGroup.set(id, []);
      rulesByGroup.set(id, []);
      return json({ id });
    }

    // 加入已有组：校验 8 位组 ID、查重与组数上限，与真实管理后端规则一致。
    const joinMatch = path.match(/^\/groups\/join\/([^/]+)$/);
    if (joinMatch) {
      const groupId = decodeURIComponent(joinMatch[1]).trim().toLowerCase();
      const body = await readJsonBody<{ name?: string; rootPath?: string }>(request);
      if (!/^[a-z0-9]{8}$/.test(groupId)) return fail(400, '同步组 ID 必须为 8 位小写字母或数字');
      if (groups.some((group) => group.id === groupId)) return fail(409, '该同步组已存在');
      if (groups.length >= 5) return fail(422, '已达到本机 5 个同步组上限');
      const name = (body.name ?? '').trim() || groupId;
      const rootPath = (body.rootPath ?? '').trim() || `D:\\Sync\\${groupId}`;
      groups.push({ id: groupId, name, enabled: true });
      roots.set(groupId, rootPath);
      devicesByGroup.set(groupId, []);
      conflictsByGroup.set(groupId, []);
      historyByGroup.set(groupId, []);
      rulesByGroup.set(groupId, []);
      return json({ id: groupId });
    }

    // 同步组级别的重命名、换目录、启停与删除操作。
    const renameMatch = path.match(/^\/groups\/([^/]+)\/rename$/);
    if (renameMatch) {
      const group = findGroup(decodeURIComponent(renameMatch[1]));
      const body = await readJsonBody<{ name?: string }>(request);
      group.name = (body.name ?? '').trim();
      return json({ name: group.name });
    }
    const rootMatch = path.match(/^\/groups\/([^/]+)\/root$/);
    if (rootMatch) {
      const groupId = decodeURIComponent(rootMatch[1]);
      findGroup(groupId);
      const body = await readJsonBody<{ rootPath?: string }>(request);
      const root = (body.rootPath ?? '').trim();
      roots.set(groupId, root);
      return json({ group: groupId, root, appliesOnRestart: false });
    }
    const enabledMatch = path.match(/^\/groups\/([^/]+)\/enabled$/);
    if (enabledMatch) {
      const group = findGroup(decodeURIComponent(enabledMatch[1]));
      const body = await readJsonBody<{ enabled?: boolean }>(request);
      group.enabled = Boolean(body.enabled);
      return json({ group: group.id, enabled: group.enabled, appliesOnRestart: false });
    }
    const deleteMatch = path.match(/^\/groups\/([^/]+)\/delete$/);
    if (deleteMatch) {
      const groupId = decodeURIComponent(deleteMatch[1]);
      findGroup(groupId);
      groups.splice(
        groups.findIndex((group) => group.id === groupId),
        1
      );
      devicesByGroup.delete(groupId);
      conflictsByGroup.delete(groupId);
      historyByGroup.delete(groupId);
      rulesByGroup.delete(groupId);
      lastRunByGroup.delete(groupId);
      roots.delete(groupId);
      return new Response(null, { status: 204 });
    }

    if (path === '/status') {
      return json({
        nodeId: 'demo-node-windows-01',
        deviceId: 'desk-demo-2026',
        displayName: 'ItemSync 演示主机（Windows）',
        fingerprint: 'a94e0c8b3d082f6a52855a189d352c171b1e343a3d686c6cf1ede4e8e1d4fbf9',
        port: 47800,
        running: true,
        groupCount: groups.length,
        enabledGroupCount: groups.filter((group) => group.enabled).length,
      });
    }
    const statusMatch = path.match(/^\/status\/([^/]+)$/);
    if (statusMatch) {
      return json(buildGroupStatus(findGroup(decodeURIComponent(statusMatch[1]))));
    }

    const devicesMatch = path.match(/^\/devices\/([^/]+)$/);
    if (devicesMatch) {
      const groupId = decodeURIComponent(devicesMatch[1]);
      findGroup(groupId);
      return json({ group: groupId, devices: cloneDevices(devicesByGroup.get(groupId) ?? []) });
    }
    const trustMatch = path.match(/^\/devices\/([^/]+)\/([^/]+)\/trust$/);
    if (trustMatch) {
      const groupId = decodeURIComponent(trustMatch[1]);
      const deviceId = decodeURIComponent(trustMatch[2]);
      findGroup(groupId);
      const list = devicesByGroup.get(groupId) ?? [];
      const target = list.find((device) => device.id === deviceId);
      if (!target) return fail(404, '未找到该设备');
      const body = await readJsonBody<{ trusted?: boolean }>(request);
      target.locallyTrusted = Boolean(body.trusted);
      return json({ group: groupId, devices: cloneDevices(list) });
    }

    const syncMatch = path.match(/^\/groups\/([^/]+)\/sync$/);
    if (syncMatch) {
      return json(runGroupSync(decodeURIComponent(syncMatch[1])));
    }
    if (path === '/sync/all') {
      const runs: Array<{
        pulled: number;
        deleted: number;
        conflicts: number;
        pendingPush: number;
      }> = [];
      for (const group of groups) {
        if (!group.enabled) continue;
        runs.push(...runGroupSync(group.id));
      }
      return json(runs);
    }

    const conflictsMatch = path.match(/^\/conflicts\/([^/]+)$/);
    if (conflictsMatch) {
      const groupId = decodeURIComponent(conflictsMatch[1]);
      findGroup(groupId);
      return json({
        group: groupId,
        conflicts: cloneConflicts(conflictsByGroup.get(groupId) ?? []),
      });
    }
    const resolveMatch = path.match(/^\/conflicts\/([^/]+)\/([^/]+)\/resolve$/);
    if (resolveMatch) {
      const groupId = decodeURIComponent(resolveMatch[1]);
      const conflictId = decodeURIComponent(resolveMatch[2]);
      findGroup(groupId);
      // mock 只演示裁决后冲突从列表消失；真实后端还会按选项落盘冲突副本或覆盖版本。
      const next = (conflictsByGroup.get(groupId) ?? []).filter(
        (conflict) => conflict.id !== conflictId
      );
      conflictsByGroup.set(groupId, next);
      return json({ group: groupId, conflicts: cloneConflicts(next) });
    }

    const historyMatch = path.match(/^\/history\/([^/]+)$/);
    if (historyMatch) {
      const groupId = decodeURIComponent(historyMatch[1]);
      findGroup(groupId);
      return json({ group: groupId, items: cloneHistory(historyByGroup.get(groupId) ?? []) });
    }
    const versionsMatch = path.match(/^\/versions\/([^/]+)\/([^/]+)$/);
    if (versionsMatch) {
      const groupId = decodeURIComponent(versionsMatch[1]);
      const itemId = decodeURIComponent(versionsMatch[2]);
      findGroup(groupId);
      return json({ group: groupId, versions: cloneVersions(versionsByItem.get(itemId) ?? []) });
    }
    const restoreMatch = path.match(/^\/versions\/([^/]+)\/([^/]+)\/([^/]+)\/restore$/);
    if (restoreMatch) {
      const groupId = decodeURIComponent(restoreMatch[1]);
      const itemId = decodeURIComponent(restoreMatch[2]);
      const versionId = decodeURIComponent(restoreMatch[3]);
      findGroup(groupId);
      const list = versionsByItem.get(itemId) ?? [];
      const source = list.find((version) => version.id === versionId);
      if (!source) return fail(404, '未找到指定历史版本');
      const nowIso = new Date().toISOString();
      list.unshift({ id: `ver-${++seq}`, size: source.size, mtime: nowIso, createdAt: nowIso });
      versionsByItem.set(itemId, list);
      return json({ group: groupId, versions: cloneVersions(list) });
    }

    const rulesMatch = path.match(/^\/rules\/([^/]+)$/);
    if (rulesMatch) {
      const groupId = decodeURIComponent(rulesMatch[1]);
      findGroup(groupId);
      return json({ group: groupId, rules: cloneRules(rulesByGroup.get(groupId) ?? []) });
    }
    const addRuleMatch = path.match(/^\/rules\/([^/]+)\/add$/);
    if (addRuleMatch) {
      const groupId = decodeURIComponent(addRuleMatch[1]);
      findGroup(groupId);
      const config = await readJsonBody<RuleConfigInput & Record<string, unknown>>(request);
      const list = rulesByGroup.get(groupId) ?? [];
      const readable =
        config.type === 'directory'
          ? '目录内容变化时自动同步'
          : `每周 ${(config.days ?? []).join(', ')} ${config.time} (${config.zone})`;
      list.push({
        id: `rule-${++seq}`,
        enabled: true,
        kind: config.type,
        config: config as unknown as Record<string, unknown>,
        readable,
      });
      rulesByGroup.set(groupId, list);
      return json({ group: groupId, rules: cloneRules(list) });
    }
    const ruleEnabledMatch = path.match(/^\/rules\/([^/]+)\/([^/]+)\/enabled$/);
    if (ruleEnabledMatch) {
      const groupId = decodeURIComponent(ruleEnabledMatch[1]);
      const ruleId = decodeURIComponent(ruleEnabledMatch[2]);
      findGroup(groupId);
      const list = rulesByGroup.get(groupId) ?? [];
      const target = list.find((rule) => rule.id === ruleId);
      if (!target) return fail(404, '未找到同步规则');
      const body = await readJsonBody<{ enabled?: boolean }>(request);
      target.enabled = Boolean(body.enabled);
      return json({ group: groupId, rules: cloneRules(list) });
    }
    const ruleDeleteMatch = path.match(/^\/rules\/([^/]+)\/([^/]+)\/delete$/);
    if (ruleDeleteMatch) {
      const groupId = decodeURIComponent(ruleDeleteMatch[1]);
      const ruleId = decodeURIComponent(ruleDeleteMatch[2]);
      findGroup(groupId);
      const next = (rulesByGroup.get(groupId) ?? []).filter((rule) => rule.id !== ruleId);
      rulesByGroup.set(groupId, next);
      return json({ group: groupId, rules: cloneRules(next) });
    }

    if (path === '/data-dir') {
      return json({ path: 'C:\\Users\\Demo\\AppData\\Roaming\\ItemSync\\itemsync_v2' });
    }

    throw httpError(404, '未找到 mock 接口');
  }

  // 顶层统一捕获路由抛出的 HTTP 错误与未知异常，保证 mock API 永远返回 JSON 响应。
  return async (request: Request): Promise<Response> => {
    try {
      return await route(request);
    } catch (error) {
      const status =
        typeof (error as { status?: unknown }).status === 'number'
          ? (error as { status: number }).status
          : 500;
      const message = error instanceof Error ? error.message : 'mock 服务内部错误';
      return fail(status, message);
    }
  };
}
