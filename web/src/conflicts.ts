/**
 * 冲突列表与裁决逻辑。
 *
 * 本模块包含三部分职责：
 * 1. 将接口返回的冲突 JSON 校验成页面可直接渲染的行数据，并把发现时间格式化为本地文本。
 * 2. 对单组冲突读取与裁决提交接口做状态码到业务错误码的映射。
 * 3. `conflictPage` / `conflictControl` 提供页面级缓存、请求竞态丢弃与单次裁决互斥控制。
 *
 * 与 `sync.ts` 一样，请求函数通过注入获得，单元测试无需启动网络即可覆盖全部错误分支。
 *
 * 错误码约定（由 readConflicts / writeResolution 抛出）：
 * - locked：401，管理界面会话失效，状态层应回到锁定界面；
 * - notFound：404，目标组或冲突已不存在；
 * - rejected：400/415，后端不接受所选裁决选项；
 * - unavailable：其它非 2xx 或响应 JSON 格式不符合契约。
 *
 * 页面状态约定：
 * - 刷新失败时保留上一次成功数据并标记 `stale`，避免把网络故障伪装成“没有冲突”；
 * - 404 组视为已删除（`deleted`），清空该组缓存；
 * - 同一时刻只允许读取或提交一个冲突，避免并发响应覆盖更新的状态。
 */

import { ref } from 'vue';
import type { ConflictChoice, ConflictRow } from './types/management.ts';

/** 冲突接口函数类型：path 为目标路由，body 为文本请求体。 */
type ConflictApi = (path: string, body: string) => Promise<Response>;

/** 带业务错误码的异常。 */
type CodedError = Error & { code?: string };

/** 冲突页面阶段：idle 初始、loading 读取中、ready 已就绪、stale 旧数据、deleted 组已删除。 */
type ConflictPhase = 'idle' | 'loading' | 'ready' | 'failed' | 'stale' | 'deleted';

/** 冲突页面当前快照。 */
interface ConflictPageState {
  group: string | null;
  rows: ConflictRow[];
  phase: ConflictPhase;
  updated: number | null;
}

/**
 * 生成目标组未解决冲突列表路由。
 *
 * 组 ID 来自用户输入或后端返回值，统一经过 encodeURIComponent 编码，
 * 防止特殊字符破坏路径结构或与后续 `/resolve` 子路由冲突。
 */
export const conflictsPath = (group: string): string => `/conflicts/${encodeURIComponent(group)}`;

/**
 * 生成单条冲突裁决路由。
 *
 * 冲突 ID 可能包含空格或斜杠等字符，同样逐段编码，保证与 Dart 端路径参数规则一致。
 */
export const resolvePath = (group: string, conflictId: string): string =>
  `/conflicts/${encodeURIComponent(group)}/${encodeURIComponent(conflictId)}/resolve`;

/** 接口接受的三种处理方式，顺序与页面呈现一致。 */
export const resolutions: ReadonlyArray<{ choice: ConflictChoice; label: string }> = [
  { choice: 'keep-local', label: '保留本机版本' },
  { choice: 'keep-remote', label: '保留远端版本' },
  { choice: 'keep-both', label: '两者都保留' },
];

/** 构造业务错误码异常，供状态层与表单层识别。 */
const coded = (code: string): CodedError => Object.assign(new Error(), { code });
const malformed = (): CodedError =>
  Object.assign(new Error('冲突列表格式异常'), { code: 'unavailable' });

/**
 * 从 catch 到的未知异常中读取字符串错误码。
 *
 * TypeScript 4.4+ 的 catch 变量类型为 unknown，不能直接访问 `.code`；
 * 这里通过属性存在检查安全收窄，避免为错误对象引入全局 any 或断言链。
 */
function errorCode(error: unknown): string | undefined {
  if (error && typeof error === 'object' && 'code' in error) {
    const code = (error as { code?: unknown }).code;
    return typeof code === 'string' ? code : undefined;
  }
  return undefined;
}

/**
 * 冲突行里的路径和发现时间正是用户据以判断的依据，两者都不设默认值。
 * 时间戳无法解析时显示「时间未知」，不冒充「刚刚」。
 */
export function conflictStamp(detectedAt: string | null | undefined): string {
  if (!detectedAt) return '时间未知';
  const stamp = new Date(detectedAt);
  if (Number.isNaN(stamp.getTime())) return '时间未知';
  return stamp.toLocaleString('zh-CN', { hour12: false });
}

/**
 * 校验并规范化冲突列表响应，确保返回的每一行都属于当前请求的同步组。
 *
 * 契约要求响应必须包含与请求一致的 `group` 字段与 `conflicts` 数组，且每个条目至少
 * 具备字符串类型的 `id` 与 `path`。任一条件不满足都抛出 unavailable 错误码，
 * 让页面显示失败提示而不是渲染不完整或串组的数据；同时为每行补充格式化后的 `detected`。
 */
