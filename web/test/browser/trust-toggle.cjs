// Run after building web/, with Playwright available to Node and Edge installed.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { chromium } = require('playwright');

const origin = 'http://127.0.0.1:4174';
const group = { id: 'test0001', name: '归档', enabled: true };
const desk = { id: 'desk-0184', name: '工作站', presence: 'ONLINE', locallyTrusted: true, remoteTrust: 'TRUSTED' };
const laptop = { id: '0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0', name: '笔记本', presence: 'OFFLINE', locallyTrusted: false, remoteTrust: 'UNKNOWN' };

test('a device trust toggle replaces the list, and a refused one puts the switch back', async () => {
  const browser = await chromium.launch({ channel: 'msedge' });
  try {
    const page = await browser.newPage({ serviceWorkers: 'block', viewport: { width: 1024, height: 800 } });
    page.setDefaultTimeout(4000);
    let devices = [desk, laptop];
    let status = 200;
    let gate = null;
    const writes = [];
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
      // The real desktop service serves this; the page reads it alongside the device list.
      if (url === '/conflicts/test0001') return route.fulfill({ json: { group: 'test0001', conflicts: [] } });
      if (url === '/devices/test0001') return route.fulfill({ json: { group: 'test0001', devices } });
      if (url === '/devices/test0001/' + laptop.id + '/trust') {
        const body = request.postData();
        writes.push([body, request.headers()['content-type']]);
        if (gate) await gate.promise;
        if (status !== 200) return route.fulfill({ status });
        // Trusting the offline laptop also refreshes what the peer reports about the desktop.
        devices = [{ ...desk, remoteTrust: 'UNTRUSTED' }, { ...laptop, locallyTrusted: body === 'true' }];
        return route.fulfill({ json: { group: 'test0001', devices } });
      }
      return route.fulfill({ status: 404 });
    });

    await page.goto(origin);
    await page.getByLabel('本机密码').fill('mock');
    await page.getByRole('button', { name: '解锁' }).click();
    await page.getByRole('navigation', { name: '同步组' }).getByRole('button', { name: /归档/ }).click();

    const laptopRow = page.getByRole('row').filter({ hasText: '笔记本' });
    const deskRow = page.getByRole('row').filter({ hasText: '工作站' });
    const laptopTrust = laptopRow.getByRole('checkbox', { name: '本机信任' });
    // The offline device is still tappable, and the row says what a change can cover.
    await laptopRow.getByText('设备离线，只能修改本机一侧').waitFor();
    assert.equal(await laptopTrust.isEnabled(), true);
    assert.equal(await laptopTrust.isChecked(), false);
    await deskRow.getByText('双方已信任').waitFor();

    gate = Promise.withResolvers();
    const pending = laptopTrust.click();
    await laptopRow.getByRole('status').filter({ hasText: '正在保存本机信任状态' }).waitFor();
    assert.equal(await laptopTrust.isDisabled(), true);
    gate.resolve();
    await pending;
    await laptopRow.getByRole('checkbox', { name: '本机信任' }).waitFor();
    // The whole list came back from the server, so the desktop's peer trust refreshed too.
    await deskRow.getByText('本机已信任，对方未信任本机').waitFor();
    assert.equal(await laptopRow.getByRole('checkbox', { name: '本机信任' }).isChecked(), true);
    assert.deepEqual(writes, [['true', 'text/plain;charset=UTF-8']]);
    assert.doesNotMatch(await page.locator('table').innerText(), /可同步/);

    status = 500;
    gate = null;
    await laptopRow.getByRole('checkbox', { name: '本机信任' }).click();
    await page.getByRole('alert').filter({ hasText: '未能保存「笔记本」的本机信任状态' }).waitFor();
    // Reverted: the page never confirmed a change, so it must not show one.
    assert.equal(await laptopRow.getByRole('checkbox', { name: '本机信任' }).isChecked(), true);
    await deskRow.getByText('本机已信任，对方未信任本机').waitFor();
    assert.deepEqual(writes.map(w => w[0]), ['true', 'false']);

    status = 401;
    await laptopRow.getByRole('checkbox', { name: '本机信任' }).click();
    await page.getByRole('heading', { name: '管理界面已锁定' }).waitFor();
    assert.equal(await page.getByRole('checkbox').count(), 0);
  } finally { await browser.close(); }
});
