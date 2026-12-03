/** The trust route takes an 8-character group ID and a longer, URL-unsafe device ID. */
export function trustPath(group, deviceId) {
  return `/devices/${encodeURIComponent(group)}/${encodeURIComponent(deviceId)}/trust`;
}

const remoteTrust = { TRUSTED: '已信任', UNTRUSTED: '未信任', UNKNOWN: '未知' };
const malformed = () => Object.assign(new Error('设备列表格式异常'), { code: 'unavailable' });

/**
 * Turns one `/devices/{group}` or trust response into page rows. `local` is the honest
 * "本机信任" reading; `remote` keeps the peer's own answer, and an unrecognised or missing
 * value stays 未知 instead of being guessed.
 */
export function deviceRows(result, group) {
  if (!result || result.group !== group || !Array.isArray(result.devices)) throw malformed();
  return result.devices.map(d => ({ ...d, online: d.presence === 'ONLINE',
    local: d.locallyTrusted === true, remote: remoteTrust[d.remoteTrust] ?? '未知' }));
}

/**
 * POSTs one device's local trust and returns the refreshed rows the server sent back.
 * Throws a coded error so the caller can tell the outcomes apart: 'locked' (401),
 * 'notFound' (404), 'unavailable' (network, other statuses, unreadable body).
 */
export async function writeTrust(api, group, deviceId, trusted) {
  const response = await api(trustPath(group, deviceId), String(trusted));
  if (response.status === 401) throw Object.assign(new Error(), { code: 'locked' });
  if (response.status === 404) throw Object.assign(new Error(), { code: 'notFound' });
  if (!response.ok) throw Object.assign(new Error(), { code: 'unavailable' });
  let result;
  try { result = await response.json(); } catch { throw malformed(); }
  return deviceRows(result, group);
}

export function devicePage(read, now, changed = () => {}, write = null) {
  const empty = { group: null, rows: [], phase: 'idle', updated: null };
  const cache = new Map();
  let state = empty;
  let revision = 0;
  let pending = null;
  function publish(next) { state = next; changed(next); }
  return {
    get state() { return state; },
    /** The device ID of the trust write in flight, or null. Reads must not run during one. */
    get writing() { return pending; },
    conceal() {
      ++revision;
      publish(empty);
    },
    clear() {
      ++revision;
      cache.clear();
      publish(empty);
    },
    async select(group) {
      const request = ++revision;
      const previous = cache.get(group) ?? empty;
      publish({ ...previous, group, phase: 'loading' });
      if (!group) { publish(empty); return; }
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
     * Writes one device's local trust and, on success, replaces the rows of the selected group
     * with the list the server returned (so the peer's trust refreshes too). Outcomes:
     * 'saved' | 'failed' | 'locked' | 'notFound' | 'deleted' | 'busy' | 'discarded' | 'ignored'.
     * Nothing is published unless the rows really came back from the server, so a refused write
     * keeps the last successful result and lets the caller put its control back.
     */
    async setTrust(deviceId, trusted) {
      const group = state.group;
      if (!write || !group || !state.rows.some(row => row.id === deviceId)) return { outcome: 'ignored' };
      if (pending !== null) return { outcome: 'busy' };
      const restore = state;
      const request = ++revision;
      pending = deviceId;
      try {
        const rows = await write(group, deviceId, trusted);
        if (request !== revision) return { outcome: 'discarded' };
        const next = { group, rows, phase: 'ready', updated: now() };
        cache.set(group, next);
        publish(next);
        return { outcome: 'saved' };
      } catch (error) {
        if (request !== revision) return { outcome: 'discarded' };
        if (error?.code === 'locked') return { outcome: 'locked' };
        if (error?.code === 'deleted') {
          cache.delete(group);
          publish({ ...empty, group, phase: 'deleted' });
          return { outcome: 'deleted' };
        }
        // The write cancelled a read that was already running, so that read never lands:
        // say so instead of leaving the list on "正在读取设备列表…".
        if (restore.phase === 'loading')
          publish({ ...restore, phase: restore.updated === null ? 'failed' : 'stale' });
        if (error?.code === 'notFound') return { outcome: 'notFound' };
        return { outcome: 'failed' };
      } finally {
        pending = null;
      }
    }
  };
}
