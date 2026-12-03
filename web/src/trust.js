import { ref } from 'vue';

const rejected = name => `未能保存「${name}」的本机信任状态，已恢复到保存前的显示。请刷新设备列表确认实际结果。`;
const unknown = name => `未找到「${name}」或它所在的同步组（可能是设备已删除）。本机信任状态未修改。请刷新设备列表。`;
const busyElsewhere = name => `另一台设备的本机信任状态正在保存，请等它完成后再改「${name}」。`;

/**
 * One trust control for the whole device list. Only one write may be in flight at a time, so a
 * second toggle can never race the first one: the row being saved has its switch disabled, and a
 * toggle attempted elsewhere is refused in words instead of being queued. `error` keeps the last
 * refusal so the template can announce it with role="alert".
 */
export function trustControl(page) {
  const busy = ref(null);
  const error = ref(null);
  function clear() { busy.value = null; error.value = null; }
  async function toggle(row, event) {
    const input = event.target;
    if (busy.value !== null) { input.checked = row.local; error.value = { id: row.id, text: busyElsewhere(row.name) }; return; }
    const wanted = input.checked;
    busy.value = row.id;
    error.value = null;
    let outcome;
    try {
      ({ outcome } = await page.setTrust(row.id, wanted));
    } catch {
      outcome = 'failed';
    }
    busy.value = null;
    if (outcome === 'saved') {
      // Show what the server returned, even if it differs from what was asked for.
      const saved = page.state.rows.find(item => item.id === row.id);
      input.checked = saved ? saved.local : row.local;
      return;
    }
    // Every other outcome left the rows untouched, so the control goes back to the old value.
    input.checked = row.local;
    if (outcome === 'notFound') error.value = { id: row.id, text: unknown(row.name) };
    else if (outcome === 'failed' || outcome === 'ignored') error.value = { id: row.id, text: rejected(row.name) };
    else if (outcome === 'busy') error.value = { id: row.id, text: busyElsewhere(row.name) };
  }
  return { busy, error, toggle, clear };
}

/**
 * What the two trust directions add up to, in words. Never claims more than the two readings
 * support: an unreadable peer stays unknown instead of becoming "not trusted".
 */
export function trustSummary(row, groupEnabled = true) {
  const peer = groupEnabled ? row.remote : '未知';
  if (row.local) {
    if (peer === '已信任') return '双方已信任';
    if (peer === '未信任') return '本机已信任，对方未信任本机';
    return '本机已信任，对方状态未知';
  }
  if (peer === '已信任') return '本机未信任，对方已信任本机';
  if (peer === '未信任') return '双方均未信任';
  return '本机未信任，对方状态未知';
}
