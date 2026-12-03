import { createApp, ref, shallowRef, computed, onMounted, onUnmounted } from 'vue';
import { Layers, Folder, Monitor, Smartphone, Laptop, RefreshCw, ArrowLeft, Plus, LogIn, Network, ShieldCheck } from '@lucide/vue';
import { render } from './page.html';
import { devicePage } from './devices.js';
import { trustControl, trustSummary } from './trust.js';
import { sampleGroups, sampleDevices } from './fixtures.js';
import './style.css';

createApp({ render, components: { Layers, Folder, Monitor, Smartphone, Laptop, RefreshCw, ArrowLeft, Plus, LogIn, Network, ShieldCheck }, setup() {
  const groups = ref([...sampleGroups]);
  const scenario = ref('normal');
  const form = ref('');
  const name = ref('');
  const groupId = ref('');
  const error = ref('');
  const savedGroup = ref(null);
  const pageState = shallowRef();
  // The preview keeps trust changes in memory only: nothing leaves the page.
  const localTrust = new Map();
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
  const group = computed(() => groups.value.find(g => g.id === pageState.value.group));
  const blocked = computed(() => ['uncertain', 'locked', 'setup'].includes(scenario.value));
  function select(id) { form.value = ''; trust.clear(); return page.select(id); }
  function refresh() { if (group.value && !blocked.value && !form.value) return page.select(group.value.id); }
  function changeScenario(next) {
    const wasBlocked = blocked.value;
    const current = page.state.group;
    form.value = '';
    scenario.value = next;
    if (blocked.value) {
      if (next !== 'uncertain') savedGroup.value = null;
      else if (!wasBlocked) savedGroup.value = current;
      page.clear();
    } else if (next === 'empty') {
      groups.value = []; savedGroup.value = null; page.clear();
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
  onUnmounted(() => { clearInterval(timer); document.removeEventListener('visibilitychange', visibility); page.clear(); });
  return { live: false, groups, scenario, group, pageState, blocked, form, name, groupId, error, select, refresh, changeScenario, enter, begin, add,
    trustBusy: trust.busy, trustError: trust.error, toggleTrust: trust.toggle, trustSummary,
    // The preview has no server, so every platform reports a writable trust switch.
    trustUnsupported: false,
    time: stamp => new Date(stamp).toLocaleTimeString('zh-CN', { hour12: false }) };
} }).mount('#app');
