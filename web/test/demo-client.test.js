/**
 * 管理接口客户端单元测试。
 *
 * 覆盖两条纵向路径：
 * 1. demo 客户端通过注入的 fetch 访问 mock API，验证解锁、同步组/设备/冲突/历史/规则全流程，
 *    并断言所有操作确实发出了 `/api/*` 的 POST JSON 请求与会话令牌头。
 * 2. live 客户端按照 Dart ManagementHttpServer 契约发送 text/plain 请求体并携带会话令牌。
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { createDemoClient, createLiveClient } from '../src/api/managementClient.ts';
import { createMockApi } from '../mock/mockApi.ts';

/**
 * 创建可记录请求的 fetch 桩：把每次请求转交内存 mock API，不启动真实网络端口。
 * 记录 url、method、headers、body、响应状态与响应 Content-Type，供断言网络交互细节。
 */
function createMockFetch() {
  const api = createMockApi();
  const calls = [];
  const fetchImpl = async (url, init = {}) => {
    const method = init.method ?? 'GET';
    const response = await api(
      new Request(new URL(url, 'http://localhost'), {
        method,
        headers: init.headers,
        body: init.body,
      })
    );
    calls.push({
      url,
      method,
      headers: init.headers,
      body: init.body,
      status: response.status,
      contentType: response.headers.get('content-type'),
    });
    return response;
  };
  return { fetchImpl, calls };
}

test('demo client sends real fetch requests to mock API and supports full management flow', async () => {
  const { fetchImpl, calls } = createMockFetch();
  const client = createDemoClient(fetchImpl);
  assert.equal(client.mode, 'demo');
  assert.equal(await client.checkState(), 'locked');

  // 密码错误返回 401，且不会建立会话。
  await assert.rejects(
    () => client.unlock('wrong-pass'),
    (err) => err.status === 401
  );
  await client.unlock('itemsync');
  assert.equal(client.isAuthenticated, true);

  const groups = await client.listGroups();
  assert.equal(groups.length, 3);
  const rootChanged = await client.changeGroupRoot('work2026', 'D:\\Sync\\RenamedRoot');
  assert.equal(rootChanged.root, 'D:\\Sync\\RenamedRoot');
  assert.equal((await client.groupStatus('work2026')).root, 'D:\\Sync\\RenamedRoot');

  const devicesBefore = await client.listDevices('work2026');
  assert.equal(devicesBefore.devices.length, 3);
  const toggled = await client.setDeviceTrust('work2026', 'lap-0765', true);
  assert.equal(toggled.devices.find((d) => d.id === 'lap-0765').locallyTrusted, true);

  const runs = await client.syncGroup('work2026');
  assert.equal(runs.length, 1);
  assert.equal(runs[0].pulled, 2);

  const conflictsBefore = await client.listConflicts('work2026');
  assert.equal(conflictsBefore.conflicts.length, 2);
  const conflictsAfter = await client.resolveConflict('work2026', 'conf-0001', 'keep-local');
  assert.equal(conflictsAfter.conflicts.length, 1);

  const history = await client.listHistory('work2026');
  assert.ok(history.items.length >= 1);
  const versionsBefore = await client.listVersions('work2026', 'item-01');
  const versionsAfter = await client.restoreVersion('work2026', 'item-01', 'ver-101');
  assert.equal(versionsAfter.versions.length, versionsBefore.versions.length + 1);

  const rulesAfterAdd = await client.addRule('work2026', { type: 'directory' });
  const newRule = rulesAfterAdd.rules.at(-1);
  assert.equal(newRule.kind, 'directory');
  const rulesAfterDelete = await client.deleteRule('work2026', newRule.id);
  assert.equal(rulesAfterDelete.rules.length, rulesAfterAdd.rules.length - 1);

  const createdId = await client.createGroup('答辩新组', 'D:\\Sync\\Defense');
  assert.match(createdId, /^[a-z0-9]{8}$/);
  await client.deleteGroup(createdId);

  await client.release();
  assert.equal(client.isAuthenticated, false);

  // 所有业务操作都必须真正走网络请求，而不是浏览器内存调用。
  assert.ok(calls.length >= 15);
  assert.ok(calls.every((call) => call.url.startsWith('/api/')));
  assert.ok(calls.every((call) => call.method === 'POST'));
  assert.equal(calls[0].url, '/api/state');

  const unlockCall = calls.filter((call) => call.url === '/api/unlock').at(-1);
  assert.equal(unlockCall.headers['Content-Type'], 'application/json; charset=utf-8');
  assert.deepEqual(JSON.parse(unlockCall.body), { password: 'itemsync' });
  assert.equal(unlockCall.contentType, 'application/json; charset=utf-8');

  const listGroupsCall = calls.find((call) => call.url === '/api/groups');
  assert.equal(listGroupsCall.headers['X-ItemSync-Session'], 'demo-token');
  assert.equal(listGroupsCall.contentType, 'application/json; charset=utf-8');
  assert.equal(listGroupsCall.body, undefined);
});

test('live client sends POST requests with text/plain;charset=UTF-8 and X-ItemSync-Session header', async () => {
  const calls = [];
  const fakeFetch = async (url, init) => {
    calls.push({ url, method: init.method, headers: init.headers, body: init.body });
    if (url === '/state') return new Response('locked', { status: 200 });
    if (url === '/unlock') return new Response('tok-xyz', { status: 200 });
    if (url === '/groups') {
      return new Response(JSON.stringify([{ id: 'abcd1234', name: '演示组', enabled: true }]), {
        status: 200,
      });
    }
    if (url === '/groups/create') return new Response('dir12345', { status: 200 });
    if (url === '/groups/join/work2026') return new Response('work2026', { status: 200 });
    return new Response(null, { status: 204 });
  };

  const client = createLiveClient(fakeFetch);
  assert.equal(await client.checkState(), 'locked');
  await client.unlock('my-pass');
  const groups = await client.listGroups();
  assert.equal(groups.length, 1);

  await client.createGroup('直传组', 'D:\\Sync\\Direct');
  await client.joinGroup('work2026', '加入组', 'D:\\Sync\\Join');
  await client.release();

  assert.equal(calls[1].headers['Content-Type'], 'text/plain;charset=UTF-8');
  assert.equal(calls[2].headers['X-ItemSync-Session'], 'tok-xyz');
  assert.equal(calls[3].url, '/groups/create');
  assert.deepEqual(JSON.parse(calls[3].body), { name: '直传组', rootPath: 'D:\\Sync\\Direct' });
  assert.equal(calls[4].url, '/groups/join/work2026');
  assert.deepEqual(JSON.parse(calls[4].body), { name: '加入组', rootPath: 'D:\\Sync\\Join' });
  assert.equal(calls[5].url, '/release');
});
