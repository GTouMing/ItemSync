import { createApp, ref, shallowRef, computed, onMounted, onUnmounted } from 'vue';
import { Layers, Folder, Monitor, Smartphone, Laptop, RefreshCw, ArrowLeft, Plus, LogIn, Network, ShieldCheck, Play, Trash2 } from '@lucide/vue';
import { render } from './page.html';
import { devicePage } from './devices.js';
import { trustControl, trustSummary } from './trust.js';
import { syncControl } from './sync.js';
import { conflictPage, conflictControl, resolutions } from './conflicts.js';
import { removalControl } from './removal.js';
import { sampleGroups, sampleDevices, sampleConflicts } from './fixtures.js';
import './style.css';

createApp({ render, components: { Layers, Folder, Monitor, Smartphone, Laptop, RefreshCw, ArrowLeft, Plus, LogIn, Network, ShieldCheck, Play, Trash2 }, setup() {
  const groups = ref([...sampleGroups]);
  const scenario = ref('normal');
  const form = ref('');
  const name = ref('');
  const groupId = ref('');
  const error = ref('');
  const savedGroup = ref(null);
  const pageState = shallowRef();
  const conflictState = shallowRef();
  // The preview keeps every change in memory only: nothing leaves the page.
  const localTrust = new Map();
  const openConflicts = new Map(sampleGroups.map(g => [g.id, sampleConflicts(g.id)]));
  const removalStates = new Map();
  const rows = id => sampleDevices(id).map(d => ({ ...d, local: localTrust.get(`${id}/${d.id}`) ?? d.local }));
  const page = devicePage(async id => {
    if (scenario.value === 'failure') throw Object.assign(new Error('设备查询失败'), { code: 'unavailable' });
    return rows(id);
  }, Date.now, state => { pageState.value = state; }, async (id, deviceId, trusted) => {
    localTrust.set(`${id}/${deviceId}`, trusted);
    return rows(id);
  });
  pageState.value = page.state;
  const trust = trustControl(page);
  const conflicts = conflictPage(async id => openConflicts.get(id) ?? [], Date.now,
    state => { conflictState.value = state; }, async (id, conflictId) => {
      openConflicts.set(id, (openConflicts.get(id) ?? []).filter(c => c.id !== conflictId));
      return openConflicts.get(id) ?? [];
    });
  conflictState.value = conflicts.state;
  const conflictHit = conflictControl(conflicts);
  // A manual sync in the preview reports a fixed, plausible counter list; it never claims a run.
  const sync = syncControl({ sync: async group => group ? [{ pulled: 1, deleted: 0, conflicts: 1, pendingPush: 0 }] : [] });
  // The preview cannot freeze a real run, so the removal state is simulated per group.
  const removal = removalControl({
    removal: async (id, action) => {
      if (action === 'cancel') { removalStates.delete(id); return 'NONE'; }
      const next = removalStates.get(id) ?? 'READY';
      removalStates.set(id, next);
      return next;
    },
    remove: async id => { groups.value = groups.value.filter(g => g.id !== id); }
  });
  const group = computed(() => groups.value.find(g => g.id === pageState.value.group));
  const blocked = computed(() => ['uncertain', 'locked', 'setup'].includes(scenario.value));
  function select(id) {
    form.value = ''; trust.clear(); conflictHit.clear(); sync.clearGroup(); removal.reset();
    conflicts.select(id);
    return page.select(id);
  }
  function refresh() { if (group.value && !blocked.value && !form.value) return page.select(group.value.id); }
  function requestSync() {
    if (!group.value) return;
    return sync.run('group', group.value.id);
  }
  function requestSyncAll() { return sync.run('all'); }
  function resolveConflict(row, choice) { return conflictHit.resolve(row, choice); }
  function askRemoval() { if (group.value) return removal.begin(group.value.id); }
  function retryRemoval() { if (group.value) return removal.begin(group.value.id); }
  function cancelRemoval() { return removal.cancel(); }
  async function confirmDelete() {
    const id = removal.group.value;
    const { outcome } = await removal.confirm();
    if (outcome === 'deleted' && id) { conflicts.clear(); sync.clearGroup(); page.clear(); }
    else if (outcome === 'notFound' && id) { groups.value = groups.value.filter(g => g.id !== id); }
  }
  function changeScenario(next) {
    const wasBlocked = blocked.value;
    const current = page.state.group;
    form.value = '';
    scenario.value = next;
    if (blocked.value) {
      if (next !== 'uncertain') savedGroup.value = null;
      else if (!wasBlocked) savedGroup.value = current;
      page.clear(); conflicts.clear(); removal.reset();
    } else if (next === 'empty') {
      groups.value = []; savedGroup.value = null; page.clear(); conflicts.clear(); removal.reset();
    } else {
      if (!groups.value.length && !wasBlocked) groups.value = [...sampleGroups];
      if (wasBlocked && savedGroup.value) { select(savedGroup.value); savedGroup.value = null; }
      else refresh();
    }
  }
  function enter() {
    if (scenario.value === 'setup') { changeScenario('empty'); return; }
    changeScenario('normal');
  }
  function begin(mode) { form.value = mode; name.value = ''; groupId.value = ''; error.value = ''; }
  function add() {
    const label = name.value.trim();
    if (!label) { error.value = '请输入组名'; return; }
    let id = groupId.value.trim();
    if (form.value === 'create') {
      let n = 1; do { id = `demo${String(n++).padStart(4, '0')}`; } while (groups.value.some(g => g.id === id));
    }
    if (!/^[0-9a-z]{8}$/.test(id)) { error.value = '组 ID 须为 8 位小写字母或数字'; return; }
    if (groups.value.some(g => g.id === id)) { error.value = '本机已有该同步组'; return; }
    groups.value.push({ id, name: label, enabled: true });
    scenario.value = 'normal'; select(id);
  }
  let timer;
  function visibility() {
    clearInterval(timer);
    if (!document.hidden) { refresh(); timer = setInterval(refresh, 15000); }
  }
  onMounted(() => { document.addEventListener('visibilitychange', visibility); visibility(); });
  onUnmounted(() => {
    clearInterval(timer); document.removeEventListener('visibilitychange', visibility);
    page.clear(); conflicts.clear(); removal.abandon();
  });
  return { live: false, groups, scenario, group, pageState, blocked, form, name, groupId, error, select, refresh, changeScenario, enter, begin, add,
    trustBusy: trust.busy, trustError: trust.error, toggleTrust: trust.toggle, trustSummary,
    // The preview has no server, so every platform reports a writable trust switch.
    conflictSupported: true,
    // The preview simulates these routes in memory, so the surfaces are all present.
    serverTools: true,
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
    time: stamp => new Date(stamp).toLocaleTimeString('zh-CN', { hour12: false }) };
} }).mount('#app');
