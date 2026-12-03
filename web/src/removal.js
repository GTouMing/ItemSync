// 删除同步组：先弹确认，确认后才冻结该组，再等本机服务允许删除时才真正删除。
import { ref } from 'vue';

/** 删除同步组要先经过移除状态，再发一次普通删除请求。 */
export const removalPath = group => `/groups/${encodeURIComponent(group)}/removal`;
export const deletePath = group => `/groups/${encodeURIComponent(group)}/delete`;

const states = ['NONE', 'WAITING', 'READY', 'SYNC_FAILED'];
const coded = code => Object.assign(new Error(), { code });
const malformed = () => Object.assign(new Error('删除状态格式异常'), { code: 'unavailable' });

/**
 * 发送 request 或 cancel，返回服务端给出的状态。
 * 四种已知状态以外的回复一律视为无法读取，不做猜测。
 */
export async function writeRemoval(api, group, action) {
  const response = await api(removalPath(group), action);
  if (response.status === 401) throw coded('locked');
  if (response.status === 404) throw coded('notFound');
  if (response.status === 400 || response.status === 415) throw coded('rejected');
  if (!response.ok) throw coded('unavailable');
  let payload;
  try { payload = await response.json(); } catch { throw malformed(); }
  if (!payload || !states.includes(payload.state)) throw malformed();
  return payload.state;
}

/**
 * 发送删除请求本身。只有 204 表示组已删除；409 是并发冲突，由调用方重试；
 * 其余回复都保持「未确认」，不谎称成功。
 */
export async function deleteGroup(api, group) {
  const response = await api(deletePath(group), '');
  if (response.status === 401) throw coded('locked');
  if (response.status === 404) throw coded('notFound');
  if (response.status === 409) throw coded('conflict');
  if (response.status === 400 || response.status === 415) throw coded('rejected');
  if (response.status !== 204) throw coded('unavailable');
}

const pause = ms => new Promise(done => setTimeout(done, ms));

const refused = {
  locked: '管理界面已锁定，删除请求未发出。',
  notFound: '未找到该同步组，可能已被删除。请重新读取同步组列表。',
  rejected: '本机服务未接受这次删除请求。',
  unavailable: '未能确认删除状态，请重新读取同步组列表确认。'
};

/**
 * 完整的两步删除集中在这里，界面只负责渲染状态：
 * 'idle' | 'requesting' | 'waiting' | 'ready' | 'failed' | 'lapsed' | 'refused' |
 * 'cancelling' | 'deleting' | 'deleted'。
 *
 * 只有 request 拿到 READY 才允许确认删除；WAITING 会反复请求（该接口幂等）直到
 * 服务端返回 READY；SYNC_FAILED 永不允许删除。删除请求返回 409 说明期间又开始了
 * 一次同步，于是重读一次状态、再重发一次请求，然后才报告结果。
 */
