import test from 'node:test';
import assert from 'node:assert/strict';
import { devicePage, deviceRows, trustPath, writeTrust } from '../src/devices.js';
import { trustControl, trustSummary } from '../src/trust.js';

const row = (id, local, remote, online = true) => ({ id, name: id, online, local, remote });

test('a confirmed trust change replaces the device list with the list the server returned', async () => {
  const before = [row('desk-0184', true, '已信任'), row('mob-0342', false, '未信任')];
  const after = [row('desk-0184', true, '已信任'), row('mob-0342', true, '已信任')];
  const writes = [];
  let clock = 0;
  const page = devicePage(async () => before, () => (clock += 10), () => {}, async (group, id, trusted) => {
    writes.push([group, id, trusted]);
    return after;
  });
  await page.select('work2026');
  assert.deepEqual(await page.setTrust('mob-0342', true), { outcome: 'saved' });
  assert.deepEqual(writes, [['work2026', 'mob-0342', true]]);
  // The whole list is replaced, so the peer's own trust refreshes as well.
  assert.deepEqual(page.state, { group: 'work2026', rows: after, phase: 'ready', updated: 20 });
  assert.equal(page.writing, null);
});

test('a refused trust change keeps the last successful result and the checkbox goes back', async () => {
  let available = true;
  const page = devicePage(async () => [row('desk-0184', true, '已信任'), row('mob-0342', false, '未信任')],
    () => 7, () => {}, async () => {
      if (!available) throw Object.assign(new Error('refused'), { code: 'unavailable' });
      return [row('desk-0184', true, '已信任'), row('mob-0342', true, '未信任')];
    });
  await page.select('work2026');
  const saved = page.state;
  const control = trustControl(page);
  const mobile = saved.rows[1];

  available = false;
  const checkbox = { checked: true };
  await control.toggle(mobile, { target: checkbox });
  // The rows never changed, so the page still shows the old trust state...
  assert.deepEqual(page.state, saved);
  assert.equal(page.state.updated, 7);
  // ...and the control is put back instead of claiming a save that did not happen.
  assert.equal(checkbox.checked, false);
  assert.equal(control.busy.value, null);
  assert.match(control.error.value.text, /未能保存「mob-0342」的本机信任状态/);
  assert.match(control.error.value.text, /请刷新设备列表确认实际结果/);
});

test('a confirmed trust change leaves the checkbox matching the server, not the request', async () => {
  // The server answers a request to trust with a list where local trust is still off,
  // so the control must follow the answer instead of keeping what was clicked.
  const page = devicePage(async () => [row('desk-0184', false, '未知')], () => 1, () => {},
    async () => [row('desk-0184', false, '未知')]);
  await page.select('work2026');
  const control = trustControl(page);
  const checkbox = { checked: true };
  await control.toggle(page.state.rows[0], { target: checkbox });
  assert.equal(page.state.rows[0].local, false);
  assert.equal(checkbox.checked, false);
  assert.equal(control.error.value, null);
});

test('an offline device can still be trusted, and the change survives a failed refresh', async () => {
  let available = true;
  const offline = [row('lap-0765', false, '未知', false)];
  const trusted = [row('lap-0765', true, '未知', false)];
  const page = devicePage(async () => {
    if (!available) throw Object.assign(new Error(), { code: 'unavailable' });
    return offline;
  }, () => 33, () => {}, async () => trusted);
  await page.select('work2026');
  assert.equal(page.state.rows[0].online, false);
  // Nothing in the write path looks at `online`: an offline peer only stops refreshing remoteTrust.
  assert.deepEqual(await page.setTrust('lap-0765', true), { outcome: 'saved' });
  assert.deepEqual(page.state.rows, trusted);
  // A later refresh that fails must not undo the confirmed trust change.
  available = false;
  await page.select('work2026');
  assert.equal(page.state.phase, 'stale');
  assert.deepEqual(page.state.rows, trusted);
  assert.equal(page.state.updated, 33);
});

test('only one trust write runs at a time', async () => {
  const slow = Promise.withResolvers();
  const page = devicePage(async () => [row('desk-0184', true, '已信任'), row('mob-0342', false, '未信任')],
    () => 5, () => {}, () => slow.promise);
  await page.select('work2026');
  const first = page.setTrust('desk-0184', false);
  // The second toggle is refused rather than queued behind the first one.
  assert.deepEqual(await page.setTrust('mob-0342', true), { outcome: 'busy' });
  assert.equal(page.writing, 'desk-0184');
  slow.resolve([row('desk-0184', false, '已信任'), row('mob-0342', false, '未信任')]);
  assert.deepEqual(await first, { outcome: 'saved' });
  assert.equal(page.writing, null);
});

