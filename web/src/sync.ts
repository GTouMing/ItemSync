/**
 * 手动同步逻辑：调用单组或全部同步接口，并把返回的计数如实汇总成文字。
 *
 * 本模块只负责同步请求的协议校验、错误码映射与页面级并发控制，不直接持有 Vue 组件的本地状态。
 * 所有接口调用都通过注入的 `api(path, body)` 函数完成，便于单元测试用确定性响应桩验证各失败分支。
 * 界面侧由 `syncControl` 维护“同一时刻只允许一次同步”的互斥状态，避免多个按钮并发触发。
 */

import { ref } from 'vue';
import type { SyncCounters } from './types/management.ts';

/**
 * 手动同步按每个被检查的组返回一个计数对象：
 * {pulled, deleted, conflicts, pendingPush}。回复里没有组 ID，
 * 所以计数只按总量报告，绝不归到某个具名组上。
 */
type CodedError = Error & { code?: string };
type SyncApi = (path: string, body: string) => Promise<Response>;
type SyncScope = 'group' | 'all';

/** 构造携带业务错误码的异常，供状态层映射为具体提示文案。 */
const malformed = (): CodedError =>
  Object.assign(new Error('同步结果格式异常'), { code: 'unavailable' });
const coded = (code: string): CodedError => Object.assign(new Error(), { code });

/** 后端协议规定的四个计数键；缺少任一键或值非法都视为格式异常。 */
const counts = ['pulled', 'deleted', 'conflicts', 'pendingPush'] as const;
const isCount = (value: unknown): value is number =>
  Number.isInteger(value) && (value as number) >= 0;

/** 指定组同步接口路径：组 ID 经过 URL 编码后拼接在 `/groups` 下。 */
export const syncPath = (group: string): string => `/groups/${encodeURIComponent(group)}/sync`;

/** 全部同步接口路径：后端只对已启用组执行同步，停用组不会出现在结果中。 */
export const syncAllPath = '/sync/all';

/**
 * 校验并规范化同步计数列表。
 *
 * 后端返回形如 [{ pulled, deleted, conflicts, pendingPush }] 的数组；这里只保留契约定义的
 * 四个计数键，拒绝缺少字段、负数、小数或非数组响应，防止“解析成功但数据错误”的静默问题。
 * 任何不符合格式的输入都抛出 unavailable 错误码，由页面提示刷新确认结果。
 */
export function syncCounters(value: unknown): SyncCounters[] {
  if (!Array.isArray(value)) throw malformed();
  return value.map((entry) => {
    if (!entry || typeof entry !== 'object') throw malformed();
    const row = {} as SyncCounters;
    for (const key of counts) {
      const candidate = (entry as Record<string, unknown>)[key];
      if (!isCount(candidate)) throw malformed();
      row[key] = candidate;
    }
    return row;
  });
}

/** 计数键对应的中文标签，顺序与摘要输出顺序保持一致。 */
const labels: ReadonlyArray<readonly [keyof SyncCounters, string]> = [
  ['pulled', '拉取'],
  ['deleted', '删除'],
  ['conflicts', '冲突'],
  ['pendingPush', '待推送'],
];

/**
 * 把计数的合计数写成文字。回复是每次运行一个计数对象，不是每组一个，
 * 所以这里不说涉及多少个组。空数组表示没有可同步的变更；非空只按计数描述，
 * 永不宣称运行成功——有冲突或有待推送都不等于成功。
 */
export function syncSummary(list: unknown): string {
  if (!Array.isArray(list)) throw malformed();
  if (list.length === 0) return '没有可同步的变更';
  const total: SyncCounters = { pulled: 0, deleted: 0, conflicts: 0, pendingPush: 0 };
  for (const entry of list as Array<Partial<SyncCounters> | null | undefined>) {
    for (const key of counts) total[key] += entry?.[key] ?? 0;
  }
  const parts = labels
    .filter(([key]) => total[key] > 0)
    .map(([key, label]) => `${label} ${total[key]} 项`);
  return parts.length ? parts.join('、') : '没有拉取、删除、冲突或待推送的变更';
}

/** 发送空文本请求体，两个同步接口都要求它。失败时抛出带 code 的错误。 */
export async function runSync(api: SyncApi, group: string | null): Promise<SyncCounters[]> {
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
  let payload: unknown;
  try {
    payload = await response.json();
  } catch {
    throw malformed();
  }
  return syncCounters(payload);
}

