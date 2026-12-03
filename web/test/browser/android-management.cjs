// Run after building web/, with Playwright available to Node and Edge installed.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { chromium } = require('playwright');

test('Android management confirms authorization before refreshing and discards the selection on lock', async () => {
  const browser = await chromium.launch({ channel: 'msedge' });
  try {
    const page = await browser.newPage({ serviceWorkers: 'block', viewport: { width: 390, height: 700 } });
    page.setDefaultTimeout(5000);
    const origin = 'https://appassets.androidplatform.net';
    const network = [];
    await page.route(origin + '/**', route => {
      const file = new URL(route.request().url()).pathname.slice(1);
      network.push(file);
      return ['android.html', 'live.js', 'live.css'].includes(file)
        ? route.fulfill({ path: path.resolve(__dirname, '../../build', file) }) : route.abort();
    });
    await page.goto(origin + '/android.html');
    await page.evaluate(() => {
      const { port1, port2 } = new MessageChannel();
      window.native = {
        paths: [], defer: false,
        signal: event => port1.postMessage(JSON.stringify({ event }))
      };
      port1.onmessage = ({ data }) => {
        const { id, path, token } = JSON.parse(data);
        native.paths.push(path);
        const reply = (status, body) => port1.postMessage(JSON.stringify({ id, status, body }));
        if (path === '/state') reply(200, 'locked');
        else if (path === '/unlock') reply(200, 'session');
        else if (token !== 'session') reply(401);
        else if (path === '/groups') reply(200, [{ id: 'test0001', name: 'Archive', enabled: false }]);
        else if (path === '/devices/test0001') {
          const devices = { group: 'test0001', devices: [
            { id: 'peer', name: 'Peer device', presence: 'NOT_CHECKED', locallyTrusted: true, remoteTrust: 'UNKNOWN' }
          ] };
          if (native.defer) native.complete = () => reply(200, devices);
          else reply(200, devices);
        } else reply(404);
      };
      window.postMessage('itemsync-management', location.origin, [port2]);
      native.signal('foreground');
    });
    const signal = event => page.evaluate(value => native.signal(value), event);
    const unlock = async () => {
      await page.getByLabel('本机密码').fill('test-only');
      await page.getByRole('button', { name: '解锁' }).click();
    };
    await unlock();
    await page.getByRole('button', { name: /Archive/ }).click();
    await page.getByRole('row').filter({ hasText: 'Peer device' }).waitFor();
    await signal('background');
    await page.getByRole('heading', { name: '正在确认解锁状态' }).waitFor();
    assert.equal(await page.getByText('Peer device').count(), 0);
    await signal('foreground');
    await page.getByText('Peer device').waitFor();
    assert.deepEqual(await page.evaluate(() => native.paths), [
      '/state', '/unlock', '/groups', '/devices/test0001', '/groups', '/devices/test0001'
    ]);
    await page.evaluate(() => { native.defer = true; });
    await page.getByRole('button', { name: '刷新' }).click();
    await page.waitForFunction(() => typeof native.complete === 'function');
    await signal('locked');
    await page.getByRole('heading', { name: '管理界面已锁定' }).waitFor();
    await page.evaluate(() => native.complete());
    await unlock();
    await page.getByRole('button', { name: /Archive/ }).waitFor();
    assert.equal(await page.getByText('Peer device').count(), 0);
    assert.deepEqual(network.sort(), ['android.html', 'live.css', 'live.js']);
  } finally { await browser.close(); }
});
