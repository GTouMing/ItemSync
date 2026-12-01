import test from 'node:test';
import assert from 'node:assert/strict';
import { devicePage } from '../src/devices.js';

test('a delayed result cannot replace the selected group', async () => {
  const slow = Promise.withResolvers();
  const page = devicePage(id => id === 'A' ? slow.promise : Promise.resolve(['phone']), () => 10);
  const first = page.select('A');
  await page.select('B');
  slow.resolve(['desktop']);
  await first;
  assert.equal(page.state.group, 'B');
  assert.deepEqual(page.state.rows, ['phone']);
});

test('a failed query shows only the selected group’s last successful result', async () => {
  let available = true;
  const page = devicePage(async () => {
    if (!available) throw Object.assign(new Error('offline'), { code: 'unavailable' });
    return ['workstation'];
  }, () => 42);
  await page.select('A');
  available = false;
  await page.select('B');
  assert.deepEqual(page.state, { group: 'B', rows: [], phase: 'failed', updated: null });
  await page.select('A');
  assert.deepEqual(page.state, { group: 'A', rows: ['workstation'], phase: 'stale', updated: 42 });
});

test('clearing authorization discards in-flight reads and earlier results', async () => {
  const slow = Promise.withResolvers();
  const page = devicePage(() => slow.promise, () => 11);
  const read = page.select('A');
  page.clear();
  slow.resolve(['private device']);
  await read;
  assert.deepEqual(page.state, { group: null, rows: [], phase: 'idle', updated: null });
});

test('concealing an authorized page hides rows and invalidates pending reads without losing its last result', async () => {
  const slow = Promise.withResolvers();
  let read = async () => ['saved'];
  const page = devicePage(() => read(), () => 21);
  await page.select('A');
  read = () => slow.promise;
  const pending = page.select('A');
  page.conceal();
  slow.resolve(['late']);
  await pending;
  assert.deepEqual(page.state, { group: null, rows: [], phase: 'idle', updated: null });
  read = async () => { throw Object.assign(new Error(), { code: 'unavailable' }); };
  await page.select('A');
  assert.deepEqual(page.state, { group: 'A', rows: ['saved'], phase: 'stale', updated: 21 });
  page.clear();
  await page.select('A');
  assert.equal(page.state.phase, 'failed');
  assert.deepEqual(page.state.rows, []);
});

test('confirmed deletion discards the cached device list even if that group ID later reappears', async () => {
  let code;
  const page = devicePage(async () => {
    if (code) throw Object.assign(new Error(), { code });
    return ['old device'];
  }, () => 10);
  await page.select('A');
  code = 'deleted';
  await page.select('A');
  assert.deepEqual(page.state, { group: 'A', rows: [], phase: 'deleted', updated: null });
  code = 'unavailable';
  await page.select('A');
  assert.deepEqual(page.state, { group: 'A', rows: [], phase: 'failed', updated: null });
});
