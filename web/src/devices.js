// 设备列表：按组读取、校验响应格式并按组缓存最近一次成功结果。
/** 信任接口的路径：组 ID 是 8 位，设备 ID 更长且需要 URL 编码。 */
export function trustPath(group, deviceId) {
  return `/devices/${encodeURIComponent(group)}/${encodeURIComponent(deviceId)}/trust`;
}

const remoteTrust = { TRUSTED: '已信任', UNTRUSTED: '未信任', UNKNOWN: '未知' };
const malformed = () => Object.assign(new Error('设备列表格式异常'), { code: 'unavailable' });

/**
 * 把一次 /devices/{group} 或信任写操作的结果转成页面行。`local` 是本机信任的
 * 如实读数；`remote` 保留对方的回答，无法识别或缺失时一律显示「未知」，不做猜测。
 */
export function deviceRows(result, group) {
  if (!result || result.group !== group || !Array.isArray(result.devices)) throw malformed();
  return result.devices.map(d => ({ ...d, online: d.presence === 'ONLINE',
    local: d.locallyTrusted === true, remote: remoteTrust[d.remoteTrust] ?? '未知' }));
}

/**
 * 写入一台设备的本机信任，并返回服务端回传的最新设备行。
 * 抛出带 code 的错误，便于调用方区分结果：'locked'（401）、
 * 'notFound'（404）、'unavailable'（网络异常、其他状态码、响应无法解析）。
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
    /** 正在写入信任的设备 ID，没有则为 null。写入期间不读取设备列表。 */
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
     * 写入一台设备的本机信任，成功后用服务端回传的列表替换当前组的行
     * （同时也刷新了对方的信任状态）。可能的 outcome：
     * 'saved' | 'failed' | 'locked' | 'notFound' | 'deleted' | 'busy' | 'discarded' | 'ignored'。
     * 只有真的取回服务端数据才发布新状态，所以被拒绝的写入会保留上一次成功结果，
     * 让调用方把控件恢复原状。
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
        // 写入取消了正在进行的一次读取，那次读取不会再落地：
        // 如实说明，而不是把列表一直停在「正在读取设备列表…」。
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