export function removalControl({ removal, remove, wait = () => pause(1500), onExpired = () => {} }) {
  const group = ref(null);
  const state = ref('idle');
  const error = ref(null);
  const note = ref(null);
  // 发送任何请求之前先弹的确认。冻结该组会让用户失去同步，
  // 所以必须等他回答之后才发生。
  const asking = ref(false);
  let token = 0;

  const busy = () => ['requesting', 'cancelling', 'deleting'].includes(state.value);

  function reset() {
    ++token;
    group.value = null;
    state.value = 'idle';
    error.value = null;
    note.value = null;
    asking.value = false;
  }

  function adopt(reply) {
    error.value = null;
    if (reply === 'READY') state.value = 'ready';
    else if (reply === 'WAITING') state.value = 'waiting';
    else if (reply === 'SYNC_FAILED') state.value = 'failed';
    else {
      // 请求得到 NONE，说明服务端根本没有保留这次删除请求。
      state.value = 'lapsed';
      error.value = '本机服务没有保留这次删除请求，未删除该组。请稍后重试。';
    }
    return reply;
  }

  function refuse(cause) {
    if (cause?.code === 'locked') { onExpired(); return 'locked'; }
    state.value = 'refused';
    error.value = refused[cause?.code] ?? refused.unavailable;
    return cause?.code === 'notFound' ? 'notFound' : 'refused';
  }

  async function poll(mine) {
    while (mine === token && state.value === 'waiting') {
      await wait();
      if (mine !== token || state.value !== 'waiting') return;
      let reply;
      try {
        reply = await removal(group.value, 'request');
      } catch (cause) {
        if (mine !== token) return;
        if (cause?.code === 'locked') { onExpired(); return; }
        // 该接口幂等，所以诚实的做法是如实告知，并继续重试。
        note.value = '暂时无法确认删除状态，正在重试。';
        continue;
      }
      if (mine !== token) return;
      note.value = null;
      if (reply === 'WAITING') continue;
      if (reply === 'READY') { state.value = 'ready'; return; }
      if (reply === 'SYNC_FAILED') { state.value = 'failed'; return; }
      adopt(reply);
      return;
    }
  }

  async function attempt(id, mine) {
    try {
      await remove(id);
    } catch (cause) {
      if (mine !== token) return 'discarded';
      const code = cause?.code;
      if (code === 'conflict') return 'conflict';
      if (code === 'locked') { onExpired(); return 'locked'; }
      if (code === 'notFound') { state.value = 'refused'; error.value = refused.notFound; return 'notFound'; }
      if (code === 'rejected') { state.value = 'refused'; error.value = refused.rejected; return 'rejected'; }
      state.value = 'ready';
      error.value = '未能确认删除结果，请重新读取同步组列表确认。';
      return 'unconfirmed';
    }
    if (mine !== token) return 'discarded';
    state.value = 'deleted';
    error.value = null;
    note.value = null;
    return 'deleted';
  }

  return {
    group, state, error, note, asking,
    get busy() { return busy(); },
    reset,
    /**
     * 只弹确认，不发任何请求。组照常同步，关掉确认也不会有任何代价。
     */
    ask(id) {
      if (busy() || !id) return { outcome: 'ignored' };
      ++token;
      group.value = id;
      state.value = 'idle';
      error.value = null;
      note.value = null;
      asking.value = true;
      return { outcome: 'asking' };
    },
    /** 关闭确认，不发任何请求。 */
    dismiss() {
      if (!asking.value) return { outcome: 'ignored' };
      reset();
      return { outcome: 'dismissed' };
    },
    /**
     * 界面即将离开，若服务端仍保留着删除请求就取消它：
     * 否则该组会被冻结，定时同步无人能收尾。仅尽力而为——
     * 取消没送达就交给服务端超时处理，页面不谎称已取消。
     */
    abandon() {
      const id = group.value;
      const held = id !== null && state.value !== 'idle' && state.value !== 'deleted';
      reset();
      if (held) Promise.resolve().then(() => removal(id, 'cancel')).catch(() => {});
    },
    /**
     * 第一步：用户已确认，此时才冻结该组，并向服务端询问能否删除。
     */
    async begin(id) {
      if (busy()) return { outcome: 'busy' };
      const mine = ++token;
      group.value = id;
      asking.value = false;
      state.value = 'requesting';
      error.value = null;
      note.value = null;
      let reply;
      try {
        reply = await removal(id, 'request');
      } catch (cause) {
        if (mine !== token) return { outcome: 'discarded' };
        return { outcome: refuse(cause) };
      }
      if (mine !== token) return { outcome: 'discarded' };
      adopt(reply);
      if (reply === 'WAITING') { poll(mine); return { outcome: 'waiting' }; }
      return { outcome: state.value };
    },
    /** 在尚未确认删除的任何状态下放弃这次删除。 */
    async cancel() {
      // 确认还开着的时候什么都没发出去，所以没有需要撤销的东西。
      if (asking.value) { reset(); return { outcome: 'dismissed' }; }
      if (state.value === 'idle' || busy()) return { outcome: 'ignored' };
      const id = group.value;
      const mine = ++token;
      state.value = 'cancelling';
      error.value = null;
      note.value = null;
      let reply;
      try {
        reply = await removal(id, 'cancel');
      } catch (cause) {
        if (mine !== token) return { outcome: 'discarded' };
        return { outcome: refuse(cause) };
      }
      if (mine !== token) return { outcome: 'discarded' };
      if (reply === 'NONE') { reset(); return { outcome: 'cancelled' }; }
      // 服务端仍保留着删除请求，面板不能假装已经取消。
      adopt(reply);
      note.value = '本机服务未取消这次删除请求。';
      return { outcome: 'pending' };
    },
    /** 第二步：只有确认 READY 才能删除；遇到 409 会重读一次并重试一次。 */
    async confirm() {
      if (state.value !== 'ready') return { outcome: 'ignored' };
      const id = group.value;
      const mine = token;
      state.value = 'deleting';
      error.value = null;
      note.value = null;
      const first = await attempt(id, mine);
      if (first !== 'conflict') return { outcome: first };
      let reply;
      try {
        reply = await removal(id, 'request');
      } catch (cause) {
        if (mine !== token) return { outcome: 'discarded' };
        return { outcome: refuse(cause) };
      }
      if (mine !== token) return { outcome: 'discarded' };
      adopt(reply);
      if (reply === 'WAITING') { poll(mine); return { outcome: 'waiting' }; }
      if (reply !== 'READY') return { outcome: state.value === 'failed' ? 'syncFailed' : 'lapsed' };
      const second = await attempt(id, mine);
      if (second !== 'conflict') return { outcome: second };
      state.value = 'ready';
      error.value = '删除时仍有一次同步正在结束，未删除该组。请稍后再确认删除。';
      return { outcome: 'conflict' };
    }
  };
}
