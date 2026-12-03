// 冲突列表：按组读取未解决的冲突，并提交保留本机/远端/两者的处理决定。
import { ref } from 'vue';

/** 冲突按组列出与处理；冲突 ID 与其他 ID 一样需要 URL 编码。 */
export const conflictsPath = group => `/conflicts/${encodeURIComponent(group)}`;
export const resolvePath = (group, conflictId) =>
  `/conflicts/${encodeURIComponent(group)}/${encodeURIComponent(conflictId)}/resolve`;

/** 接口接受的三种处理方式，顺序与页面呈现一致。 */
export const resolutions = [
  { choice: 'keep-local', label: '保留本机版本' },
  { choice: 'keep-remote', label: '保留远端版本' },
  { choice: 'keep-both', label: '两者都保留' }
];

const coded = code => Object.assign(new Error(), { code });
const malformed = () => Object.assign(new Error('冲突列表格式异常'), { code: 'unavailable' });

/**
 * 冲突行里的路径和发现时间正是用户据以判断的依据，两者都不设默认值。
 * 时间戳无法解析时显示「时间未知」，不冒充「刚刚」。
 */
export function conflictStamp(detectedAt) {
  const stamp = new Date(detectedAt);
  if (!detectedAt || Number.isNaN(stamp.getTime())) return '时间未知';
  return stamp.toLocaleString('zh-CN', { hour12: false });
}

export function conflictRows(result, group) {
  if (!result || result.group !== group || !Array.isArray(result.conflicts)) throw malformed();
  return result.conflicts.map(conflict => {
    if (!conflict || typeof conflict.id !== 'string' || typeof conflict.path !== 'string') throw malformed();
    return { ...conflict, detected: conflictStamp(conflict.detectedAt) };
  });
}

/** 读取一个组未解决的冲突。该接口要求空的文本请求体。 */
export async function readConflicts(api, group) {
  const response = await api(conflictsPath(group), '');
  if (response.status === 401) throw coded('locked');
  if (response.status === 404) throw coded('notFound');
  if (!response.ok) throw coded('unavailable');
  let payload;
  try { payload = await response.json(); } catch { throw malformed(); }
  return conflictRows(payload, group);
}

/**
 * 提交一条处理决定，并返回服务端回传的列表。
 * 已处理的冲突之所以从页面消失，是因为它已不在回复里。
 */
export async function writeResolution(api, group, conflictId, choice) {
  const response = await api(resolvePath(group, conflictId), choice);
  if (response.status === 401) throw coded('locked');
  if (response.status === 404) throw coded('notFound');
  if (response.status === 400 || response.status === 415) throw coded('rejected');
  if (!response.ok) throw coded('unavailable');
  let payload;
  try { payload = await response.json(); } catch { throw malformed(); }
  return conflictRows(payload, group);
}

/**
 * 当前组未解决的冲突，阶段与过期处理与设备列表一致：
 * 刷新失败时保留上一次真实列表并标明是旧数据；返回 404 的组视为已删除，而不是空列表。
 */
export function conflictPage(read, now, changed = () => {}, resolve = null) {
  const empty = { group: null, rows: [], phase: 'idle', updated: null };
  const cache = new Map();
  let state = empty;
  let revision = 0;
  let pending = null;
  function publish(next) { state = next; changed(next); }
  return {
    get state() { return state; },
    /** 正在处理的那条冲突 ID，没有则为 null。同一时刻只允许处理一条。 */
    get resolving() { return pending; },
    conceal() { ++revision; publish(empty); },
    clear() {
      ++revision;
      cache.clear();
      publish(empty);
    },
    async select(group) {
      if (!group) { ++revision; publish(empty); return; }
      const request = ++revision;
      const previous = cache.get(group) ?? empty;
      publish({ ...previous, group, phase: 'loading' });
      try {
        const rows = await read(group);
        if (request !== revision) return;
        const next = { group, rows, phase: 'ready', updated: now() };
        cache.set(group, next);
        publish(next);
      } catch (error) {
        if (request !== revision) return;
        if (error.code === 'deleted') {
          cache.delete(group);
          publish({ ...empty, group, phase: 'deleted' });
          return;
        }
        if (error.code !== 'unavailable') throw error;
        publish({ ...previous, group, phase: previous.updated === null ? 'failed' : 'stale' });
      }
    },
    /**
     * 处理一条冲突，并用回复替换整个列表。可能的 outcome：
     * 'resolved' | 'failed' | 'rejected' | 'locked' | 'notFound' | 'deleted' | 'busy' | 'ignored'。
     */
    async resolveConflict(conflictId, choice) {
      const group = state.group;
      if (!resolve || !group || !state.rows.some(row => row.id === conflictId)) return { outcome: 'ignored' };
      if (pending !== null) return { outcome: 'busy' };
      const restore = state;
      const request = ++revision;
      pending = conflictId;
      try {
        const rows = await resolve(group, conflictId, choice);
        if (request !== revision) return { outcome: 'discarded' };
        const next = { group, rows, phase: 'ready', updated: now() };
        cache.set(group, next);
        publish(next);
        return { outcome: 'resolved' };
      } catch (error) {
        if (request !== revision) return { outcome: 'discarded' };
        if (error?.code === 'locked') return { outcome: 'locked' };
        if (error?.code === 'deleted') {
          cache.delete(group);
          publish({ ...empty, group, phase: 'deleted' });
          return { outcome: 'deleted' };
        }
        // 处理操作取消了正在进行的一次读取，那次读取不会再落地。
        if (restore.phase === 'loading')
          publish({ ...restore, phase: restore.updated === null ? 'failed' : 'stale' });
        if (error?.code === 'notFound') return { outcome: 'notFound' };
        if (error?.code === 'rejected') return { outcome: 'rejected' };
        return { outcome: 'failed' };
      } finally {
        pending = null;
      }
    }
  };
}

const resolveFailed = path => `未能保存对「${path}」的处理结果，冲突列表仍是上次读取的状态。请刷新冲突列表确认。`;
const resolveUnknown = path => `未找到「${path}」这个冲突（可能已处理或该组已删除）。请刷新冲突列表。`;
const resolveBusy = path => `另一个冲突的处理正在保存，请等它完成后再处理「${path}」。`;

/**
 * 整个冲突列表共用一个处理控件：同一时刻只允许一次写入，
 * 所以正在保存的行会被禁用，点击别处会得到文字说明而不是排队。
 * `error` 保留最后一次拒绝原因，供 role="alert" 播报。
 */
export function conflictControl(page) {
  const busy = ref(null);
  const error = ref(null);
  function clear() { busy.value = null; error.value = null; }
  async function resolve(row, choice) {
    if (busy.value !== null) { error.value = { id: row.id, text: resolveBusy(row.path) }; return; }
    busy.value = row.id;
    error.value = null;
    let outcome;
    try {
      ({ outcome } = await page.resolveConflict(row.id, choice));
    } catch {
      outcome = 'failed';
    }
    busy.value = null;
    if (outcome === 'resolved') return;
    if (outcome === 'notFound') error.value = { id: row.id, text: resolveUnknown(row.path) };
    else if (outcome === 'rejected') error.value = { id: row.id, text: `本机服务未接受对「${row.path}」的处理方式。` };
    else if (outcome === 'busy') error.value = { id: row.id, text: resolveBusy(row.path) };
    else if (outcome !== 'locked' && outcome !== 'deleted') error.value = { id: row.id, text: resolveFailed(row.path) };
  }
  return { busy, error, resolve, clear };
}
