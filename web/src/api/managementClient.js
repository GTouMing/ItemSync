import { sampleGroups, sampleDevices, sampleConflicts } from '../fixtures.js';

const TEXT_UTF8 = 'text/plain;charset=UTF-8';

function apiError(status, message) {
  const err = new Error(message || `请求失败（HTTP ${status}）`);
  err.status = status;
  return err;
}

/**
 * 直连 Dart ManagementHttpServer 的实机管理客户端（严格对齐 docs/管理接口契约.md）。
 */
export function createLiveClient(fetchImpl = fetch) {
  let token = '';

  async function post(path, body = undefined, { requireAuth = true } = {}) {
    const headers = {};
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

  return {
    mode: 'live',
    get isAuthenticated() {
      return Boolean(token);
    },
    async checkState() {
      const res = await post('/state', undefined, { requireAuth: false });
      return (await res.text()).trim();
    },
    async setupPassword(password) {
      const res = await post('/setup', password, { requireAuth: false });
      token = (await res.text()).trim();
      return token;
    },
    async unlock(password) {
      const res = await post('/unlock', password, { requireAuth: false });
      token = (await res.text()).trim();
      return token;
    },
    async release() {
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
    async listGroups() {
      const res = await post('/groups');
      return res.json();
    },
    async pickDirectory() {
      const first = await post('/root/pick');
      if (first.status !== 202) return null;
      for (let i = 0; i < 120; i++) {
        await new Promise((r) => setTimeout(r, 400));
        const poll = await post('/root/result');
        if (poll.status === 202) continue;
        if (poll.status === 204) return null;
        return (await poll.text()).trim();
      }
      throw apiError(408, '等待目录选择超时');
    },
    async createGroup(name) {
      const res = await post('/groups/create', name.trim());
      return (await res.text()).trim();
    },
    async joinGroup(groupId, name) {
      const res = await post(`/groups/join/${encodeURIComponent(groupId.trim().toLowerCase())}`, name.trim());
      return (await res.text()).trim();
    },
    async renameGroup(groupId, newName) {
      const res = await post(`/groups/${encodeURIComponent(groupId)}/rename`, newName.trim());
      return (await res.text()).trim();
    },
    async setGroupEnabled(groupId, enabled) {
      const res = await post(`/groups/${encodeURIComponent(groupId)}/enabled`, String(Boolean(enabled)));
      return res.json();
    },
    async deleteGroup(groupId) {
      await post(`/groups/${encodeURIComponent(groupId)}/delete`, '');
    },
    async nodeStatus() {
      const res = await post('/status');
      return res.json();
    },
    async groupStatus(groupId) {
      const res = await post(`/status/${encodeURIComponent(groupId)}`);
      return res.json();
    },
    async listDevices(groupId) {
      const res = await post(`/devices/${encodeURIComponent(groupId)}`);
      return res.json();
    },
    async setDeviceTrust(groupId, deviceId, trusted) {
      const res = await post(
        `/devices/${encodeURIComponent(groupId)}/${encodeURIComponent(deviceId)}/trust`,
        String(Boolean(trusted)),
      );
      return res.json();
    },
    async syncGroup(groupId) {
      const res = await post(`/groups/${encodeURIComponent(groupId)}/sync`, '');
      return res.json();
    },
    async syncAll() {
      const res = await post('/sync/all', '');
      return res.json();
    },
    async listConflicts(groupId) {
      const res = await post(`/conflicts/${encodeURIComponent(groupId)}`, '');
      return res.json();
    },
    async resolveConflict(groupId, conflictId, choice) {
      const res = await post(
        `/conflicts/${encodeURIComponent(groupId)}/${encodeURIComponent(conflictId)}/resolve`,
        choice,
      );
      return res.json();
    },
    async listHistory(groupId) {
      const res = await post(`/history/${encodeURIComponent(groupId)}`, '');
      return res.json();
    },
    async listVersions(groupId, itemId) {
      const res = await post(`/versions/${encodeURIComponent(groupId)}/${encodeURIComponent(itemId)}`, '');
      return res.json();
    },
    async restoreVersion(groupId, itemId, versionId) {
      const res = await post(
        `/versions/${encodeURIComponent(groupId)}/${encodeURIComponent(itemId)}/${encodeURIComponent(versionId)}/restore`,
        '',
      );
      return res.json();
    },
    async listRules(groupId) {
      const res = await post(`/rules/${encodeURIComponent(groupId)}`, '');
      return res.json();
    },
    async addRule(groupId, config) {
      const res = await post(`/rules/${encodeURIComponent(groupId)}/add`, JSON.stringify(config));
      return res.json();
    },
    async setRuleEnabled(groupId, ruleId, enabled) {
      const res = await post(
        `/rules/${encodeURIComponent(groupId)}/${encodeURIComponent(ruleId)}/enabled`,
        String(Boolean(enabled)),
      );
      return res.json();
    },
    async deleteRule(groupId, ruleId) {
      const res = await post(
        `/rules/${encodeURIComponent(groupId)}/${encodeURIComponent(ruleId)}/delete`,
        '',
      );
      return res.json();
    },
    async dataDir() {
      const res = await post('/data-dir');
      return res.json();
    },
  };
}

/**
 * 离线课程设计演示客户端：完全在浏览器内存中模拟 Dart 管理接口全部能力，无需后端即可演示。
 */
export function createDemoClient() {
  let password = 'itemsync';
  let authed = false;
  let seq = 100;

  const groups = sampleGroups.map((g) => ({ ...g }));
  const roots = new Map([
    ['work2026', 'D:\\Sync\\CourseDesign'],
    ['home2026', 'D:\\Sync\\FamilyPhotos'],
    ['arch2026', 'D:\\Sync\\Archive'],
  ]);
  const devicesByGroup = new Map(
    groups.map((g) => [
      g.id,
      sampleDevices(g.id).map((d) => ({
        id: d.id,
        name: d.name,
        presence: d.online ? 'ONLINE' : 'OFFLINE',
        locallyTrusted: d.local,
        remoteTrust: d.remote === '已信任' ? 'TRUSTED' : d.remote === '未信任' ? 'NOT_TRUSTED' : 'UNKNOWN',
      })),
    ]),
  );
  const conflictsByGroup = new Map(
    groups.map((g) => [
      g.id,
      sampleConflicts(g.id).map((c) => ({ ...c })),
    ]),
  );
  const historyByGroup = new Map([
    [
      'work2026',
      [
        { id: 'item-01', path: '报告/ItemSync课程设计报告.docx' },
        { id: 'item-02', path: '演示/答辩PPT.pptx' },
        { id: 'item-03', path: '笔记/同步算法推导.md' },
      ],
    ],
    [
      'home2026',
      [{ id: 'item-04', path: '相册/毕业合影.jpg' }],
    ],
  ]);
  const versionsByItem = new Map([
    [
      'item-01',
      [
        { id: 'ver-103', size: 184320, mtime: '2026-06-12T14:20:00Z', createdAt: '2026-06-12T14:20:05Z' },
        { id: 'ver-102', size: 162816, mtime: '2026-06-11T21:10:00Z', createdAt: '2026-06-11T21:10:03Z' },
        { id: 'ver-101', size: 120400, mtime: '2026-06-10T09:00:00Z', createdAt: '2026-06-10T09:00:02Z' },
      ],
    ],
    [
      'item-02',
      [
        { id: 'ver-202', size: 4210880, mtime: '2026-06-12T16:00:00Z', createdAt: '2026-06-12T16:00:02Z' },
        { id: 'ver-201', size: 3901200, mtime: '2026-06-11T18:30:00Z', createdAt: '2026-06-11T18:30:05Z' },
      ],
    ],
    [
      'item-03',
      [{ id: 'ver-301', size: 8420, mtime: '2026-06-10T20:15:00Z', createdAt: '2026-06-10T20:15:01Z' }],
    ],
    [
      'item-04',
      [{ id: 'ver-401', size: 2450100, mtime: '2026-06-09T11:20:00Z', createdAt: '2026-06-09T11:20:01Z' }],
    ],
  ]);
  const rulesByGroup = new Map([
    [
      'work2026',
      [
        {
          id: 'rule-dir-1',
          enabled: true,
          kind: 'directory',
          config: { type: 'directory' },
          readable: '目录内容变化时自动同步',
        },
        {
          id: 'rule-alarm-1',
          enabled: true,
          kind: 'alarm',
          config: { type: 'alarm', days: ['MONDAY', 'WEDNESDAY', 'FRIDAY'], time: '22:30', zone: 'Asia/Shanghai' },
          readable: '每周 FRIDAY, MONDAY, WEDNESDAY 22:30 (Asia/Shanghai)',
        },
      ],
    ],
  ]);
  const lastRunByGroup = new Map();

  function ensureAuthed() {
    if (!authed) throw apiError(401, '管理界面已锁定');
  }
  function findGroup(groupId) {
    const g = groups.find((item) => item.id === groupId);
    if (!g) throw apiError(404, '未找到该同步组');
    return g;
  }

  return {
    mode: 'demo',
    demoPasswordHint: 'itemsync',
    get isAuthenticated() {
      return authed;
    },
    async checkState() {
      return password ? 'locked' : 'setup';
    },
    async setupPassword(nextPwd) {
      if (!nextPwd) throw apiError(401, '密码不能为空');
      password = nextPwd;
      authed = true;
      return 'demo-token';
    },
    async unlock(input) {
      if (input !== password) throw apiError(401, '密码错误（离线演示默认密码为 itemsync）');
      authed = true;
      return 'demo-token';
    },
    async release() {
      authed = false;
    },
    async listGroups() {
      ensureAuthed();
      return groups.map((g) => ({ ...g }));
    },
    async pickDirectory() {
      ensureAuthed();
      return `D:\\Sync\\DemoFolder_${++seq}`;
    },
    async createGroup(name, rootPath) {
      ensureAuthed();
      if (groups.length >= 5) throw apiError(422, '已达到本机 5 个同步组上限');
      const id = Math.random().toString(36).slice(2, 10).padEnd(8, '0');
      groups.push({ id, name: name.trim(), enabled: true });
      roots.set(id, rootPath || `D:\\Sync\\${name.trim()}`);
      devicesByGroup.set(id, []);
      conflictsByGroup.set(id, []);
      historyByGroup.set(id, []);
      rulesByGroup.set(id, []);
      return id;
    },
    async joinGroup(groupId, name, rootPath) {
      ensureAuthed();
      const id = groupId.trim().toLowerCase();
      if (!/^[a-z0-9]{8}$/.test(id)) throw apiError(400, '同步组 ID 必须为 8 位小写字母或数字');
      if (groups.some((g) => g.id === id)) throw apiError(409, '该同步组已存在');
      if (groups.length >= 5) throw apiError(422, '已达到本机 5 个同步组上限');
      groups.push({ id, name: name.trim(), enabled: true });
      roots.set(id, rootPath || `D:\\Sync\\${id}`);
      devicesByGroup.set(id, []);
      conflictsByGroup.set(id, []);
      historyByGroup.set(id, []);
      rulesByGroup.set(id, []);
      return id;
    },
    async renameGroup(groupId, newName) {
      ensureAuthed();
      const g = findGroup(groupId);
      g.name = newName.trim();
      return g.name;
    },
    async setGroupEnabled(groupId, enabled) {
      ensureAuthed();
      const g = findGroup(groupId);
      g.enabled = Boolean(enabled);
      return { group: groupId, enabled: g.enabled, appliesOnRestart: false };
    },
    async deleteGroup(groupId) {
      ensureAuthed();
      const idx = groups.findIndex((g) => g.id === groupId);
      if (idx === -1) throw apiError(404, '未找到该同步组');
      groups.splice(idx, 1);
      devicesByGroup.delete(groupId);
      conflictsByGroup.delete(groupId);
      historyByGroup.delete(groupId);
      rulesByGroup.delete(groupId);
    },
    async nodeStatus() {
      ensureAuthed();
      return {
        nodeId: 'demo-node-windows-01',
        deviceId: 'desk-demo-2026',
        displayName: 'ItemSync 演示主机（Windows）',
        fingerprint: 'a94e0c8b3d082f6a52855a189d352c171b1e343a3d686c6cf1ede4e8e1d4fbf9',
        port: 47800,
        running: true,
        groupCount: groups.length,
        enabledGroupCount: groups.filter((g) => g.enabled).length,
      };
    },
    async groupStatus(groupId) {
      ensureAuthed();
      const g = findGroup(groupId);
      if (!g.enabled) {
        return { running: false, group: g.id, name: g.name, root: roots.get(g.id) || '' };
      }
      const devs = devicesByGroup.get(groupId) || [];
      const onlineCount = devs.filter((d) => d.presence === 'ONLINE').length;
      const trustedCount = devs.filter((d) => d.locallyTrusted).length;
      return {
        running: true,
        group: g.id,
        name: g.name,
        nodeId: 'demo-node-windows-01',
        fingerprint: 'a94e0c8b3d082f6a52855a189d352c171b1e343a3d686c6cf1ede4e8e1d4fbf9',
        port: 47800,
        root: roots.get(g.id) || '',
        openConflicts: (conflictsByGroup.get(groupId) || []).length,
        trustWarning: onlineCount > 0 && trustedCount === 0,
        lastError: null,
        lastRun: lastRunByGroup.get(groupId) || null,
      };
    },
    async listDevices(groupId) {
      ensureAuthed();
      findGroup(groupId);
      return {
        group: groupId,
        devices: (devicesByGroup.get(groupId) || []).map((d) => ({ ...d })),
      };
    },
    async setDeviceTrust(groupId, deviceId, trusted) {
      ensureAuthed();
      findGroup(groupId);
      const list = devicesByGroup.get(groupId) || [];
      const target = list.find((d) => d.id === deviceId);
      if (!target) throw apiError(404, '未找到该设备');
      target.locallyTrusted = Boolean(trusted);
      return { group: groupId, devices: list.map((d) => ({ ...d })) };
    },
    async syncGroup(groupId) {
      ensureAuthed();
      const g = findGroup(groupId);
      if (!g.enabled) throw apiError(409, '同步组已停用');
      const trustedOnline = (devicesByGroup.get(groupId) || []).filter(
        (d) => d.presence === 'ONLINE' && d.locallyTrusted,
      );
      if (trustedOnline.length === 0) return [];
      const result = { pulled: 2, deleted: 0, conflicts: 0, pendingPush: 1 };
      lastRunByGroup.set(groupId, { ...result, at: new Date().toISOString() });
      return [result];
    },
    async syncAll() {
      ensureAuthed();
      const runs = [];
      for (const g of groups) {
        if (!g.enabled) continue;
        const r = await this.syncGroup(g.id);
        runs.push(...r);
      }
      return runs;
    },
    async listConflicts(groupId) {
      ensureAuthed();
      findGroup(groupId);
      return {
        group: groupId,
        conflicts: (conflictsByGroup.get(groupId) || []).map((c) => ({ ...c })),
      };
    },
    async resolveConflict(groupId, conflictId) {
      ensureAuthed();
      findGroup(groupId);
      const next = (conflictsByGroup.get(groupId) || []).filter((c) => c.id !== conflictId);
      conflictsByGroup.set(groupId, next);
      return { group: groupId, conflicts: next.map((c) => ({ ...c })) };
    },
    async listHistory(groupId) {
      ensureAuthed();
      findGroup(groupId);
      return {
        group: groupId,
        items: (historyByGroup.get(groupId) || []).map((i) => ({ ...i })),
      };
    },
    async listVersions(groupId, itemId) {
      ensureAuthed();
      findGroup(groupId);
      return {
        group: groupId,
        versions: (versionsByItem.get(itemId) || []).map((v) => ({ ...v })),
      };
    },
    async restoreVersion(groupId, itemId, versionId) {
      ensureAuthed();
      findGroup(groupId);
      const list = versionsByItem.get(itemId) || [];
      const source = list.find((v) => v.id === versionId);
      if (!source) throw apiError(404, '未找到指定历史版本');
      const nowIso = new Date().toISOString();
      list.unshift({
        id: `ver-${++seq}`,
        size: source.size,
        mtime: nowIso,
        createdAt: nowIso,
      });
      return { group: groupId, versions: list.map((v) => ({ ...v })) };
    },
    async listRules(groupId) {
      ensureAuthed();
      findGroup(groupId);
      return {
        group: groupId,
        rules: (rulesByGroup.get(groupId) || []).map((r) => ({ ...r })),
      };
    },
    async addRule(groupId, config) {
      ensureAuthed();
      findGroup(groupId);
      const list = rulesByGroup.get(groupId) || [];
      const readable =
        config.type === 'directory'
          ? '目录内容变化时自动同步'
          : `每周 ${(config.days || []).join(', ')} ${config.time} (${config.zone})`;
      list.push({
        id: `rule-${++seq}`,
        enabled: true,
        kind: config.type,
        config,
        readable,
      });
      rulesByGroup.set(groupId, list);
      return { group: groupId, rules: list.map((r) => ({ ...r })) };
    },
    async setRuleEnabled(groupId, ruleId, enabled) {
      ensureAuthed();
      findGroup(groupId);
      const list = rulesByGroup.get(groupId) || [];
      const target = list.find((r) => r.id === ruleId);
      if (!target) throw apiError(404, '未找到同步规则');
      target.enabled = Boolean(enabled);
      return { group: groupId, rules: list.map((r) => ({ ...r })) };
    },
    async deleteRule(groupId, ruleId) {
      ensureAuthed();
      findGroup(groupId);
      const next = (rulesByGroup.get(groupId) || []).filter((r) => r.id !== ruleId);
      rulesByGroup.set(groupId, next);
      return { group: groupId, rules: next.map((r) => ({ ...r })) };
    },
    async dataDir() {
      ensureAuthed();
      return { path: 'C:\\Users\\Demo\\AppData\\Roaming\\ItemSync\\itemsync_v2' };
    },
  };
}
