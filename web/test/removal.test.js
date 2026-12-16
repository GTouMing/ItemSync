import test from 'node:test';
import assert from 'node:assert/strict';
import { deleteGroup, deletePath, removalControl } from '../src/removal.js';

const reply = (status, body = '') => () => Promise.resolve(new Response(status === 204 ? null : body, { status }));

test('delete route posts empty body and maps status codes', async () => {
  const calls = [];
  await deleteGroup((path, body) => {
    calls.push([path, body]);
    return Promise.resolve(new Response(null, { status: 204 }));
  }, 'work2026');
  assert.deepEqual(calls, [['/groups/work2026/delete', '']]);
  assert.equal(deletePath('work2026'), '/groups/work2026/delete');

  for (const [status, code] of [[401, 'locked'], [404, 'notFound'], [409, 'conflict'],
    [400, 'rejected'], [415, 'rejected'], [500, 'unavailable'], [200, 'unavailable']]) {
    await assert.rejects(deleteGroup(reply(status, '{}'), 'work2026'), { code });
  }
});

test('asking only opens confirmation and cancelling sends nothing', async () => {
  const calls = [];
  const control = removalControl({ remove: async id => { calls.push(id); } });

  assert.deepEqual(control.ask('work2026'), { outcome: 'asking' });
  assert.equal(control.asking.value, true);
  assert.equal(control.state.value, 'idle');
  assert.deepEqual(calls, []);

  assert.deepEqual(control.cancel(), { outcome: 'dismissed' });
  assert.equal(control.asking.value, false);
  assert.equal(control.group.value, null);
  assert.deepEqual(calls, []);
});

test('confirm deletes group and reports conflict, notFound, or locked cleanly', async () => {
  const calls = [];
  const control = removalControl({ remove: async id => { calls.push(id); } });
  control.ask('work2026');
  assert.deepEqual(await control.confirm(), { outcome: 'deleted' });
  assert.equal(control.state.value, 'deleted');
  assert.deepEqual(calls, ['work2026']);

  let locked = 0;
  const conflictControl = removalControl({
    remove: async () => { throw Object.assign(new Error(), { code: 'conflict' }); },
    onExpired: () => { ++locked; }
  });
  conflictControl.ask('work2026');
  assert.deepEqual(await conflictControl.confirm(), { outcome: 'conflict' });
  assert.equal(conflictControl.state.value, 'refused');
  assert.match(conflictControl.error.value, /同步中/);

  const lockedControl = removalControl({
    remove: async () => { throw Object.assign(new Error(), { code: 'locked' }); },
    onExpired: () => { ++locked; }
  });
  lockedControl.ask('work2026');
  assert.deepEqual(await lockedControl.confirm(), { outcome: 'locked' });
  assert.equal(locked, 1);
});
