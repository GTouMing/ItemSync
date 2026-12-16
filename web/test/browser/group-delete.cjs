// Real-browser check of simplified group deletion: confirm then delete directly, or show 409 busy notice.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { chromium } = require('playwright');

const origin = 'http://127.0.0.1:4175';
const group = { id: 'del00001', name: '归档', enabled: true };
const desk = { id: 'desk-0184', name: '工作站', presence: 'ONLINE', locallyTrusted: true, remoteTrust: 'TRUSTED' };

test('deleting a group asks for confirmation then deletes directly', async () => {
  const browser = await chromium.launch({ channel: 'msedge' });
  try {
    const page = await browser.newPage({ serviceWorkers: 'block', viewport: { width: 1024, height: 900 } });
    page.setDefaultTimeout(6000);

    let deleteCalls = 0;
    let deleted = false;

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
      if (url === '/groups/del00001/delete') {
        deleteCalls++;
        deleted = true;
        return route.fulfill({ status: 204 });
      }
      return route.fulfill({ status: 404 });
    });

    await page.goto(origin);
    await page.getByLabel('本机密码').fill('mock');
    await page.getByRole('button', { name: '解锁' }).click();
    await page.getByRole('navigation', { name: '同步组' }).getByRole('button', { name: /归档/ }).click();

    const danger = page.getByRole('region', { name: '删除同步组' });
    await danger.getByRole('button', { name: '删除该组' }).click();
    await danger.getByText(/确认删除该同步组？/).waitFor();
    assert.equal(deleteCalls, 0);

    await danger.getByRole('button', { name: '确认删除' }).click();
    await page.getByRole('heading', { name: '暂无同步组' }).waitFor();
    assert.equal(deleted, true);
    assert.equal(deleteCalls, 1);
  } finally { await browser.close(); }
});

test('a busy group returns 409 and offers retry or cancel', async () => {
  const browser = await chromium.launch({ channel: 'msedge' });
  try {
    const page = await browser.newPage({ serviceWorkers: 'block', viewport: { width: 1024, height: 900 } });
    page.setDefaultTimeout(6000);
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
      if (url === '/groups/del00001/delete') return route.fulfill({ status: 409 });
      return route.fulfill({ status: 404 });
    });

    await page.goto(origin);
    await page.getByLabel('本机密码').fill('mock');
    await page.getByRole('button', { name: '解锁' }).click();
    await page.getByRole('navigation', { name: '同步组' }).getByRole('button', { name: /归档/ }).click();

    const danger = page.getByRole('region', { name: '删除同步组' });
    await danger.getByRole('button', { name: '删除该组' }).click();
    await danger.getByRole('button', { name: '确认删除' }).click();
    await danger.getByText('该组正在同步中，请等待本次同步结束后再删除。').waitFor();
    assert.equal(await danger.getByRole('button', { name: '重试删除' }).count(), 1);
    assert.equal(await danger.getByRole('button', { name: '取消' }).count(), 1);
  } finally { await browser.close(); }
});