export function conflictRows(
  result: unknown,
  group: string
): Array<ConflictRow & { detected: string }> {
  if (!result || typeof result !== 'object') throw malformed();
  const payload = result as { group?: unknown; conflicts?: unknown };
  if (payload.group !== group || !Array.isArray(payload.conflicts)) throw malformed();
  return payload.conflicts.map((raw) => {
    if (!raw || typeof raw !== 'object') throw malformed();
    const conflict = raw as Partial<ConflictRow>;
    if (typeof conflict.id !== 'string' || typeof conflict.path !== 'string') throw malformed();
    return { ...(conflict as ConflictRow), detected: conflictStamp(conflict.detectedAt) };
  });
}

/** 读取一个组未解决的冲突。该接口要求空的文本请求体。 */
export async function readConflicts(
  api: ConflictApi,
  group: string
): Promise<Array<ConflictRow & { detected: string }>> {
  const response = await api(conflictsPath(group), '');
  if (response.status === 401) throw coded('locked');
  if (response.status === 404) throw coded('notFound');
  if (!response.ok) throw coded('unavailable');
  let payload: unknown;
  try {
    payload = await response.json();
  } catch {
    throw malformed();
  }
  return conflictRows(payload, group);
}

/**
 * 提交一条处理决定，并返回服务端回传的列表。
 * 已处理的冲突之所以从页面消失，是因为它已不在回复里。
 */
export async function writeResolution(
  api: ConflictApi,
  group: string,
  conflictId: string,
  choice: ConflictChoice
): Promise<Array<ConflictRow & { detected: string }>> {
  const response = await api(resolvePath(group, conflictId), choice);
  if (response.status === 401) throw coded('locked');
  if (response.status === 404) throw coded('notFound');
  if (response.status === 400 || response.status === 415) throw coded('rejected');
  if (!response.ok) throw coded('unavailable');
  let payload: unknown;
  try {
    payload = await response.json();
  } catch {
    throw malformed();
  }
  return conflictRows(payload, group);
}

/**
 * 创建页面级冲突缓存与裁决控制器。
 *
 * 设计目标：
 * 1. **按组缓存**：每个组保留上一次成功列表与更新时间，切换组后能立即展示旧数据并标记 stale；
 * 2. **竞态处理**：每次读取/裁决都递增 revision，过期响应直接丢弃，不覆盖更新后的状态；
 * 3. **裁决互斥**：同一时刻只允许一条冲突处于提交状态，重复点击会返回 busy 而不是排队；
 * 4. **失败保真**：读取失败保留上次真实列表；404 组标记 deleted，清空列表；
 * 5. **可测试性**：read、resolve、now 与 changed 都通过参数注入，便于单元测试构造确定性时序。
 */
export function conflictPage(
  read: (group: string) => Promise<Array<ConflictRow & { detected: string }>>,
  now: () => number,
  changed: (state: ConflictPageState) => void = () => {},
  resolve:
    | ((group: string, conflictId: string, choice: ConflictChoice) => Promise<ConflictRow[]>)
    | null = null
) {
  const empty: ConflictPageState = { group: null, rows: [], phase: 'idle', updated: null };
  const cache = new Map<string, ConflictPageState>();
  let state: ConflictPageState = empty;
  let revision = 0;
  let pending: string | null = null;

  /** 发布新状态：同时更新内部快照并通知订阅者（如有）。 */
  function publish(next: ConflictPageState): void {
    state = next;
    changed(next);
  }

  return {
    get state() {
      return state;
    },
    /** 正在处理的那条冲突 ID，没有则为 null。同一时刻只允许处理一条。 */
    get resolving() {
      return pending;
    },
    /** 隐藏当前列表但保留缓存，用于组件卸载等场景。 */
    conceal(): void {
      ++revision;
      publish(empty);
    },
    /** 清空缓存与当前状态。 */
    clear(): void {
      ++revision;
      cache.clear();
      publish(empty);
    },
    /**
     * 读取指定组冲突：使用 revision 计数丢弃过期响应，读取失败时保留上一次真实列表并标记 stale。
     * 收到 deleted 错误码时清除该组缓存并进入 deleted 阶段，而不是假装列表为空。
     */
    async select(group: string | null): Promise<void> {
      if (!group) {
        ++revision;
        publish(empty);
        return;
      }
      const request = ++revision;
      const previous = cache.get(group) ?? empty;
      publish({ ...previous, group, phase: 'loading' });
      try {
        const rows = await read(group);
        if (request !== revision) return;
        const next: ConflictPageState = { group, rows, phase: 'ready', updated: now() };
        cache.set(group, next);
        publish(next);
      } catch (error) {
        if (request !== revision) return;
        const code = errorCode(error);
        if (code === 'deleted') {
          cache.delete(group);
          publish({ ...empty, group, phase: 'deleted' });
          return;
        }
        if (code !== 'unavailable') throw error;
        publish({
          ...previous,
          group,
          phase: previous.updated === null ? 'failed' : 'stale',
        });
      }
    },
    /**
     * 处理一条冲突，并用回复替换整个列表。可能的 outcome：
     * 'resolved' | 'failed' | 'rejected' | 'locked' | 'notFound' | 'deleted' | 'busy' | 'ignored'。
     */
    async resolveConflict(
      conflictId: string,
      choice: ConflictChoice
    ): Promise<{ outcome: string }> {
      const group = state.group;
      if (!resolve || !group || !state.rows.some((row) => row.id === conflictId)) {
        return { outcome: 'ignored' };
      }
      if (pending !== null) return { outcome: 'busy' };
      const restore = state;
      const request = ++revision;
      pending = conflictId;
      try {
        const rows = await resolve(group, conflictId, choice);
        if (request !== revision) return { outcome: 'discarded' };
        const next: ConflictPageState = { group, rows, phase: 'ready', updated: now() };
        cache.set(group, next);
        publish(next);
        return { outcome: 'resolved' };
      } catch (error) {
        if (request !== revision) return { outcome: 'discarded' };
        const code = errorCode(error);
        if (code === 'locked') return { outcome: 'locked' };
        if (code === 'deleted') {
          cache.delete(group);
          publish({ ...empty, group, phase: 'deleted' });
          return { outcome: 'deleted' };
        }
        // 处理操作取消了正在进行的一次读取，那次读取不会再落地。
        if (restore.phase === 'loading') {
          publish({
            ...restore,
            phase: restore.updated === null ? 'failed' : 'stale',
          });
        }
        if (code === 'notFound') return { outcome: 'notFound' };
        if (code === 'rejected') return { outcome: 'rejected' };
        return { outcome: 'failed' };
      } finally {
        pending = null;
      }
    },
  };
}

