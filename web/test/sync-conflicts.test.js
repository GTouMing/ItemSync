import test from 'node:test';
import assert from 'node:assert/strict';
import {
  runSync,
  syncAllPath,
  syncCounters,
  syncControl,
  syncPath,
  syncSummary,
} from '../src/sync.ts';
import {
  conflictControl,
  conflictPage,
  conflictRows,
  conflictStamp,
  conflictsPath,
  readConflicts,
  resolutions,
  resolvePath,
  writeResolution,
} from '../src/conflicts.ts';

const reply = (status, body) => () => Promise.resolve(new Response(body, { status }));

test('a manual sync posts an empty text body and reads counters back', async () => {
  const calls = [];
  const api = (path, body) => {
    calls.push([path, body]);
    return Promise.resolve(
      new Response(JSON.stringify([{ pulled: 2, deleted: 1, conflicts: 0, pendingPush: 3 }]), {
        status: 200,
        headers: { 'Content-Type': 'application/json' },
      })
    );
  };
  assert.deepEqual(await runSync(api, 'work2026'), [
    { pulled: 2, deleted: 1, conflicts: 0, pendingPush: 3 },
  ]);
  assert.deepEqual(await runSync(api, null), [
    { pulled: 2, deleted: 1, conflicts: 0, pendingPush: 3 },
  ]);
  // The body must be a string so the browser posts it as text/plain;charset=UTF-8.
  assert.deepEqual(calls, [
    ['/groups/work2026/sync', ''],
    ['/sync/all', ''],
  ]);
  assert.equal(typeof calls[0][1], 'string');
  assert.equal(syncPath('work2026'), '/groups/work2026/sync');
  assert.equal(syncAllPath, '/sync/all');
});

test('the sync routes map every failure status to an outcome the page acts on', async () => {
  const cases = [
    [401, 'locked'],
    [404, 'notFound'],
    [409, 'removing'],
    [400, 'rejected'],
    [415, 'rejected'],
    [500, 'unavailable'],
  ];
  for (const [status, code] of cases)
    await assert.rejects(runSync(reply(status, '{}'), 'work2026'), { code });
  // A 200 whose body is not a counter list is malformed, not an empty sync.
  await assert.rejects(runSync(reply(200, '{}'), 'work2026'), { code: 'unavailable' });
  await assert.rejects(runSync(reply(200, 'not json'), 'work2026'), { code: 'unavailable' });
});

test('a platform that only starts the run answers 202 and is reported as accepted', async () => {
  // Android stops at "the request was taken"; it has no run result to report.
  await assert.rejects(runSync(reply(202, ''), 'work2026'), { code: 'accepted' });
  const control = syncControl({
    sync: async () => {
      throw Object.assign(new Error(), { code: 'accepted' });
    },
    now: () => 5,
  });
  const outcome = await control.run('group', 'work2026');
  assert.equal(outcome.outcome, 'done');
  assert.equal(outcome.accepted, true);
  assert.equal(control.error.value, null);
  assert.equal(control.result.value.accepted, true);
  assert.match(control.result.value.text, /已请求同步/);
  // It must never look like a completed run with zero counts.
  assert.notEqual(control.result.value.text, syncSummary([]));
});

test('a counter list is only accepted when every count is a whole number', () => {
  assert.deepEqual(syncCounters([]), []);
  assert.deepEqual(syncCounters([{ pulled: 0, deleted: 0, conflicts: 0, pendingPush: 0 }]), [
    { pulled: 0, deleted: 0, conflicts: 0, pendingPush: 0 },
  ]);
  for (const bad of [
    null,
    {},
    'x',
    [{ pulled: 1 }],
    [{ pulled: -1, deleted: 0, conflicts: 0, pendingPush: 0 }],
    [{ pulled: 1.5, deleted: 0, conflicts: 0, pendingPush: 0 }],
    [null],
  ])
    assert.throws(() => syncCounters(bad), { code: 'unavailable' });
});

