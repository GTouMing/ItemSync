// Run after building web/, with Playwright available to Node and Edge installed.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { chromium } = require('playwright');

test('an unlocked zero-group page can remove an existing startup entry without a launch command', async () => {
  const browser = await chromium.launch({ channel: 'msedge' });
  try {
    const page = await browser.newPage({ serviceWorkers: 'block', viewport: { width: 390, height: 760 } });
    page.setDefaultTimeout(4000);
    let enabled = true, writeFails = true;
    const writes = [];
    await page.route('http://127.0.0.1:4174/**', async route => {
      const request = route.request();
      const url = new URL(request.url()).pathname;
      if (request.method() === 'GET') {
        const file = { '/': 'live.html', '/live.js': 'live.js', '/live.css': 'live.css' }[url];
        return file ? route.fulfill({ path: path.resolve(__dirname, '../../build', file) }) : route.fulfill({ status: 404 });
      }
      if (url === '/state') return route.fulfill({ body: 'locked' });
      if (url === '/unlock') return route.fulfill({ body: 'mock-session' });
      if (request.headers()['x-itemsync-session'] !== 'mock-session') return route.fulfill({ status: 401 });
      if (url === '/groups') return route.fulfill({ json: [] });
      if (url === '/settings/autostart/update') {
        writes.push(request.postData());
        if (writeFails) return route.fulfill({ status: 500 });
        enabled = false;
      }
      if (url === '/settings/autostart' || url === '/settings/autostart/update') {
        return route.fulfill({ json: { enabled, canEnable: false } });
      }
      return route.fulfill({ status: 404 });
    });

    await page.goto('http://127.0.0.1:4174/');
    const settings = page.getByRole('button', { name: '本机设置' });
    const checkbox = page.getByRole('checkbox', { name: '开机自启' });
    await page.getByRole('heading', { name: '管理界面已锁定' }).waitFor();
    assert.equal(await settings.count(), 0);
    await page.getByLabel('本机密码').fill('mock');
    await page.getByRole('button', { name: '解锁' }).click();
    await settings.click();
    assert.equal(await checkbox.isChecked(), true);
    assert.equal(await checkbox.isEnabled(), true);
    const labelColor = () => checkbox.evaluate(input => getComputedStyle(input.labels[0]).color);
    const enabledColor = await labelColor();
    await checkbox.click();
    await page.getByText('无法确认保存结果，请重新读取开机自启状态。').waitFor();
    assert.equal(await checkbox.count(), 0);
    await page.getByRole('button', { name: '重新读取' }).click();
    assert.equal(await checkbox.isChecked(), true);
    writeFails = false;
    await checkbox.click();
    await page.getByText('没有可用的启动命令，无法开启。').waitFor();
    assert.equal(await checkbox.isChecked(), false);
    assert.equal(await checkbox.isDisabled(), true);
    assert.notEqual(await labelColor(), enabledColor);
    assert.equal(await checkbox.getAttribute('aria-describedby'), 'autostart-unavailable');
    assert.deepEqual(writes, ['false', 'false']);
  } finally { await browser.close(); }
});
