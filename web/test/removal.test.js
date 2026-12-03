import test from 'node:test';
import assert from 'node:assert/strict';
import { deleteGroup, deletePath, removalControl, removalPath, writeRemoval } from '../src/removal.js';

const reply = (status, body) => () => Promise.resolve(new Response(status === 204 ? null : body, { status }));
const json = (payload, status = 200) => new Response(JSON.stringify(payload), { status });

test('both deletion routes take a text body and post it verbatim', async () => {
  const calls = [];
  const api = (path, body) => {
    calls.push([path, body]);
    return Promise.resolve(path.endsWith('/removal') ? json({ state: 'READY' }) : new Response(null, { status: 204 }));
  };
  assert.equal(await writeRemoval(api, 'work2026', 'request'), 'READY');
  assert.equal(await writeRemoval(api, 'work2026', 'cancel'), 'READY');
  await deleteGroup(api, 'work2026');
  assert.deepEqual(calls, [['/groups/work2026/removal', 'request'], ['/groups/work2026/removal', 'cancel'],
    ['/groups/work2026/delete', '']]);
  assert.equal(typeof calls[0][1], 'string');
  assert.equal(removalPath('work2026'), '/groups/work2026/removal');
  assert.equal(deletePath('work2026'), '/groups/work2026/delete');
});

test('an unreadable removal state is not guessed at', async () => {
  for (const body of ['{}', '{"state":"READY"}'.replace('READY', 'ready'), 'not json', '{"state":"DONE"}'])
    await assert.rejects(writeRemoval(reply(200, body), 'work2026', 'request'), { code: 'unavailable' });
  // Every documented state is accepted.
  for (const state of ['NONE', 'WAITING', 'READY', 'SYNC_FAILED'])
    assert.equal(await writeRemoval(reply(200, JSON.stringify({ state })), 'work2026', 'request'), state);
});

test('the deletion routes map every failure status to an outcome the page acts on', async () => {
  for (const [status, code] of [[401, 'locked'], [404, 'notFound'], [400, 'rejected'], [415, 'rejected'], [500, 'unavailable']])
    await assert.rejects(writeRemoval(reply(status, '{}'), 'work2026', 'request'), { code });
  for (const [status, code] of [[401, 'locked'], [404, 'notFound'], [409, 'conflict'], [400, 'rejected'],
    [415, 'rejected'], [500, 'unavailable'], [200, 'unavailable']])
    await assert.rejects(deleteGroup(reply(status, '{}'), 'work2026'), { code });
  // Only 204 counts as deleted.
  await deleteGroup(reply(204, ''), 'work2026');
});

test('asking is a question only: nothing is sent and dismissing freezes nothing', async () => {
  const calls = [];
  const control = removalControl({
    removal: async (group, action) => { calls.push([group, action]); return 'READY'; },
    remove: async group => { calls.push([group, 'delete']); }
  });
  // The question opens without touching the server, so the group keeps syncing.
  assert.deepEqual(control.ask('work2026'), { outcome: 'asking' });
  assert.equal(control.asking.value, true);
  assert.equal(control.state.value, 'idle');
  assert.deepEqual(calls, []);

  // Answering "cancel" must leave the group untouched.
  assert.deepEqual(await control.cancel(), { outcome: 'dismissed' });
  assert.deepEqual(calls, []);
  assert.equal(control.asking.value, false);
  assert.equal(control.state.value, 'idle');
  assert.equal(control.group.value, null);

  // Only a confirmed question freezes the group.
  control.ask('work2026');
  assert.deepEqual(await control.begin('work2026'), { outcome: 'ready' });
  assert.deepEqual(calls, [['work2026', 'request']]);
  assert.equal(control.asking.value, false);
});

