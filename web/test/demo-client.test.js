import test from 'node:test';
import assert from 'node:assert/strict';
import { createDemoClient, createLiveClient } from '../src/api/managementClient.js';

test('demo client supports unlock, group CRUD, trust toggle, sync, conflict resolve, history restore, and rules', async () => {
  const client = createDemoClient();
  assert.equal(await client.checkState(), 'locked');

  await assert.rejects(() => client.unlock('wrong-pass'), (err) => err.status === 401);
  await client.unlock('itemsync');
  assert.equal(client.isAuthenticated, true);

  const groups = await client.listGroups();
  assert.equal(groups.length, 3);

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
});

test('live client sends POST requests with text/plain;charset=UTF-8 and X-ItemSync-Session header', async () => {
  const calls = [];
  const fakeFetch = async (url, init) => {
    calls.push({ url, method: init.method, headers: init.headers, body: init.body });
    if (url === '/state') return new Response('locked', { status: 200 });
    if (url === '/unlock') return new Response('tok-xyz', { status: 200 });
    if (url === '/groups') return new Response(JSON.stringify([{ id: 'abcd1234', name: '演示组', enabled: true }]), { status: 200 });
    return new Response('', { status: 204 });
  };

  const client = createLiveClient(fakeFetch);
  assert.equal(await client.checkState(), 'locked');
  await client.unlock('my-pass');
  const groups = await client.listGroups();
  assert.equal(groups.length, 1);
  await client.release();

  assert.equal(calls[1].headers['Content-Type'], 'text/plain;charset=UTF-8');
  assert.equal(calls[2].headers['X-ItemSync-Session'], 'tok-xyz');
  assert.equal(calls[3].url, '/release');
});
