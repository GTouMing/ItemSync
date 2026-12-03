import { ref } from 'vue';

/** Deleting a group is gated on the removal state, then on a plain delete POST. */
export const removalPath = group => `/groups/${encodeURIComponent(group)}/removal`;
export const deletePath = group => `/groups/${encodeURIComponent(group)}/delete`;

const states = ['NONE', 'WAITING', 'READY', 'SYNC_FAILED'];
const coded = code => Object.assign(new Error(), { code });
const malformed = () => Object.assign(new Error('删除状态格式异常'), { code: 'unavailable' });

/**
 * POSTs "request" or "cancel" and returns the state the server reports. A reply that is not one
 * of the four documented states is treated as unreadable rather than guessed at.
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
 * POSTs the delete itself. Only 204 means the group is gone; a 409 is the race the caller
 * retries, and every other answer stays "unconfirmed" instead of claiming success.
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
 * The whole two-step deletion, kept in one place so the surface only renders states:
 * 'idle' | 'requesting' | 'waiting' | 'ready' | 'failed' | 'lapsed' | 'refused' |
 * 'cancelling' | 'deleting' | 'deleted'.
 *
 * READY from a "request" is the only way to reach the confirmation; WAITING keeps re-requesting
 * (the route is idempotent) until the server says READY; SYNC_FAILED never allows a delete. A 409
 * from the delete POST means a run began in between, so the state is re-read once and the POST is
 * repeated once before the outcome is reported.
 */
export function removalControl({ removal, remove, wait = () => pause(1500), onExpired = () => {} }) {
  const group = ref(null);
  const state = ref('idle');
  const error = ref(null);
  const note = ref(null);
  // The question asked before anything is sent. Freezing the group is what costs the user
  // their sync, so it must not happen until they have answered the question.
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
      // NONE in answer to a request means the server is not holding this removal at all.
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
        // The route is idempotent, so the honest move is to say so and keep asking.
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
     * Shows the question and nothing else. No request is sent, so the group keeps syncing and
     * dismissing the question costs the user nothing.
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
    /** Dismisses the question without having sent anything. */
    dismiss() {
      if (!asking.value) return { outcome: 'ignored' };
      reset();
      return { outcome: 'dismissed' };
    },
    /**
     * The surface is going away, so a removal the server still holds is cancelled: the group
     * would otherwise stay frozen for scheduled runs with no control left to finish it. Best
     * effort only — a cancel that never arrives is the server's timeout, not a page claim.
     */
    abandon() {
      const id = group.value;
      const held = id !== null && state.value !== 'idle' && state.value !== 'deleted';
      reset();
      if (held) Promise.resolve().then(() => removal(id, 'cancel')).catch(() => {});
    },
    /**
     * Step one: the user confirmed the question, so now the group is frozen and the server is
     * asked whether it may be deleted at all.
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
    /** Gives up on the removal in any state that has not confirmed a delete yet. */
    async cancel() {
      // Nothing was ever sent while the question was open, so there is nothing to undo.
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
      // The server is still holding the removal, so the panel must not pretend it was cancelled.
      adopt(reply);
      note.value = '本机服务未取消这次删除请求。';
      return { outcome: 'pending' };
    },
    /** Step two: only a confirmed READY may delete, and a 409 gets one more look and one retry. */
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