test('a READY decision can still be cancelled, so the group never stays frozen', async () => {
  const calls = [];
  const control = removalControl({
    removal: async (group, action) => { calls.push([group, action]); return action === 'cancel' ? 'NONE' : 'READY'; },
    remove: async () => { calls.push(['delete']); }
  });
  await control.begin('work2026');
  assert.equal(control.state.value, 'ready');
  // Without this the only way out of READY was the server's timeout.
  assert.deepEqual(await control.cancel(), { outcome: 'cancelled' });
  assert.equal(control.state.value, 'idle');
  assert.deepEqual(calls, [['work2026', 'request'], ['work2026', 'cancel']]);
});

test('READY allows the delete, WAITING polls until READY, and nothing else deletes', async () => {
  const replies = ['WAITING', 'WAITING', 'READY'];
  const calls = [];
  const control = removalControl({
    removal: async (group, action) => { calls.push([group, action]); return replies.shift(); },
    remove: async group => { calls.push([group, 'delete']); },
    wait: async () => {}
  });
  assert.deepEqual(await control.begin('work2026'), { outcome: 'waiting' });
  assert.equal(control.state.value, 'waiting');
  // The poll is idempotent: the same "request" body until the server says READY.
  await new Promise(done => setTimeout(done, 5));
  assert.equal(control.state.value, 'ready');
  assert.deepEqual(await control.confirm(), { outcome: 'deleted' });
  assert.equal(control.state.value, 'deleted');
  assert.deepEqual(calls, [['work2026', 'request'], ['work2026', 'request'], ['work2026', 'request'],
    ['work2026', 'delete']]);
});

test('a failed last run never deletes and offers the cancel', async () => {
  const calls = [];
  const control = removalControl({
    removal: async (group, action) => { calls.push(action); return 'SYNC_FAILED'; },
    remove: async () => { calls.push('delete'); },
    wait: async () => {}
  });
  assert.deepEqual(await control.begin('work2026'), { outcome: 'failed' });
  assert.equal(control.state.value, 'failed');
  // Confirm is refused outright, so no delete POST can be emitted from this state.
  assert.deepEqual(await control.confirm(), { outcome: 'ignored' });
  assert.deepEqual(calls, ['request']);
});

test('confirming from a state that is not READY does nothing', async () => {
  const calls = [];
  const control = removalControl({
    removal: async () => 'WAITING',
    remove: async () => { calls.push('delete'); },
    wait: () => new Promise(() => {})
  });
  await control.begin('work2026');
  assert.deepEqual(await control.confirm(), { outcome: 'ignored' });
  assert.deepEqual(calls, []);
  control.reset();
});

test('a 409 from the delete route re-polls and retries once', async () => {
  const calls = [];
  let deletes = 0;
  const control = removalControl({
    removal: async (group, action) => { calls.push(action); return 'READY'; },
    remove: async () => {
      calls.push('delete');
      if (++deletes === 1) throw Object.assign(new Error(), { code: 'conflict' });
    },
    wait: async () => {}
  });
  await control.begin('work2026');
  assert.deepEqual(await control.confirm(), { outcome: 'deleted' });
  // request → delete (409) → request again → delete (204)
  assert.deepEqual(calls, ['request', 'delete', 'request', 'delete']);
  assert.equal(control.state.value, 'deleted');
});

test('a second 409 is reported instead of retrying forever', async () => {
  const calls = [];
  const control = removalControl({
    removal: async () => 'READY',
    remove: async () => { calls.push('delete'); throw Object.assign(new Error(), { code: 'conflict' }); },
    wait: async () => {}
  });
  await control.begin('work2026');
  assert.deepEqual(await control.confirm(), { outcome: 'conflict' });
  assert.equal(calls.length, 2);
  assert.equal(control.state.value, 'ready');
  assert.match(control.error.value, /未删除该组/);
});