test('the sync summary reports the counters and never claims a success it cannot see', () => {
  assert.equal(syncSummary([]), '没有可同步的变更');
  assert.equal(
    syncSummary([{ pulled: 0, deleted: 0, conflicts: 0, pendingPush: 0 }]),
    '没有拉取、删除、冲突或待推送的变更'
  );
  const mixed = syncSummary([
    { pulled: 2, deleted: 1, conflicts: 0, pendingPush: 3 },
    { pulled: 0, deleted: 0, conflicts: 2, pendingPush: 0 },
  ]);
  assert.equal(mixed, '拉取 2 项、删除 1 项、冲突 2 项、待推送 3 项');
  // A conflict or a pending push is not a success, so neither can read as one. The empty case
  // uses the required wording 「没有可同步的变更」, which is the only place 可同步 appears.
  assert.match(syncSummary([{ pulled: 0, deleted: 0, conflicts: 4, pendingPush: 0 }]), /冲突 4 项/);
  for (const list of [
    [{ pulled: 0, deleted: 0, conflicts: 0, pendingPush: 0 }],
    [{ pulled: 9, deleted: 0, conflicts: 0, pendingPush: 9 }],
  ]) {
    assert.doesNotMatch(syncSummary(list), /成功|完成/);
    assert.doesNotMatch(syncSummary(list), /可同步/);
  }
  assert.doesNotMatch(syncSummary([]), /成功|完成/);
});

test('only one sync runs at a time, and a group result is dropped when the group changes', async () => {
  const slow = Promise.withResolvers();
  const control = syncControl({ sync: () => slow.promise, now: () => 12 });
  const started = control.run('group', 'work2026');
  assert.equal(control.busy.value, 'group');
  // A second button may not start a parallel run.
  assert.deepEqual(await control.run('all'), { outcome: 'busy' });
  slow.resolve([{ pulled: 1, deleted: 0, conflicts: 0, pendingPush: 0 }]);
  assert.deepEqual(await started, {
    outcome: 'done',
    list: [{ pulled: 1, deleted: 0, conflicts: 0, pendingPush: 0 }],
  });
  assert.equal(control.busy.value, null);
  assert.equal(control.result.value.text, '拉取 1 项');
  assert.equal(control.result.value.at, 12);
  control.clearGroup();
  assert.equal(control.result.value, null);
});

test('an all-groups sync result survives a group change, and a group sync is ignored without one', async () => {
  const control = syncControl({
    sync: async () => [{ pulled: 0, deleted: 0, conflicts: 0, pendingPush: 1 }],
  });
  assert.deepEqual(await control.run('group', null), { outcome: 'ignored' });
  assert.equal(control.result.value, null);
  await control.run('all');
  control.clearGroup();
  // The all-groups counters belong to every group, so moving selection does not invalidate them.
  assert.equal(control.result.value.scope, 'all');
});

test('a refused sync is reported where its own button is', async () => {
  const control = syncControl({
    sync: async () => {
      throw Object.assign(new Error(), { code: 'removing' });
    },
  });
  const all = syncControl({ sync: async () => [] });
  assert.deepEqual(await control.run('group', 'work2026'), { outcome: 'failed' });
  assert.match(control.error.value.text, /删除请求正在进行/);
  assert.equal(control.result.value, null);
  control.clearGroup();
  assert.equal(control.error.value, null);
  // The other scope still works, and an empty array is the only "nothing to sync" reading.
  assert.deepEqual(await all.run('all'), { outcome: 'done', list: [] });
  assert.equal(all.result.value.text, '没有可同步的变更');
});

test('a conflict row keeps its path and detected time, and never invents either', () => {
  const rows = conflictRows(
    {
      group: 'work2026',
      conflicts: [
        {
          id: 'c1',
          path: 'a/b.txt',
          detectedAt: '2026-02-03T04:05:06Z',
          copyPath: 'a/b (冲突).txt',
          localVersion: 'v1',
          remoteVersion: 'v2',
        },
        {
          id: 'c2',
          path: 'c.txt',
          detectedAt: null,
          copyPath: null,
          localVersion: null,
          remoteVersion: 'v3',
        },
      ],
    },
    'work2026'
  );
  assert.equal(rows.length, 2);
  assert.equal(rows[0].path, 'a/b.txt');
  assert.match(rows[0].detected, /2026/);
  assert.equal(rows[1].path, 'c.txt');
  assert.equal(rows[1].detected, '时间未知');
  assert.equal(conflictStamp('nonsense'), '时间未知');
  assert.equal(conflictStamp(undefined), '时间未知');
});