/** 各类拒绝码对应的界面提示文案；文案面向用户，不包含内部错误码。 */
const refused: Record<string, string> = {
  locked: '管理界面已锁定，未执行同步。',
  notFound: '未找到该同步组，可能已被删除。请重新读取同步组列表。',
  removing: '该组有一个删除请求正在进行，未同步。请先完成或取消删除。',
  rejected: '本机服务未接受这次同步请求。',
  unavailable: '未能确认同步结果，请刷新设备列表确认实际状态。',
};

/** 该平台接受了同步请求但不返回计数时使用的文案。 */
export const acceptedText = '已请求同步，本平台不返回本次同步的计数。';

/** 单次同步结果在页面中的缓存结构：记录作用范围，避免跨组误显示。 */
interface SyncResult {
  scope: SyncScope;
  list: SyncCounters[];
  text: string;
  at: number;
  accepted?: boolean;
}

/** 同步错误与所属范围。 */
interface SyncError {
  scope: SyncScope;
  text: string;
}

/** `run` 的返回结果，使用判别联合让调用方按 outcome 分支处理。 */
type SyncOutcome =
  | { outcome: 'busy' }
  | { outcome: 'ignored' }
  | { outcome: 'done'; list?: SyncCounters[]; accepted?: boolean }
  | { outcome: 'failed' }
  | { outcome: 'locked' };

/**
 * 从捕获的未知异常中安全读取业务错误码。
 *
 * 与 `conflicts.ts` 中的同名辅助函数保持一致的收窄逻辑；
 * 该辅助函数独立放在模块内，避免为了几行检查在两个模块间新增运行时依赖。
 */
function errorCode(error: unknown): string | undefined {
  if (error && typeof error === 'object' && 'code' in error) {
    const code = (error as { code?: unknown }).code;
    return typeof code === 'string' ? code : undefined;
  }
  return undefined;
}

/**
 * 整个页面共用一次手动同步：记住正在进行的运行，避免第二个按钮并发同步；
 * 结果连同它所属的范围一起保存，避免把某组的计数显示在另一组上。
 *
 * 返回的响应式对象：
 * - busy：当前正在同步的范围（group / all），null 表示空闲；
 * - result：最近一次同步的计数与文案，附带作用范围与时间戳；
 * - error：最近一次拒绝的错误说明，附带作用范围，仅显示在触发它的按钮旁；
 * - run / clearGroup / clear：动作与状态清理方法，供页面按钮与切换组逻辑调用。
 *
 * `sync` 与 `now` 可注入，测试可精确控制异步完成时机与时间戳。
 */
export function syncControl({
  sync,
  now = Date.now,
}: {
  sync: (group: string | null) => Promise<SyncCounters[]>;
  now?: () => number;
}) {
  const busy = ref<SyncScope | null>(null);
  const result = ref<SyncResult | null>(null);
  const error = ref<SyncError | null>(null);

  /** 执行一次同步：先占位互斥标记，再调用接口并按结果或错误码写入页面状态。 */
  async function run(scope: SyncScope, group: string | null = null): Promise<SyncOutcome> {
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
      if (errorCode(cause) === 'accepted') {
        result.value = { scope, list: [], text: acceptedText, at: now(), accepted: true };
        return { outcome: 'done', accepted: true };
      }
      // 拒绝信息只显示在它自己那个按钮旁，看起来不会像另一范围的错误。
      const code = errorCode(cause);
      error.value = { scope, text: refused[code ?? ''] ?? refused.unavailable };
      return { outcome: code === 'locked' ? 'locked' : 'failed' };
    } finally {
      busy.value = null;
    }
  }

  /** 切换组时丢弃该组的计数；全部同步的结果仍然保留。 */
  function clearGroup(): void {
    if (result.value?.scope === 'group') result.value = null;
    if (error.value?.scope === 'group') error.value = null;
  }

  /** 完整清空同步面板的缓存状态，用于重新加载或离开页面。 */
  function clear(): void {
    busy.value = null;
    result.value = null;
    error.value = null;
  }

  return { busy, result, error, run, clearGroup, clear };
}

/*
 * 同步模块测试覆盖说明（见 test/sync-conflicts.test.js）：
 *
 * - 请求路径与空文本请求体：runSync 验证单组与全部同步两个接口；
 * - 状态码映射：401/404/409/400/415/202/500 分别映射到对应业务错误码；
 * - 计数校验：syncCounters 拒绝非数组、缺字段、负数与小数；
 * - 摘要文字：syncSummary 只描述计数，不宣称成功或可同步（空数组除外）；
 * - 并发控制：syncControl 覆盖互斥、作用域切换清理、拒绝提示与已接受响应。
 */