test('a 409 whose re-poll says WAITING goes back to waiting instead of deleting', async () => {
  const calls = [];
  const replies = ['READY', 'WAITING', 'READY'];
  const control = removalControl({
    removal: async (group, action) => { calls.push(action); return replies.shift(); },
    remove: async () => { calls.push('delete'); throw Object.assign(new Error(), { code: 'conflict' }); },
    wait: async () => {}
  });
  await control.begin('work2026');
  assert.deepEqual(await control.confirm(), { outcome: 'waiting' });
  assert.equal(control.state.value, 'waiting');
  control.reset();
});

test('cancelling a removal the server drops returns to idle', async () => {
  const control = removalControl({
    removal: async (group, action) => action === 'cancel' ? 'NONE' : 'WAITING',
    remove: async () => {},
    wait: () => new Promise(() => {})
  });
  await control.begin('work2026');
  assert.deepEqual(await control.cancel(), { outcome: 'cancelled' });
  assert.equal(control.state.value, 'idle');
  assert.equal(control.group.value, null);
  control.reset();
});

test('a cancel the server does not honour is not reported as cancelled', async () => {
  const control = removalControl({
    removal: async (group, action) => action === 'cancel' ? 'WAITING' : 'WAITING',
    remove: async () => {},
    wait: () => new Promise(() => {})
  });
  await control.begin('work2026');
  assert.deepEqual(await control.cancel(), { outcome: 'pending' });
  assert.equal(control.state.value, 'waiting');
  assert.match(control.note.value, /未取消/);
  control.reset();
});

test('a locked page during the removal is reported once and stops the poll', async () => {
  let expires = 0;
  const control = removalControl({
    removal: async () => { throw Object.assign(new Error(), { code: 'locked' }); },
    remove: async () => {},
    wait: async () => {},
    onExpired: () => { ++expires; }
  });
  assert.deepEqual(await control.begin('work2026'), { outcome: 'locked' });
  assert.equal(expires, 1);
});

test('NONE in answer to a request never reaches the delete confirmation', async () => {
  const calls = [];
  const control = removalControl({
    removal: async () => 'NONE',
    remove: async () => { calls.push('delete'); },
    wait: async () => {}
  });
  assert.deepEqual(await control.begin('work2026'), { outcome: 'lapsed' });
  assert.equal(control.state.value, 'lapsed');
  assert.match(control.error.value, /没有保留这次删除请求/);
  assert.deepEqual(await control.confirm(), { outcome: 'ignored' });
  assert.deepEqual(calls, []);
});

test('a temporary poll failure keeps asking instead of claiming a state', async () => {
  let attempts = 0;
  const control = removalControl({
    removal: async () => {
      ++attempts;
      if (attempts === 2) throw Object.assign(new Error(), { code: 'unavailable' });
      return attempts >= 3 ? 'READY' : 'WAITING';
    },
    remove: async () => {},
    wait: async () => {}
  });
  await control.begin('work2026');
  await new Promise(done => setTimeout(done, 10));
  assert.equal(control.state.value, 'ready');
  assert.equal(control.note.value, null);
  control.reset();
});

test('leaving the surface cancels a removal the server still holds', async () => {
  const calls = [];
  const control = removalControl({
    removal: async (group, action) => { calls.push([group, action]); return action === 'cancel' ? 'NONE' : 'WAITING'; },
    remove: async () => {},
    wait: () => new Promise(() => {})
  });
  await control.begin('work2026');
  control.abandon();
  assert.equal(control.state.value, 'idle');
  await new Promise(done => setTimeout(done, 5));
  // The group would otherwise stay frozen with no control left to finish the removal.
  assert.deepEqual(calls, [['work2026', 'request'], ['work2026', 'cancel']]);
});

test('an unconfirmed delete is never reported as deleted', async () => {
  const control = removalControl({
    removal: async () => 'READY',
    remove: async () => { throw Object.assign(new Error(), { code: 'unavailable' }); },
    wait: async () => {}
  });
  await control.begin('work2026');
  assert.deepEqual(await control.confirm(), { outcome: 'unconfirmed' });
  assert.notEqual(control.state.value, 'deleted');
  assert.match(control.error.value, /未能确认删除结果/);
});