test('a conflict list that is not this group’s is refused instead of shown', () => {
  assert.throws(() => conflictRows({ group: 'other001', conflicts: [] }, 'work2026'), {
    code: 'unavailable',
  });
  assert.throws(() => conflictRows({ group: 'work2026' }, 'work2026'), { code: 'unavailable' });
  assert.throws(() => conflictRows({ group: 'work2026', conflicts: [{ path: 'a' }] }, 'work2026'), {
    code: 'unavailable',
  });
  assert.throws(() => conflictRows(null, 'work2026'), { code: 'unavailable' });
});

test('reading conflicts and resolving one use the documented routes and bodies', async () => {
  const calls = [];
  const api = (path, body) => {
    calls.push([path, body]);
    const payload = path.endsWith('/resolve')
      ? {
          group: 'work2026',
          conflicts: [
            {
              id: 'c2',
              path: 'c.txt',
              detectedAt: '2026-02-03T04:05:06Z',
              copyPath: null,
              localVersion: null,
              remoteVersion: 'v3',
            },
          ],
        }
      : {
          group: 'work2026',
          conflicts: [
            {
              id: 'c1',
              path: 'a/b.txt',
              detectedAt: '2026-02-03T04:05:06Z',
              copyPath: null,
              localVersion: 'v1',
              remoteVersion: 'v2',
            },
            {
              id: 'c2',
              path: 'c.txt',
              detectedAt: '2026-02-03T04:05:06Z',
              copyPath: null,
              localVersion: null,
              remoteVersion: 'v3',
            },
          ],
        };
    return Promise.resolve(new Response(JSON.stringify(payload), { status: 200 }));
  };
  const before = await readConflicts(api, 'work2026');
  assert.deepEqual(
    before.map((row) => row.id),
    ['c1', 'c2']
  );
  const after = await writeResolution(api, 'work2026', 'c1', 'keep-both');
  assert.deepEqual(
    after.map((row) => row.id),
    ['c2']
  );
  assert.deepEqual(calls, [
    ['/conflicts/work2026', ''],
    ['/conflicts/work2026/c1/resolve', 'keep-both'],
  ]);
  assert.equal(conflictsPath('work2026'), '/conflicts/work2026');
  assert.equal(resolvePath('work2026', 'c1'), '/conflicts/work2026/c1/resolve');
  assert.deepEqual(
    resolutions.map((option) => option.choice),
    ['keep-local', 'keep-remote', 'keep-both']
  );
});

test('a conflict ID that needs escaping is encoded in the resolve route', () => {
  assert.equal(resolvePath('work2026', 'a/b c'), '/conflicts/work2026/a%2Fb%20c/resolve');
});

test('the conflict routes map every failure status to an outcome the page acts on', async () => {
  for (const [status, code] of [
    [401, 'locked'],
    [404, 'notFound'],
    [500, 'unavailable'],
  ]) {
    await assert.rejects(readConflicts(reply(status, '{}'), 'work2026'), { code });
    await assert.rejects(writeResolution(reply(status, '{}'), 'work2026', 'c1', 'keep-local'), {
      code,
    });
  }
  for (const status of [400, 415])
    await assert.rejects(writeResolution(reply(status, '{}'), 'work2026', 'c1', 'nope'), {
      code: 'rejected',
    });
});

test('resolving a conflict replaces the list from the reply', async () => {
  let clock = 0;
  const before = conflictRows(
    {
      group: 'work2026',
      conflicts: [
        { id: 'c1', path: 'a.txt', detectedAt: '2026-02-03T04:05:06Z' },
        { id: 'c2', path: 'b.txt', detectedAt: '2026-02-03T04:05:06Z' },
      ],
    },
    'work2026'
  );
  const page = conflictPage(
    async () => before,
    () => (clock += 5),
    () => {},
    async () =>
      conflictRows(
        {
          group: 'work2026',
          conflicts: [{ id: 'c2', path: 'b.txt', detectedAt: '2026-02-03T04:05:06Z' }],
        },
        'work2026'
      )
  );
  await page.select('work2026');
  assert.deepEqual(await page.resolveConflict('c1', 'keep-local'), { outcome: 'resolved' });
  assert.deepEqual(
    page.state.rows.map((row) => row.id),
    ['c2']
  );
  assert.equal(page.state.phase, 'ready');
  assert.equal(page.resolving, null);
});

