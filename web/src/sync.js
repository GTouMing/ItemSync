// 手动同步：调用单组或全部同步接口，并把返回的计数如实汇总成文字。
import { ref } from 'vue';

/**
 * 手动同步按每个被检查的组返回一个计数对象：
 * {pulled, deleted, conflicts, pendingPush}。回复里没有组 ID，
 * 所以计数只按总量报告，绝不归到某个具名组上。
 */
const malformed = () => Object.assign(new Error('同步结果格式异常'), { code: 'unavailable' });
const coded = code => Object.assign(new Error(), { code });
const counts = ['pulled', 'deleted', 'conflicts', 'pendingPush'];
const isCount = value => Number.isInteger(value) && value >= 0;

export const syncPath = group => `/groups/${encodeURIComponent(group)}/sync`;
export const syncAllPath = '/sync/all';

/** 只保留四个计数，任何不是非负整数的值都拒绝。 */
export function syncCounters(value) {
  if (!Array.isArray(value)) throw malformed();
  return value.map(entry => {
    if (!entry || typeof entry !== 'object') throw malformed();
    const row = {};
    for (const key of counts) {
      if (!isCount(entry[key])) throw malformed();
      row[key] = entry[key];
    }
    return row;
  });
}

const labels = [['pulled', '拉取'], ['deleted', '删除'], ['conflicts', '冲突'], ['pendingPush', '待推送']];

/**
 * 把计数的合计数写成文字。回复是每次运行一个计数对象，不是每组一个，
 * 所以这里不说涉及多少个组。空数组表示没有可同步的变更；非空只按计数描述，
 * 永不宣称运行成功——有冲突或有待推送都不等于成功。
 */
export function syncSummary(list) {
  if (!Array.isArray(list)) throw malformed();
  if (list.length === 0) return '没有可同步的变更';
  const total = { pulled: 0, deleted: 0, conflicts: 0, pendingPush: 0 };
  for (const entry of list) for (const key of counts) total[key] += entry[key] ?? 0;
  const parts = labels.filter(([key]) => total[key] > 0).map(([key, label]) => `${label} ${total[key]} 项`);
  return parts.length ? parts.join('、') : '没有拉取、删除、冲突或待推送的变更';
}

/** 发送空文本请求体，两个同步接口都要求它。失败时抛出带 code 的错误。 */
export async function runSync(api, group) {
  const response = await api(group ? syncPath(group) : syncAllPath, '');
  if (response.status === 401) throw coded('locked');
  if (response.status === 404) throw coded('notFound');
  // 有删除请求在进行的组会拒绝同步；请求体无法解析时也一样。
  if (response.status === 409) throw coded('removing');
  if (response.status === 400 || response.status === 415) throw coded('rejected');
  // 只能启动运行、无法等待结果的平台会返回 202 且不带计数。
  // 那表示请求已被接受，而不是结果，因此按接受处理，不能当作零计数。
  if (response.status === 202) throw coded('accepted');
  if (!response.ok) throw coded('unavailable');
  let payload;
  try { payload = await response.json(); } catch { throw malformed(); }
  return syncCounters(payload);
}

const refused = {
  locked: '管理界面已锁定，未执行同步。',
  notFound: '未找到该同步组，可能已被删除。请重新读取同步组列表。',
  removing: '该组有一个删除请求正在进行，未同步。请先完成或取消删除。',
  rejected: '本机服务未接受这次同步请求。',
  unavailable: '未能确认同步结果，请刷新设备列表确认实际状态。'
};

/** 该平台接受了同步请求但不返回计数时使用的文案。 */
export const acceptedText = '已请求同步，本平台不返回本次同步的计数。';

/**
 * 整个页面共用一次手动同步：记住正在进行的运行，避免第二个按钮并发同步；
 * 结果连同它所属的范围一起保存，避免把某组的计数显示在另一组上。
 */
export function syncControl({ sync, now = Date.now }) {
  const busy = ref(null);
  const result = ref(null);
  const error = ref(null);

  async function run(scope, group = null) {
    if (busy.value !== null) return { outcome: 'busy' };
    if (scope === 'group' && !group) return { outcome: 'ignored' };
    busy.value = scope;
    error.value = null;
    try {
      const list = await sync(scope === 'all' ? null : group);
      result.value = { scope, list, text: syncSummary(list), at: now() };
      return { outcome: 'done', list };
    } catch (cause) {
      // 已接受的运行既不是失败也不是结果，只说请求已经收下。
      if (cause?.code === 'accepted') {
        result.value = { scope, list: [], text: acceptedText, at: now(), accepted: true };
        return { outcome: 'done', accepted: true };
      }
      // 拒绝信息只显示在它自己那个按钮旁，看起来不会像另一范围的错误。
      error.value = { scope, text: refused[cause?.code] ?? refused.unavailable };
      return { outcome: cause?.code === 'locked' ? 'locked' : 'failed' };
    } finally {
      busy.value = null;
    }
  }

  /** 切换组时丢弃该组的计数；全部同步的结果仍然保留。 */
  function clearGroup() {
    if (result.value?.scope === 'group') result.value = null;
    if (error.value?.scope === 'group') error.value = null;
  }

  function clear() {
    busy.value = null;
    result.value = null;
    error.value = null;
  }

  return { busy, result, error, run, clearGroup, clear };
}
