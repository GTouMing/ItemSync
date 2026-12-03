import { ref } from 'vue';

/**
 * A manual sync answers with one counter object per group that was checked:
 * {pulled, deleted, conflicts, pendingPush}. There is no group ID in the reply, so the counters
 * are only ever reported in total, never attributed to a named group.
 */
const malformed = () => Object.assign(new Error('同步结果格式异常'), { code: 'unavailable' });
const coded = code => Object.assign(new Error(), { code });
const counts = ['pulled', 'deleted', 'conflicts', 'pendingPush'];
const isCount = value => Number.isInteger(value) && value >= 0;

export const syncPath = group => `/groups/${encodeURIComponent(group)}/sync`;
export const syncAllPath = '/sync/all';

/** Keeps only the four counters, and refuses anything that is not a whole, non-negative count. */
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
 * What the counters add up to, in words. The reply is one counter object per run, not per group,
 * so nothing here says how many groups were touched. An empty array means there was nothing to
 * sync; a non-empty one is described only by its counts, which never claim the run succeeded —
 * a conflict count or a pending push is not a success.
 */
export function syncSummary(list) {
  if (!Array.isArray(list)) throw malformed();
  if (list.length === 0) return '没有可同步的变更';
  const total = { pulled: 0, deleted: 0, conflicts: 0, pendingPush: 0 };
  for (const entry of list) for (const key of counts) total[key] += entry[key] ?? 0;
  const parts = labels.filter(([key]) => total[key] > 0).map(([key, label]) => `${label} ${total[key]} 项`);
  return parts.length ? parts.join('、') : '没有拉取、删除、冲突或待推送的变更';
}

/** POSTs an empty text body, which is what both sync routes expect. Throws coded errors. */
export async function runSync(api, group) {
  const response = await api(group ? syncPath(group) : syncAllPath, '');
  if (response.status === 401) throw coded('locked');
  if (response.status === 404) throw coded('notFound');
  // A group with a pending removal refuses to run, and so does a body the route will not parse.
  if (response.status === 409) throw coded('removing');
  if (response.status === 400 || response.status === 415) throw coded('rejected');
  // A platform that starts the run and cannot wait for it answers 202 with no counters.
  // That is an accepted request, not a result: report it as such rather than as zero counts.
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

/** The wording for a run this platform accepted but cannot report counters for. */
export const acceptedText = '已请求同步，本平台不返回本次同步的计数。';

/**
 * One manual sync for the whole page: the run being in flight is remembered so a second button
 * cannot start a parallel sync, and the result is kept with the scope it belongs to so a group's
 * counters are never shown on another group.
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
      // An accepted run is not a failure and not a result: say the request was taken.
      if (cause?.code === 'accepted') {
        result.value = { scope, list: [], text: acceptedText, at: now(), accepted: true };
        return { outcome: 'done', accepted: true };
      }
      // A refusal is reported where its own button is, so it never looks like the other scope's.
      error.value = { scope, text: refused[cause?.code] ?? refused.unavailable };
      return { outcome: cause?.code === 'locked' ? 'locked' : 'failed' };
    } finally {
      busy.value = null;
    }
  }

  /** Drops a group's counters when the selection moves on; an all-groups result still stands. */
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
