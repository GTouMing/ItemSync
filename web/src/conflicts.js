import { ref } from 'vue';

/** Conflicts are listed and resolved per group; the conflict ID is URL-encoded like any ID. */
export const conflictsPath = group => `/conflicts/${encodeURIComponent(group)}`;
export const resolvePath = (group, conflictId) =>
  `/conflicts/${encodeURIComponent(group)}/${encodeURIComponent(conflictId)}/resolve`;

/** The three resolutions the route accepts, in the order the page offers them. */
export const resolutions = [
  { choice: 'keep-local', label: '保留本机版本' },
  { choice: 'keep-remote', label: '保留远端版本' },
  { choice: 'keep-both', label: '两者都保留' }
];

const coded = code => Object.assign(new Error(), { code });
const malformed = () => Object.assign(new Error('冲突列表格式异常'), { code: 'unavailable' });

/**
 * One conflict row: the path and the moment it was detected are what the user decides on, so
 * neither is defaulted. An unreadable timestamp is reported as unknown instead of "now".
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

/** Reads the open conflicts of one group. The route takes an empty text body. */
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
 * POSTs one resolution and returns the list the server sent back, so a resolved conflict
 * disappears from the page only because it is gone from the reply.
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
 * The open conflicts of the selected group, with the same phase/stale machinery as the device
 * list: a failed refresh keeps the last real list and says it is old, and a group that answers
 * 404 is gone rather than empty.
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
    /** The conflict ID of the resolution in flight, or null. Only one may run at a time. */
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
     * Resolves one conflict and replaces the list from the reply. Outcomes:
     * 'resolved' | 'failed' | 'rejected' | 'locked' | 'notFound' | 'deleted' | 'busy' | 'ignored'.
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
        // The resolution cancelled a read that was running, so that read never lands.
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
 * One resolution control for the whole conflict list: only one write may be in flight, so the
 * row being saved is disabled and a second click elsewhere is refused in words. `error` keeps the
 * last refusal for role="alert".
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
