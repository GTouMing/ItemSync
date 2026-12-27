<script setup lang="ts">
/**
 * 左侧同步组侧边栏组件。
 *
 * 展示全部同步组、当前选中项以及组数量上限提示（最多 5 个），并提供“同步全部”
 * “新建同步组”“加入已有组”三个入口。组件保持纯展示 + 事件触发，不直接发请求。
 *
 * Props:
 * - groups: 后端返回的同步组摘要列表
 * - selectedGroupId: 当前选中组 ID，用于高亮当前组
 * - busy: 请求进行中时禁用所有可交互按钮
 *
 * Emits:
 * - select(groupId): 用户点击某个同步组
 * - create: 打开新建同步组弹窗
 * - join: 打开加入已有同步组弹窗
 * - sync-all: 触发全部同步组手动同步
 */
import { Folder, Plus, LogIn, RefreshCw } from '@lucide/vue';
import type { GroupSummary } from '../types/management.ts';

const props = withDefaults(
  defineProps<{
    /** 全部同步组摘要，数量上限由后端控制为 5 个。 */
    groups: GroupSummary[];
    /** 当前选中同步组 ID；未选中时为 null。 */
    selectedGroupId?: string | null;
    /** 请求进行中标记，禁用按钮避免并发操作。 */
    busy?: boolean;
  }>(),
  { selectedGroupId: null, busy: false }
);

const emit = defineEmits<{
  /** 选中某个同步组并加载详情。 */
  select: [groupId: string];
  /** 请求打开新建同步组表单。 */
  create: [];
  /** 请求打开加入已有同步组表单。 */
  join: [];
  /** 请求同步全部已启用组。 */
  'sync-all': [];
}>();

/**
 * 判断是否达到同步组数量上限。
 *
 * 侧边栏在达到上限时禁用新建/加入按钮，与后端 422 校验共同构成双重保护；
 * 保留独立函数便于模板复用并表达业务含义。
 */
function atGroupLimit(): boolean {
  return props.groups.length >= 5;
}
</script>

<template>
  <!-- 同步组侧边栏：头部包含数量统计与全部同步按钮 -->
  <aside class="sidebar card">
    <div class="sidebar-head">
      <h2>同步组 ({{ groups.length }}/5)</h2>
      <button type="button" :disabled="busy" @click="emit('sync-all')">
        <RefreshCw :size="14" />
        <span>同步全部</span>
      </button>
    </div>

    <!-- 同步组列表：每一项展示名称、8 位 ID 与启用状态 -->
    <ul v-if="groups.length" class="group-list">
      <li v-for="group in groups" :key="group.id">
        <button
          type="button"
          class="group-item"
          :class="{ active: group.id === selectedGroupId }"
          @click="emit('select', group.id)"
        >
          <Folder :size="16" />
          <span class="group-meta">
            <strong>{{ group.name }}</strong>
            <small class="mono">{{ group.id }} · {{ group.enabled ? '启用' : '停用' }}</small>
          </span>
        </button>
      </li>
    </ul>
    <p v-else class="muted empty-hint">尚未配置同步组</p>

    <!-- 底部操作区：新增与加入按钮在达到 5 组上限时禁用 -->
    <div class="sidebar-actions">
      <button
        type="button"
        class="primary"
        :disabled="busy || atGroupLimit()"
        @click="emit('create')"
      >
        <Plus :size="15" />
        <span>新建同步组</span>
      </button>
      <button type="button" :disabled="busy || atGroupLimit()" @click="emit('join')">
        <LogIn :size="15" />
        <span>加入已有组</span>
      </button>
    </div>
  </aside>
</template>

<style scoped>
/* 侧边栏整体采用纵向布局并保持最小宽度 */
.sidebar {
  display: flex;
  flex-direction: column;
  gap: 12px;
  min-width: 250px;
}

/* 头部：标题与全部同步按钮左右两端对齐 */
.sidebar-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
}

/* 同步组列表去除默认列表样式 */
.group-list {
  list-style: none;
  margin: 0;
  padding: 0;
  display: flex;
  flex-direction: column;
  gap: 6px;
}

/* 单个同步组按钮：占满宽度并左对齐内容 */
.group-item {
  width: 100%;
  justify-content: flex-start;
  text-align: left;
  padding: 10px 12px;
}

/* 当前选中项使用铜棕浅色底与强调边框 */
.group-item.active {
  background: var(--copper-wash);
  border-color: var(--copper);
}

/* 组信息文本容器：超出宽度时保持单行省略 */
.group-meta {
  display: flex;
  flex-direction: column;
  min-width: 0;
}

.group-meta strong {
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.group-meta small {
  color: var(--muted);
  font-weight: 400;
}

/* 空状态提示居中显示 */
.empty-hint {
  text-align: center;
  padding: 16px 0;
}

/* 底部操作区：用分隔线与列表区隔开 */
.sidebar-actions {
  margin-top: auto;
  display: flex;
  flex-direction: column;
  gap: 8px;
  padding-top: 8px;
  border-top: 1px solid var(--line);
}
</style>
