import { createApp, ref, shallowRef, computed, nextTick, onMounted, onUnmounted } from 'vue';
import { Layers, Folder, Monitor, Smartphone, Laptop, Network, RefreshCw, ArrowLeft, ShieldCheck, Plus, LogIn, Settings, Pencil, Play, Trash2 } from '@lucide/vue';
import { render } from './page.html';
import { devicePage, deviceRows, writeTrust } from './devices.js';
import { trustControl, trustSummary } from './trust.js';
import { runSync, syncControl } from './sync.js';
import { readConflicts, writeResolution, conflictPage, conflictControl, resolutions } from './conflicts.js';
import { writeRemoval, deleteGroup, removalControl } from './removal.js';
import { androidManagement } from './android-management.js';
import './style.css';

createApp({ render, components: { Layers, Folder, Monitor, Smartphone, Laptop, Network, RefreshCw, ArrowLeft, ShieldCheck, Plus, LogIn, Settings, Pencil, Play, Trash2 }, setup() {
  const android = document.documentElement.dataset.platform === 'android';
  const androidPort = android ? androidManagement(window, nativeLifecycle) : null;
  let nativeForeground = false, groupListScroll = 0;
  const scenario = ref('checking'), password = ref(''), error = ref(''), busy = ref(false);
  const groups = ref([]), pageState = shallowRef(), deleted = ref(false);
  const conflictState = shallowRef();
  const form = ref(''), name = ref(''), groupId = ref(''), root = ref(''), editing = ref(false);
  const nameField = ref(null), renameButton = ref(null);
  const settingsOpen = ref(false), autostart = shallowRef(null), autostartBusy = ref(false), autostartError = ref('');
  let draft = 0, picking = false;
  function begin(mode) {
    ++draft; picking = false; form.value = mode; name.value = ''; groupId.value = ''; root.value = ''; error.value = ''; editing.value = false;
  }
  async function openRename() {
    const target = groups.value.find(g => g.id === pageState.value.group);
    if (!target) return;
    begin('rename'); name.value = target.name;
    await nextTick(); nameField.value?.focus();
  }
  async function closeEditor() {
    const restoreFocus = form.value === 'rename';
    begin('');
    if (restoreFocus) { await nextTick(); renameButton.value?.focus(); }
  }
  async function rename() {
    if (editing.value || !name.value.trim()) return;
    const id = previous, current = draft, version = epoch;
    const inContext = () => current === draft && version === epoch;
    editing.value = true; error.value = '';
    try {
      const r = await api('/groups/' + encodeURIComponent(id) + '/rename', name.value.trim());
      if (!inContext()) return;
      if (r.status === 401) { hide('locked'); return; }
      if (r.status === 404) {
        select(null); groups.value = groups.value.filter(g => g.id !== id); deleted.value = true; return;
      }
      if (r.status === 400) { error.value = '请输入 1 到 80 个字符，不含控制字符。'; return; }
      if (r.status !== 200) throw r;
      const saved = await r.text();
      if (!saved.trim()) throw new SyntaxError();
      if (!inContext()) return;
      groups.value = groups.value.map(g => g.id === id ? { ...g, name: saved } : g);
      await closeEditor();
    } catch {
      if (inContext()) error.value = '无法确认保存结果，请重新载入管理页确认组名。';
    } finally { if (inContext()) editing.value = false; }
  }
  async function pick() {
    if (editing.value) return;
    const current = draft;
    root.value = ''; error.value = ''; editing.value = true; picking = true;
    try {
      let r = await api('/root/pick');
      for (let i = 0; current === draft && r.status === 202 && i < 240; i++) {
        await new Promise(done => setTimeout(done, Math.min(2000, 250 * (i + 1))));
        if (current !== draft) return;
        r = await api('/root/result');
      }
      if (current !== draft) return;
      if (r.status === 401) { hide('locked'); return; }
      if (r.status === 204) { error.value = '已取消选择目录'; return; }
      if (android && r.status === 400) { error.value = 'ItemSync 无法直接读写该目录，请改选或新建应用专用目录'; return; }
      if (r.status === 409 || r.status === 202) { error.value = '请先关闭已打开的目录选择器，再重新选择'; return; }
      if (!r.ok) throw r;
      const path = await r.text(); if (current === draft) root.value = path;
    } catch (cause) { if (current === draft) error.value = failure('选择目录', cause); }
    finally { if (current === draft) { editing.value = false; picking = false; } }
  }
  async function add() {
    if (editing.value || !root.value) return;
    const current = draft;
    editing.value = true; error.value = '';
    try {
      const r = await api(form.value === 'create' ? '/groups/create' : '/groups/join/' + encodeURIComponent(groupId.value), name.value.trim());
      if (current !== draft) return;
      if (r.status === 401) { hide('locked'); return; }
      if (r.status !== 200) {
        error.value = ({ 400: '请检查组名、组 ID 和目录；同步根不能重叠或位于数据目录内', 409: '组 ID 已存在，或本页需要重新选择目录', 422: '已达到本机同步组数量上限' })[r.status] || '保存失败，请重新读取组列表确认结果'; return;
      }
      const id = await r.text(); if (current !== draft) return;
      begin(''); previous = id; deleted.value = false;
      if (android ? nativeForeground : !document.hidden && document.hasFocus()) await retry();
    } catch { if (current === draft) error.value = '未收到保存结果，请先重新读取组列表，勿重复提交'; }
    finally { if (current === draft) editing.value = false; }
  }
  let token = '', epoch = 0, previous = null, timer;
  const workers = android ? undefined : navigator.serviceWorker, tab = android ? null : crypto.randomUUID();
  let departed = false;
  function donate(event) {
    if (event.source === workers.controller && event.data === 'management-donor')
      event.ports[0]?.postMessage(!departed && token ? { token, tab, group: previous } : null);
  }
  function arrival(controller, oldTab) {
    return new Promise(resolve => {
      const { port1, port2 } = new MessageChannel();
      function finish(value) { clearTimeout(timeout); port1.close(); resolve(value); }
      const timeout = setTimeout(() => finish(null), 1500);
      port1.onmessage = e => finish(e.data);
      controller.postMessage({ type: 'management-arrival', tab: oldTab }, [port2]);
    });
  }
  const release = key => (android ? androidPort.request('/release', key) : fetch('/release', { method: 'POST', credentials: 'omit',
    headers: { 'X-ItemSync-Session': key }, keepalive: true })).catch(() => {});
  async function start() {
    const oldTab = performance.getEntriesByType('navigation')[0]?.type === 'reload' ? history.state?.itemSyncTab : null;
    history.replaceState({ itemSyncTab: tab }, '');
    try {
      if (workers) {
        workers.addEventListener('message', donate);
        const controller = workers.controller;
        await workers.register('/navigation.js');
        const handoff = controller && await arrival(controller, oldTab);
        if (handoff && !departed) {
          const r = await fetch('/claim', { method: 'POST', credentials: 'omit', cache: 'no-store',
            headers: { 'X-ItemSync-Session': handoff.ticket }, signal: AbortSignal.timeout(12000) });
          if (r.ok) {
            const issued = await r.text();
            if (departed) { release(issued); return; }
            token = issued; previous = handoff.group;
          } else if (r.status !== 401) throw r;
        }
      }
    } catch (cause) { if (!departed) { hide('uncertain'); error.value = failure('检查页面授权', cause); } return; }
    if (!departed) visible();
  }
  function failure(stage, cause) {
    if (cause?.name === 'TimeoutError') return `${stage}：等待本机服务响应超时`;
    if (cause instanceof Response) return `${stage}：本机服务返回 HTTP ${cause.status}`;
    if (cause instanceof SyntaxError) return `${stage}：本机服务返回的数据格式异常`;
    return `${stage}：浏览器未能完成请求`;
  }
  const api = (path, body) => android ? androidPort.request(path, token, body) : fetch(path, { method: 'POST', cache: 'no-store', credentials: 'omit',
    headers: token ? { 'X-ItemSync-Session': token } : {}, body, signal: AbortSignal.timeout(12000) });
  function toggleSettings() {
    settingsOpen.value = !settingsOpen.value;
    if (settingsOpen.value) loadAutostart();
  }
  function loadAutostart() { return requestAutostart(); }
  function changeAutostart(event) {
    const requested = event.target.checked;
    event.target.checked = autostart.value.enabled;
    return requestAutostart(requested);
  }
  async function requestAutostart(requested) {
    if (autostartBusy.value || scenario.value !== 'normal') return;
    const version = epoch;
    const update = requested !== undefined;
    autostartBusy.value = true;
    autostartError.value = '';
    if (!update) autostart.value = null;
    try {
      const r = await api(update ? '/settings/autostart/update' : '/settings/autostart',
        update ? String(requested) : undefined);
      if (version !== epoch) return;
      if (r.status === 401) { hide('locked'); return; }
      if (r.status === 404) { autostart.value = null; autostartError.value = '当前环境不支持开机自启设置。'; return; }
      if (r.status === 409 && update) {
        autostart.value = null;
        autostartError.value = '没有可用的启动命令，未开启开机自启。';
        return;
      }
      if (!r.ok) throw r;
      const state = await r.json();
      if (typeof state.enabled !== 'boolean' || typeof state.canEnable !== 'boolean') throw new SyntaxError();
      if (version === epoch) autostart.value = state;
    } catch (cause) {
      if (version !== epoch) return;
      autostart.value = null;
      autostartError.value = update ? '无法确认保存结果，请重新读取开机自启状态。' : failure('读取开机自启状态', cause);
    } finally {
      if (version === epoch) autostartBusy.value = false;
    }
  }
  const page = devicePage(async id => {
    const version = epoch;
    try {
      const response = await api('/devices/' + encodeURIComponent(id));
      if (version !== epoch) return [];
      if (response.status === 401) { hide('locked'); return []; }
      if (response.status === 404) throw Object.assign(new Error('该组已删除'), { code: 'deleted' });
      if (!response.ok) throw new Error();
      return deviceRows(await response.json(), id);
    } catch (cause) {
      if (cause.code === 'deleted') throw cause;
      throw Object.assign(new Error('设备查询失败'), { code: 'unavailable' });
    }
  }, Date.now, value => {
    pageState.value = value;
    // A fresh list answers whatever the last refusal was about, so it is no longer shown.
    if (value.phase === 'ready') trust.clear();
    if (value.phase === 'deleted') {
      groups.value = groups.value.filter(g => g.id !== value.group);
      previous = null; deleted.value = true;
    }
  }, async (group, deviceId, trusted) => {
    const version = epoch;
    let rows;
    try {
      // A string body is posted as text/plain;charset=UTF-8, which the route requires.
      rows = await writeTrust(api, group, deviceId, trusted);
    } catch (cause) {
      // A write that lands after the page moved on must not touch the new group's rows.
      if (version !== epoch) throw Object.assign(new Error(), { code: 'unavailable' });
      if (cause.code === 'locked') { hide('locked'); throw cause; }
      throw cause;
    }
    if (version !== epoch) throw Object.assign(new Error(), { code: 'unavailable' });
    return rows;
  });
  pageState.value = page.state;
  const trust = trustControl(page);

  const conflicts = conflictPage(async group => {
    const version = epoch;
    try {
      return await readConflicts(api, group);
    } catch (cause) {
      if (version !== epoch) throw Object.assign(new Error(), { code: 'unavailable' });
      if (cause.code === 'locked') { hide('locked'); throw Object.assign(new Error(), { code: 'unavailable' }); }
      // The conflict panel is one optional section. A missing route, an older bridge that
      // does not serve it, or its own 404 must not be read as "the group is gone": the
      // device list is what decides that, and clearing the group here would hide a group
      // that still exists. Report the panel as unavailable instead.
      if (cause.code === 'notFound') throw Object.assign(new Error(), { code: 'unavailable' });
      throw cause;
    }
  }, Date.now, value => {
    conflictState.value = value;
    // A fresh conflict list answers whatever the last refusal was about.
    if (value.phase === 'ready') conflictHit.clear();
  }, async (group, conflictId, choice) => {
    const version = epoch;
    let rows;
    try {
      rows = await writeResolution(api, group, conflictId, choice);
    } catch (cause) {
      if (version !== epoch) throw Object.assign(new Error(), { code: 'unavailable' });
      if (cause.code === 'locked') { hide('locked'); throw cause; }
      throw cause;
    }
    if (version !== epoch) throw Object.assign(new Error(), { code: 'unavailable' });
    return rows;
  });
  conflictState.value = conflicts.state;
  const conflictHit = conflictControl(conflicts);

  const sync = syncControl({ sync: async group => {
    const version = epoch;
    let list;
    try {
      // An empty text body is what both sync routes take.
      list = await runSync(api, group);
    } catch (cause) {
      if (version !== epoch) throw Object.assign(new Error(), { code: 'unavailable' });
      if (cause.code === 'locked') { hide('locked'); throw cause; }
      throw cause;
    }
    if (version !== epoch) throw Object.assign(new Error(), { code: 'unavailable' });
    return list;
  } });

  const removal = removalControl({
    removal: (group, action) => writeRemoval(api, group, action),
    remove: group => deleteGroup(api, group),
    onExpired: () => hide('locked')
  });
  // Both bridges serve sync, removal and rules now. Only conflicts and history are desktop
  // only, because the Android service runs neither a conflict resolver nor a version history.
  const serverTools = true;
  const conflictSupported = !android;

  /**
   * Asks the question only. Nothing is sent and the group keeps syncing, so a user who changes
   * their mind costs nothing and never leaves the group frozen.
   */
  function askRemoval() {
    if (!serverTools || !previous) return;
    return removal.ask(previous);
  }
  async function requestSync() {
    if (!serverTools || !previous) return;
    const group = previous;
    const { outcome } = await sync.run('group', group);
    // A run rewrites the conflicts of the group it synced, so that list is re-read.
    if (outcome === 'done' && previous === group && conflictSupported) conflicts.select(group);
  }
  async function requestSyncAll() {
    if (!serverTools) return;
    const { outcome } = await sync.run('all');
    if (outcome === 'done' && previous && conflictSupported) conflicts.select(previous);
  }
  async function retryRemoval() {
    if (!serverTools || !previous) return;
    return removal.begin(previous);
  }
  async function cancelRemoval() {
    if (!serverTools) return;
    return removal.cancel();
  }
  async function confirmDelete() {
    if (!serverTools) return;
    // The question was answered: now the group is frozen and the server is asked.
    if (removal.asking.value) return removal.begin(removal.group.value);
    const group = removal.group.value;
    const { outcome } = await removal.confirm();
    if (outcome === 'deleted' && group) forgetGroup(group);
    else if (outcome === 'notFound' && group) await retry();
  }
  async function resolveConflict(row, choice) {
    if (!serverTools) return;
    return conflictHit.resolve(row, choice);
  }
  /** The group is really gone: drop it from the list instead of waiting for the next read. */
  function forgetGroup(group) {
    groups.value = groups.value.filter(g => g.id !== group);
    if (previous === group) { previous = null; page.clear(); }
    deleted.value = true;
    conflicts.clear();
    sync.clearGroup();
    removal.reset();
  }
  function hide(reason) {
    ++epoch; groups.value = []; scenario.value = reason; password.value = ''; busy.value = false;
    settingsOpen.value = false; autostart.value = null; autostartBusy.value = false; autostartError.value = '';
    trust.clear(); conflictHit.clear(); sync.clear();
    // A removal the page walks away from keeps the group frozen, so it is cancelled first.
    removal.abandon();
    if (reason === 'locked') { begin(''); token = ''; previous = null; groupListScroll = 0; deleted.value = false; page.clear(); conflicts.clear(); }
    else { if (form.value === 'rename') begin(''); page.conceal(); conflicts.conceal(); }
  }
  async function retry() {
    const version = ++epoch;
    const stage = token ? '读取同步组' : '检查密码设置状态';
    busy.value = true;
    try {
      const r = await api(token ? '/groups' : '/state');
      if (version !== epoch) return;
      if (r.status === 401) { hide('locked'); return; }
      if (!r.ok) throw r;
      if (!token) { const state = await r.text(); if (version === epoch) { error.value = ''; scenario.value = state === 'setup' ? 'setup' : 'locked'; } return; }
      const list = await r.json();
      if (version !== epoch) return;
      groups.value = list; scenario.value = 'normal';
      if (list.some(g => g.id === previous)) await page.select(previous);
      else if (previous) { previous = null; deleted.value = true; page.clear(); }
      if (android && !previous && !form.value) restoreGroupList();
    } catch (cause) { if (version === epoch) { hide('uncertain'); error.value = failure(stage, cause); } }
    finally { if (version === epoch) busy.value = false; }
  }
  async function enter() {
    if (busy.value) return;
    const version = epoch;
    const stage = scenario.value === 'setup' ? '设置密码' : '验证密码';
    busy.value = true; error.value = '';
    try {
      const pending = api(scenario.value === 'setup' ? '/setup' : '/unlock', password.value);
      password.value = '';
      const r = await pending;
      if (!r.ok) { if (version === epoch) error.value = r.status === 401 ? '密码不正确' : failure(stage, r); return; }
      const issued = await r.text(); if (version !== epoch) { release(issued); return; }
      token = issued; await retry();
    } catch (cause) { if (version === epoch) { hide('uncertain'); error.value = failure(stage, cause); } }
    finally { if (version === epoch) busy.value = false; }
  }
  function restoreGroupList() {
    nextTick(() => { if (scenario.value === 'normal' && !previous && !form.value) window.scrollTo(0, groupListScroll); });
  }
  function select(id) {
    if (android && id && !previous && !form.value) groupListScroll = window.scrollY;
    begin(''); deleted.value = false; previous = id; trust.clear(); conflictHit.clear(); sync.clearGroup(); removal.reset();
    const result = page.select(id);
    conflicts.select(conflictSupported ? id : null);
    if (android && id) nextTick(() => { if (previous === id) window.scrollTo(0, 0); });
    if (android && !id) restoreGroupList();
    return result;
  }
  function refresh() {
    if (form.value || scenario.value !== 'normal' || !previous || page.state.phase === 'loading' || page.writing !== null) return;
    // The conflict list belongs to the same surface, so it is re-read with the device list —
    // unless a resolution is in flight, which would be thrown away by a new read.
    if (conflicts.resolving === null) conflicts.select(previous);
    return page.select(previous);
  }
  function visible() {
    clearInterval(timer); hide(document.hidden && picking ? 'picking' : 'checking');
    if (!document.hidden) { retry(); timer = setInterval(refresh, 15000); }
  }
  function nativeLifecycle(event) {
    if (departed) return;
    if (event === 'back') {
      if (editing.value) return;
      if (scenario.value === 'normal' && (form.value || previous)) select(null);
      else api('/page/close').catch(() => {});
      return;
    }
    clearInterval(timer);
    if (event === 'locked') { hide('locked'); return; }
    nativeForeground = event === 'foreground';
    hide(picking ? 'picking' : 'checking');
    if (nativeForeground) { retry(); timer = setInterval(refresh, 15000); }
  }
  function blur() { if (token) { clearInterval(timer); hide(picking ? 'picking' : 'checking'); } }
  function focus() { if (token && !departed && !document.hidden) visible(); }
  function leave() {
    departed = true; clearInterval(timer);
    if (token) release(token);
    hide('locked');
  }
  function restored(event) { if (event.persisted) { departed = false; visible(); } }
  onMounted(async () => {
    window.addEventListener('pagehide', leave); window.addEventListener('pageshow', restored);
    if (android) return;
    window.addEventListener('blur', blur); window.addEventListener('focus', focus);
    await start(); document.addEventListener('visibilitychange', visible);
  });
  onUnmounted(() => { workers?.removeEventListener('message', donate); document.removeEventListener('visibilitychange', visible);
    window.removeEventListener('blur', blur); window.removeEventListener('focus', focus);
    window.removeEventListener('pagehide', leave); window.removeEventListener('pageshow', restored); leave(); androidPort?.close(); });
  return { live: true, android, form, name, groupId, root, editing, begin, pick, add, scenario, password, error, busy, enter, retry, select, refresh, groups, pageState, deleted,
    nameField, renameButton, openRename, closeEditor, rename,
    settingsOpen, toggleSettings, autostart, autostartBusy, autostartError, loadAutostart, changeAutostart,
    trustBusy: trust.busy, trustError: trust.error, toggleTrust: trust.toggle, trustSummary,
    conflictSupported, serverTools,
    syncBusy: sync.busy, requestSync, requestSyncAll,
    groupSync: computed(() => sync.result.value?.scope === 'group' ? sync.result.value : null),
    allSync: computed(() => sync.result.value?.scope === 'all' ? sync.result.value : null),
    groupSyncError: computed(() => sync.error.value?.scope === 'group' ? sync.error.value.text : ''),
    allSyncError: computed(() => sync.error.value?.scope === 'all' ? sync.error.value.text : ''),
    conflictState, conflictBusy: conflictHit.busy, conflictError: conflictHit.error, resolutions, resolveConflict,
    removalState: removal.state, removalError: removal.error, removalNote: removal.note,
    removalAsking: removal.asking,
    removalBusy: computed(() => removal.busy),
    askRemoval, retryRemoval, cancelRemoval, confirmDelete,
    blocked: computed(() => scenario.value !== 'normal'), group: computed(() => groups.value.find(g => g.id === pageState.value.group)),
    time: t => new Date(t).toLocaleTimeString('zh-CN', { hour12: false }) };
} }).mount('#app');