/** 三种常见裁决失败情形对应的用户可读提示。 */
const resolveFailed = (path: string): string =>
  `未能保存对「${path}」的处理结果，冲突列表仍是上次读取的状态。请刷新冲突列表确认。`;
const resolveUnknown = (path: string): string =>
  `未找到「${path}」这个冲突（可能已处理或该组已删除）。请刷新冲突列表。`;
const resolveBusy = (path: string): string =>
  `另一个冲突的处理正在保存，请等它完成后再处理「${path}」。`;

/**
 * 整个冲突列表共用一个处理控件：同一时刻只允许一次写入。
 *
 * 正在保存的行会被禁用；如果用户仍点击别的行，会立即得到“另一个冲突正在保存”的提示，
 * 而不是静默排队。裁决返回不同 outcome 时映射为对应文案：
 * - resolved：成功，不显示错误；
 * - locked / deleted：由上层状态变化处理，不显示局部错误；
 * - notFound / rejected / busy / failed：写入 `error`，供 role="alert" 播报。
 */
export function conflictControl(page: ReturnType<typeof conflictPage>) {
  const busy = ref<string | null>(null);
  const error = ref<{ id: string; text: string } | null>(null);

  /** 清空当前正在处理的冲突与错误提示。 */
  function clear(): void {
    busy.value = null;
    error.value = null;
  }

  /** 对一行执行裁决；命中互斥标记时立即给出文案而不排队。 */
  async function resolve(row: ConflictRow, choice: ConflictChoice): Promise<void> {
    if (busy.value !== null) {
      error.value = { id: row.id, text: resolveBusy(row.path) };
      return;
    }
    busy.value = row.id;
    error.value = null;
    let outcome: string;
    try {
      ({ outcome } = await page.resolveConflict(row.id, choice));
    } catch {
      outcome = 'failed';
    }
    busy.value = null;
    if (outcome === 'resolved') return;
    if (outcome === 'notFound') {
      error.value = { id: row.id, text: resolveUnknown(row.path) };
    } else if (outcome === 'rejected') {
      error.value = { id: row.id, text: `本机服务未接受对「${row.path}」的处理方式。` };
    } else if (outcome === 'busy') {
      error.value = { id: row.id, text: resolveBusy(row.path) };
    } else if (outcome !== 'locked' && outcome !== 'deleted') {
      error.value = { id: row.id, text: resolveFailed(row.path) };
    }
  }

  return { busy, error, resolve, clear };
}

/*
 * 冲突模块测试覆盖说明（见 test/sync-conflicts.test.js）：
 *
 * - 路由生成：resolvePath 对包含斜杠与空格的冲突 ID 做逐段编码；
 * - 响应解析：conflictRows 拒绝串组响应、缺失字段与非法条目；
 * - 失败映射：读取与裁决接口的 401/404/400/415/500 分别映射到对应业务错误码；
 * - 状态机：conflictPage 覆盖读取竞态、404 删除、stale 旧数据与互斥裁决；
 * - 控件交互：conflictControl 验证同一时刻只能处理一条冲突及错误文案匹配。
 */