test('a refused resolution keeps the last list and says so', async () => {
  const before = conflictRows(
    {
      group: 'work2026',
      conflicts: [{ id: 'c1', path: 'a.txt', detectedAt: '2026-02-03T04:05:06Z' }],
    },
    'work2026'
  );
  const page = conflictPage(
    async () => before,
    () => 7,
    () => {},
    async () => {
      throw Object.assign(new Error(), { code: 'unavailable' });
    }
  );
  await page.select('work2026');
  const saved = page.state;
  const control = conflictControl(page);
  await control.resolve(saved.rows[0], 'keep-remote');
  assert.deepEqual(page.state, saved);
  assert.equal(control.busy.value, null);
  assert.match(control.error.value.text, /未能保存对「a.txt」的处理结果/);
  assert.match(control.error.value.text, /请刷新冲突列表确认/);
});

test('only one conflict resolution runs at a time', async () => {
  const slow = Promise.withResolvers();
  const rows = conflictRows(
    {
      group: 'work2026',
      conflicts: [
        { id: 'c1', path: 'a.txt', detectedAt: '2026-02-03T04:05:06Z' },
        { id: 'c2', path: 'b.txt', detectedAt: '2026-02-03T04:05:06Z' },
      ],
    },
    'work2026'
  );
  const page = conflictPage(
    async () => rows,
    () => 3,
    () => {},
    () => slow.promise
  );
  await page.select('work2026');
  const control = conflictControl(page);
  const started = control.resolve(rows[0], 'keep-local');
  assert.equal(control.busy.value, 'c1');
  // The second click is refused in words instead of being queued behind the first one.
  await control.resolve(rows[1], 'keep-local');
  assert.match(control.error.value.text, /另一个冲突的处理正在保存/);
  slow.resolve([rows[1]]);
  await started;
  assert.equal(control.busy.value, null);
});

test('an unknown conflict is never resolved, and a deleted group drops the list', async () => {
  const writes = [];
  const rows = conflictRows(
    {
      group: 'work2026',
      conflicts: [{ id: 'c1', path: 'a.txt', detectedAt: '2026-02-03T04:05:06Z' }],
    },
    'work2026'
  );
  const page = conflictPage(
    async () => rows,
    () => 4,
    () => {},
    async (...args) => {
      writes.push(args);
      return [];
    }
  );
  await page.select('work2026');
  assert.deepEqual(await page.resolveConflict('gone', 'keep-local'), { outcome: 'ignored' });
  assert.deepEqual(writes, []);
  // A 404 from the resolve route means the conflict is gone, not that the list is empty.
  const gone = conflictPage(
    async () => rows,
    () => 4,
    () => {},
    async () => {
      throw Object.assign(new Error(), { code: 'notFound' });
    }
  );
  await gone.select('work2026');
  assert.deepEqual(await gone.resolveConflict('c1', 'keep-local'), { outcome: 'notFound' });
  assert.deepEqual(
    gone.state.rows.map((row) => row.id),
    ['c1']
  );
});

test('a conflict read that fails shows the last list as stale, and a 404 as deleted', async () => {
  let code = null;
  const rows = conflictRows(
    {
      group: 'work2026',
      conflicts: [{ id: 'c1', path: 'a.txt', detectedAt: '2026-02-03T04:05:06Z' }],
    },
    'work2026'
  );
  const page = conflictPage(
    async () => {
      if (code) throw Object.assign(new Error(), { code });
      return rows;
    },
    () => 21
  );
  await page.select('work2026');
  code = 'unavailable';
  await page.select('work2026');
  assert.equal(page.state.phase, 'stale');
  assert.deepEqual(page.state.rows, rows);
  code = 'deleted';
  await page.select('work2026');
  assert.deepEqual(page.state, { group: 'work2026', rows: [], phase: 'deleted', updated: null });
});
