// Run after building web/, with Playwright available to Node and Edge installed.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { chromium } = require('playwright');

test('renaming a stopped group preserves the selection and only shows the confirmed name', async () => {
  const browser = await chromium.launch({ channel: 'msedge' });
  try {
    const page = await browser.newPage({ serviceWorkers: 'block', viewport: { width: 1024, height: 760 } });
    page.setDefaultTimeout(4000);
    const origin = 'http://127.0.0.1:4174';
    const groups = [{ id: 'test0001', name: '归档', enabled: false }, { id: 'test0002', name: '工作', enabled: true }];
    let status = 500;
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
      if (url === '/groups') return route.fulfill({ json: groups });
      if (url === '/devices/test0001') return route.fulfill({ json: { group: 'test0001', devices: [] } });
      if (url === '/groups/test0001/rename') {
        writes.push(request.postData());
        if (status !== 200) return route.fulfill({ status });
        groups[0].name = '新归档名';
        return route.fulfill({ body: groups[0].name });
      }
      return route.fulfill({ status: 404 });
    });

    await page.goto(origin);
    await page.getByLabel('本机密码').fill('mock');
    await page.getByRole('button', { name: '解锁' }).click();
    const nav = page.getByRole('navigation', { name: '同步组' });
    await nav.getByRole('button', { name: /归档/ }).click();
    const open = page.getByRole('button', { name: '修改本机组名' });
    const field = page.getByRole('textbox', { name: '本机组名' });
    const save = page.getByRole('button', { name: '保存', exact: true });
    await open.click();
    assert.equal(await field.inputValue(), '归档');
    assert.equal(await field.evaluate(el => el === document.activeElement), true);
    await field.fill('   ');
    assert.equal(await save.isDisabled(), true);
    await field.fill('取消的名称');
    await page.getByRole('button', { name: '取消' }).click();
    assert.equal(await open.evaluate(el => el === document.activeElement), true);
    assert.deepEqual(writes, []);

    await open.click();
    await field.fill('  新归档名  ');
    await save.click();
    await page.getByRole('alert').filter({ hasText: '无法确认保存结果' }).waitFor();
    await nav.getByRole('button', { name: /^归档/ }).waitFor();
    status = 200;
    await save.click();
    await page.getByRole('heading', { name: '新归档名' }).waitFor();
    const renamed = nav.getByRole('button', { name: /新归档名.*test0001.*已停用/ });
    assert.equal(await renamed.getAttribute('aria-current'), 'true');
    await nav.getByRole('button', { name: /工作.*test0002/ }).waitFor();
    await page.getByText('该组已停用，不更新在线状态。').waitFor();

    status = 401;
    await open.click();
    await field.fill('过期的名称');
    await save.click();
    await page.getByRole('heading', { name: '管理界面已锁定' }).waitFor();
    assert.equal(await nav.count(), 0);
    assert.equal(await field.count(), 0);
    assert.deepEqual(writes, ['新归档名', '新归档名', '过期的名称']);
  } finally { await browser.close(); }
});