test('a trust write reports a locked page, an unknown device, and a deleted group separately', async () => {
  const cases = [['locked', { code: 'locked' }], ['notFound', { code: 'notFound' }], ['deleted', { code: 'deleted' }]];
  for (const [outcome, thrown] of cases) {
    const page = devicePage(async () => [row('desk-0184', true, '已信任')], () => 9, () => {},
      async () => { throw Object.assign(new Error(), thrown); });
    await page.select('work2026');
    assert.deepEqual(await page.setTrust('desk-0184', false), { outcome });
    assert.equal(page.writing, null);
    if (outcome === 'deleted') assert.deepEqual(page.state, { group: 'work2026', rows: [], phase: 'deleted', updated: null });
    else assert.deepEqual(page.state.rows, [row('desk-0184', true, '已信任')]);
  }
});

test('an unknown device is never written', async () => {
  const writes = [];
  const page = devicePage(async () => [row('desk-0184', true, '已信任')], () => 9, () => {},
    async (...args) => { writes.push(args); return []; });
  await page.select('work2026');
  assert.deepEqual(await page.setTrust('gone-0000', false), { outcome: 'ignored' });
  assert.deepEqual(writes, []);
});

test('a second row cannot be toggled while one write is in flight', async () => {
  const slow = Promise.withResolvers();
  const page = devicePage(async () => [row('desk-0184', true, '已信任'), row('mob-0342', false, '未信任')],
    () => 5, () => {}, () => slow.promise);
  await page.select('work2026');
  const control = trustControl(page);
  const [first, second] = page.state.rows;
  const firstBox = { checked: false };
  const started = control.toggle(first, { target: firstBox });
  assert.equal(control.busy.value, 'desk-0184');
  assert.equal(firstBox.checked, false);
  const secondBox = { checked: true };
  await control.toggle(second, { target: secondBox });
  assert.equal(secondBox.checked, false);
  assert.match(control.error.value.text, /另一台设备的本机信任状态正在保存/);
  slow.resolve([first, second]);
  await started;
  assert.equal(control.busy.value, null);
});

test('the trust route URL-encodes the long device ID and the group ID', () => {
  assert.equal(trustPath('work2026', '0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0'),
    '/devices/work2026/0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0/trust');
  assert.equal(trustPath('work2026', 'peer/../device x'), '/devices/work2026/peer%2F..%2Fdevice%20x/trust');
});

test('the toggle posts "true"/"false" as text to the device trust route and reads rows back', async () => {
  const calls = [];
  const api = (path, body) => {
    calls.push([path, body]);
    return Promise.resolve(new Response(JSON.stringify({ group: 'work2026', devices: [
      { id: 'a-1', name: 'A', presence: 'OFFLINE', locallyTrusted: true, remoteTrust: 'UNKNOWN' }
    ] }), { status: 200, headers: { 'Content-Type': 'application/json' } }));
  };
  const rows = await writeTrust(api, 'work2026', 'a-1', true);
  assert.deepEqual(calls, [['/devices/work2026/a-1/trust', 'true']]);
  assert.deepEqual(rows, [{ id: 'a-1', name: 'A', presence: 'OFFLINE', online: false,
    locallyTrusted: true, remoteTrust: 'UNKNOWN', local: true, remote: '未知' }]);
  assert.equal(typeof calls[0][1], 'string');
});

test('the trust route failures map to the outcomes the page acts on', async () => {
  const throwing = (status, body = '{}') => writeTrust(() => Promise.resolve(new Response(body, { status })),
    'work2026', 'a-1', false);
  await assert.rejects(throwing(401), { code: 'locked' });
  await assert.rejects(throwing(404), { code: 'notFound' });
  await assert.rejects(throwing(415), { code: 'unavailable' });
  await assert.rejects(throwing(400), { code: 'unavailable' });
  await assert.rejects(throwing(500), { code: 'unavailable' });
  // A 200 whose list belongs to another group is treated as malformed, not as this group's rows.
  await assert.rejects(throwing(200, JSON.stringify({ group: 'other001', devices: [] })), { code: 'unavailable' });
  await assert.rejects(throwing(200, 'not json'), { code: 'unavailable' });
});

test('a device row with a missing trust field is unknown, never "not trusted"', () => {
  assert.deepEqual(deviceRows({ group: 'work2026', devices: [{ id: 'a-1', name: 'A', presence: 'ONLINE' }] }, 'work2026'),
    [{ id: 'a-1', name: 'A', presence: 'ONLINE', online: true, local: false, remote: '未知' }]);
});

test('the trust summary never claims more than the two directions support', () => {
  assert.equal(trustSummary(row('a', true, '已信任')), '双方已信任');
  assert.equal(trustSummary(row('a', true, '未信任')), '本机已信任，对方未信任本机');
  assert.equal(trustSummary(row('a', true, '未知')), '本机已信任，对方状态未知');
  assert.equal(trustSummary(row('a', false, '已信任')), '本机未信任，对方已信任本机');
  assert.equal(trustSummary(row('a', false, '未信任')), '双方均未信任');
  assert.equal(trustSummary(row('a', false, '未知')), '本机未信任，对方状态未知');
  // A disabled group reports no peer reading at all, so it stays unknown.
  assert.equal(trustSummary(row('a', false, '已信任'), false), '本机未信任，对方状态未知');
  for (const local of [true, false]) for (const remote of ['已信任', '未信任', '未知'])
    assert.doesNotMatch(trustSummary(row('a', local, remote)), /可同步/);
});
