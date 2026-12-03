// 设备列表的本机信任开关：同一时刻只允许一次写入，失败则回到保存前的显示。
import { ref } from 'vue';

const rejected = name => `未能保存「${name}」的本机信任状态，已恢复到保存前的显示。请刷新设备列表确认实际结果。`;
const unknown = name => `未找到「${name}」或它所在的同步组（可能是设备已删除）。本机信任状态未修改。请刷新设备列表。`;
const busyElsewhere = name => `另一台设备的本机信任状态正在保存，请等它完成后再改「${name}」。`;

/**
 * 整个设备列表共用一个信任控件。同一时刻只允许一次写入，
 * 第二次切换不可能与第一次竞争：正在保存的行其开关被禁用，
 * 点击别处会得到文字说明而不是排队。`error` 保留最后一次拒绝原因，
 * 供模板用 role="alert" 播报。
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
      // 显示服务端返回的结果，即使与用户所点的不同。
      const saved = page.state.rows.find(item => item.id === row.id);
      input.checked = saved ? saved.local : row.local;
      return;
    }
    // 其他所有结果都没有改动设备行，所以控件恢复为原来的值。
    input.checked = row.local;
    if (outcome === 'notFound') error.value = { id: row.id, text: unknown(row.name) };
    else if (outcome === 'failed' || outcome === 'ignored') error.value = { id: row.id, text: rejected(row.name) };
    else if (outcome === 'busy') error.value = { id: row.id, text: busyElsewhere(row.name) };
  }
  return { busy, error, toggle, clear };
}

/**
 * 用文字概括两个信任方向合起来的结果。绝不超出这两个读数所能支持的范围：
 * 读不到的对方保持「未知」，不会变成「未信任」。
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
