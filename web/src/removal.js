// 删除同步组：先弹确认，确认后直接向本机服务发起删除请求。
import { ref } from 'vue';

export const deletePath = group => `/groups/${encodeURIComponent(group)}/delete`;

const coded = code => Object.assign(new Error(), { code });

/**
 * 发送删除请求。只有 204 表示组已删除；409 表示该组正在同步中。
 */
export async function deleteGroup(api, group) {
  const response = await api(deletePath(group), '');
  if (response.status === 401) throw coded('locked');
  if (response.status === 404) throw coded('notFound');
  if (response.status === 409) throw coded('conflict');
  if (response.status === 400 || response.status === 415) throw coded('rejected');
  if (response.status !== 204) throw coded('unavailable');
}

const refused = {
  locked: '管理界面已锁定，删除请求未发出。',
  notFound: '未找到该同步组，可能已被删除。请重新读取同步组列表。',
  conflict: '该组正在同步中，请等待本次同步结束后再删除。',
  rejected: '本机服务未接受这次删除请求。',
  unavailable: '未能确认删除结果，请重新读取同步组列表确认。'
};

/**
 * 同步组删除状态机：'idle' | 'deleting' | 'refused' | 'deleted'。
 */
export function removalControl({ remove, onExpired = () => {} }) {
  const group = ref(null);
  const state = ref('idle');
  const error = ref(null);
  const note = ref(null);
  const asking = ref(false);
  let token = 0;

  const busy = () => state.value === 'deleting';

  function reset() {
    ++token;
    group.value = null;
    state.value = 'idle';
    error.value = null;
    note.value = null;
    asking.value = false;
  }

  return {
    group, state, error, note, asking,
    get busy() { return busy(); },
    reset,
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
    dismiss() {
      if (!asking.value) return { outcome: 'ignored' };
      reset();
      return { outcome: 'dismissed' };
    },
    abandon() {
      reset();
    },
    cancel() {
      if (busy()) return { outcome: 'ignored' };
      reset();
      return { outcome: 'dismissed' };
    },
    async confirm() {
      if (busy() || !group.value) return { outcome: 'ignored' };
      const id = group.value;
      const mine = ++token;
      asking.value = false;
      state.value = 'deleting';
      error.value = null;
      note.value = null;
      try {
        await remove(id);
      } catch (cause) {
        if (mine !== token) return { outcome: 'discarded' };
        const code = cause?.code;
        if (code === 'locked') { onExpired(); return { outcome: 'locked' }; }
        state.value = 'refused';
        error.value = refused[code] ?? refused.unavailable;
        return { outcome: code === 'notFound' || code === 'conflict' || code === 'rejected' ? code : 'unconfirmed' };
      }
      if (mine !== token) return { outcome: 'discarded' };
      state.value = 'deleted';
      return { outcome: 'deleted' };
    }
  };
}
