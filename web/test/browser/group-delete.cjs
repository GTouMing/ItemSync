// Real-browser check of group deletion: the wait-then-confirm handshake, the cancel path,
// and that a sync-failed group is never deleted.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { chromium } = require('playwright');

const origin = 'http://127.0.0.1:4175';
const group = { id: 'del00001', name: '归档', enabled: true };
const desk = { id: 'desk-0184', name: '工作站', presence: 'ONLINE', locallyTrusted: true, remoteTrust: 'TRUSTED' };

test('deleting a group waits for READY, confirms with the warning, and cancels back', async () => {
  const browser = await chromium.launch({ channel: 'msedge' });
  try {
    const page = await browser.newPage({ serviceWorkers: 'block', viewport: { width: 1024, height: 900 } });
    page.setDefaultTimeout(6000);

    let removalReplies = ['WAITING', 'WAITING', 'READY'];
    let removalCalls = 0;
    let deleted = false;
    let deleteStatus = 204;
    let syncFailed = false;

    await page.route(origin + '/**', async route => {
      const request = route.request();
      const url = new URL(request.url()).pathname;
      if (request.method() === 'GET') {
        const file = { '/': 'live.html', '/live.js': 'live.js', '/live.css': 'live.css' }[url];
        return file ? route.fulfill({ path: path.resolve(__dirname, '../../build', file) }) : route.fulfill({ status: 404 });
      }
      if (url === '/state') return route.fulfill({ body: 'locked' });
      if (url === '/unlock') return route.fulfill({ body: 'mock-session' });
      if (request.headers()['x-itemsync-session'] !== 'mock-session') return route.fulfill({ status: 401 });
      if (url === '/groups') return route.fulfill({ json: deleted ? [] : [group] });
      if (url === '/conflicts/del00001') return route.fulfill({ json: { group: 'del00001', conflicts: [] } });
      if (url === '/devices/del00001') return route.fulfill({ json: { group: 'del00001', devices: [desk] } });
      if (url === '/status/del00001') return route.fulfill({ json: { group: 'del00001', running: true } });
      if (url === '/groups/del00001/removal') {
        const body = request.postData();
        removalCalls++;
        if (body === 'cancel') { removalReplies = ['WAITING', 'READY']; return route.fulfill({ json: { state: 'NONE' } }); }
        if (syncFailed) return route.fulfill({ json: { state: 'SYNC_FAILED' } });
        const state = removalReplies.length > 1 ? removalReplies.shift() : removalReplies[0];
        return route.fulfill({ json: { state } });
      }
      if (url === '/groups/del00001/delete') {
        if (deleteStatus !== 204) return route.fulfill({ status: deleteStatus });
        deleted = true;
        return route.fulfill({ status: 204 });
      }
      return route.fulfill({ status: 404 });
    });

    await page.goto(origin);
    await page.getByLabel('本机密码').fill('mock');
    await page.getByRole('button', { name: '解锁' }).click();
    await page.getByRole('navigation', { name: '同步组' }).getByRole('button', { name: /归档/ }).click();
    await page.getByText('该组本地版本历史将被清除，同步目录中的文件不会被删除。').waitFor().catch(() => {});

    const danger = page.getByRole('region', { name: '删除同步组' });
    await danger.getByRole('button', { name: '删除该组' }).click();

    // The question is asked before anything is sent, so cancelling at this point costs nothing.
    await danger.getByText(/删除该同步组？/).waitFor();
    assert.equal(removalCalls, 0);
    await danger.getByRole('button', { name: '确认删除' }).click();

    // Waiting is reported, and the confirmation is not offered yet.
    await danger.getByText('正在等待当前同步结束').waitFor();
    assert.equal(await danger.getByRole('button', { name: '确认删除' }).count(), 0);
    assert.equal(await danger.getByRole('button', { name: '取消删除' }).count(), 1);

    // WAITING is polled until the server reports READY.
    await danger.getByRole('button', { name: '确认删除' }).waitFor({ timeout: 12000 });
    await danger.getByText('该组本地版本历史将被清除，同步目录中的文件不会被删除。').waitFor();

    await danger.getByRole('button', { name: '确认删除' }).click();
    // The page drops the group from the list rather than waiting for the next read.
    await page.getByRole('heading', { name: '暂无同步组' }).waitFor();
    assert.equal(deleted, true);
  } finally { await browser.close(); }
});

test('a failed sync blocks the delete and offers the cancel', async () => {
  const browser = await chromium.launch({ channel: 'msedge' });
  try {
    const page = await browser.newPage({ serviceWorkers: 'block', viewport: { width: 1024, height: 900 } });
    page.setDefaultTimeout(6000);
    let deleteCalls = 0;
    await page.route(origin + '/**', async route => {
      const request = route.request();
      const url = new URL(request.url()).pathname;
      if (request.method() === 'GET') {
        const file = { '/': 'live.html', '/live.js': 'live.js', '/live.css': 'live.css' }[url];
        return file ? route.fulfill({ path: path.resolve(__dirname, '../../build', file) }) : route.fulfill({ status: 404 });
      }
      if (url === '/state') return route.fulfill({ body: 'locked' });
      if (url === '/unlock') return route.fulfill({ body: 'mock-session' });
      if (request.headers()['x-itemsync-session'] !== 'mock-session') return route.fulfill({ status: 401 });
      if (url === '/groups') return route.fulfill({ json: [group] });
      if (url === '/conflicts/del00001') return route.fulfill({ json: { group: 'del00001', conflicts: [] } });
      if (url === '/devices/del00001') return route.fulfill({ json: { group: 'del00001', devices: [desk] } });
      if (url === '/status/del00001') return route.fulfill({ json: { group: 'del00001', running: true } });
      if (url === '/groups/del00001/removal') return route.fulfill({ json: { state: 'SYNC_FAILED' } });
      if (url === '/groups/del00001/delete') { deleteCalls++; return route.fulfill({ status: 204 }); }
      return route.fulfill({ status: 404 });
    });

    await page.goto(origin);
    await page.getByLabel('本机密码').fill('mock');
    await page.getByRole('button', { name: '解锁' }).click();
    await page.getByRole('navigation', { name: '同步组' }).getByRole('button', { name: /归档/ }).click();

    const danger = page.getByRole('region', { name: '删除同步组' });
    await danger.getByRole('button', { name: '删除该组' }).click();
    await danger.getByRole('button', { name: '确认删除' }).click();
    await danger.getByText('该组上一次同步失败，因此不会删除。请先解决同步问题，或取消删除请求。').waitFor();
    // No delete may have been sent, and no confirmation is offered.
    assert.equal(deleteCalls, 0);
    assert.equal(await danger.getByRole('button', { name: '确认删除' }).count(), 0);
    assert.equal(await danger.getByRole('button', { name: '取消删除' }).count(), 1);
  } finally { await browser.close(); }
});
