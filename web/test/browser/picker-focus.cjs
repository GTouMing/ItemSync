// Run after building web/, with Playwright available to Node and Edge installed.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { chromium } = require('playwright');

test('directory chooser focus changes are not authorization failures', async () => {
  const browser = await chromium.launch({ channel: 'msedge' });
  try {
    const page = await browser.newPage({ serviceWorkers: 'block' });
    page.setDefaultTimeout(4000);
    let auth = 200, result, groupsRead;
    await page.route('http://127.0.0.1:4173/**', async route => {
      const url = new URL(route.request().url()).pathname;
      if (route.request().method() === 'GET') {
        const file = { '/': 'live.html', '/live.js': 'live.js', '/live.css': 'live.css' }[url];
        if (!file) return route.fulfill({ status: 404 });
        return route.fulfill({ path: path.resolve(__dirname, '../../build', file) });
      }
      if (url === '/state') return route.fulfill({ body: 'locked' });
      if (url === '/unlock') return route.fulfill({ body: 'mock-session' });
      if (url === '/groups') {
        if (groupsRead) await groupsRead.promise;
        return route.fulfill({ status: auth, json: [{ id: 'test0001', name: 'Private group' }] });
      }
      if (url === '/root/pick') return route.fulfill({ status: 202 });
      if (url === '/root/result') return route.fulfill(await result.promise);
      return route.fulfill({ status: 404 });
    });
    await page.goto('http://127.0.0.1:4173/');
    await page.locator('input[type=password]').fill('mock');
    await page.locator('form button').click();
    await page.getByRole('button', { name: '加入组' }).click();
    await page.getByLabel('本机组名').fill('Draft');
    await page.getByLabel('组 ID').fill('work0002');
    for (const status of [204, 200, 401]) {
      result = Promise.withResolvers();
      const poll = page.waitForRequest(r => r.url().endsWith('/root/result'));
      await page.getByRole('button', { name: '选择目录' }).click();
      await poll;
      await page.evaluate(() => window.dispatchEvent(new Event('blur')));
      await page.getByRole('heading', { name: '正在选择目录' }).waitFor();
      assert.equal(await page.locator('.grouprow, input, [role=alert]').count(), 0);
      groupsRead = Promise.withResolvers();
      await page.evaluate(() => window.dispatchEvent(new Event('focus')));
      await page.getByRole('heading', { name: '正在确认解锁状态' }).waitFor();
      result.resolve(status === 200 ? { status, body: 'X:/test-only' } : { status });
      if (status === 401) {
        await page.getByRole('heading', { name: '管理界面已锁定' }).waitFor();
        groupsRead.resolve();
        break;
      }
      auth = status === 204 ? 200 : 503;
      groupsRead.resolve();
      if (auth === 503) {
        await page.getByRole('heading', { name: '暂时无法确认解锁状态' }).waitFor();
        assert.equal(await page.locator('.grouprow,input').count(), 0);
        auth = 200;
        await page.getByRole('button', { name: '重试' }).click();
      }
      await page.getByRole('heading', { name: '加入同步组' }).waitFor();
      assert.equal(await page.getByLabel('本机组名').inputValue(), 'Draft');
      assert.equal(await page.getByLabel('组 ID').inputValue(), 'work0002');
      if (status === 204) await page.getByText('已取消选择目录').waitFor();
      else assert.equal(await page.getByLabel('同步根').inputValue(), 'X:/test-only');
    }
  } finally { await browser.close(); }
});
