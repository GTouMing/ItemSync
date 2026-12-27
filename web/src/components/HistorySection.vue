<script setup lang="ts">
/**
 * CAS 历史版本面板组件。
 *
 * 左侧列出存在历史版本的文件，点击后通过 `inspect` 事件请求版本列表；
 * 右侧展示当前选中文件的 CAS 历史快照，并允许通过 `restore` 事件恢复指定版本。
 * 组件自身只负责格式化展示（字节数与时间），所有接口调用由状态层完成。
 *
 * Props:
 * - items: 存在历史版本的文件列表
 * - selectedItemVersions: 当前选中文件及其版本快照集合
 * - busy: 请求进行中禁用文件选择与恢复按钮
 *
 * Emits:
 * - inspect(item): 请求读取某个文件的版本列表
 * - restore(itemId, versionId): 请求恢复指定历史版本
 */
import { History, RotateCcw } from '@lucide/vue';
import type { HistoryItem, SelectedItemVersions } from '../types/management.ts';

const props = withDefaults(
  defineProps<{
    /** 已追踪的历史文件列表。 */
    items: HistoryItem[];
    /** 当前选中的文件及版本集合，初始 itemId 为 null。 */
    selectedItemVersions: SelectedItemVersions;
    /** 请求进行中标记。 */
    busy?: boolean;
  }>(),
  { busy: false }
);

const emit = defineEmits<{
  /** 选择文件并请求其版本列表。 */
  inspect: [item: HistoryItem];
  /** 恢复指定历史版本。 */
  restore: [itemId: string, versionId: string];
}>();

/** 将字节数格式化为 B / KB / MB 可读文本。 */
function formatSize(bytes: number): string {
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
}

/** 将 ISO 时间字符串格式化为中文本地时间；非法时间原样返回。 */
function formatTime(iso: string): string {
  const date = new Date(iso);
  return Number.isNaN(date.getTime()) ? iso : date.toLocaleString('zh-CN', { hour12: false });
}

/**
 * 恢复当前选中文件的指定版本。
 *
 * 模板在展示恢复按钮时已经保证 selectedItemVersions.itemId 存在，
 * 但类型层面仍做一次保护性判断，避免向后端提交空文件 ID。
 */
function onRestore(versionId: string): void {
  const itemId = props.selectedItemVersions.itemId;
  if (itemId) emit('restore', itemId, versionId);
}
</script>

<template>
  <!-- 双栏布局：窄屏时由 CSS 降级为单栏 -->
  <div class="history-grid">
    <!-- 左侧：已追踪文件列表 -->
    <section class="card">
      <h3>已追踪文件 ({{ items.length }})</h3>
      <p v-if="!items.length" class="muted empty">
        暂无文件版本记录，点击“立即同步”扫描本地目录后可查看。
      </p>
      <ul v-else class="file-list">
        <li v-for="item in items" :key="item.id">
          <button
            type="button"
            class="file-btn"
            :class="{ active: selectedItemVersions.itemId === item.id }"
            :disabled="busy"
            @click="emit('inspect', item)"
          >
            <History :size="15" />
            <span class="mono">{{ item.path }}</span>
          </button>
        </li>
      </ul>
    </section>

    <!-- 右侧：选中文件的 CAS 历史快照与恢复操作 -->
    <section class="card">
      <h3>CAS 历史快照</h3>
      <p v-if="!selectedItemVersions.itemId" class="muted empty">
        在左侧选择一个文件以查看其内容寻址（CAS）历史版本并执行恢复。
      </p>
      <div v-else>
        <p class="muted current-file">
          文件：<code class="mono">{{ selectedItemVersions.path }}</code>
        </p>
        <!-- 版本列表：展示大小、时间与恢复按钮 -->
        <ul v-if="selectedItemVersions.versions.length" class="ver-list">
          <li v-for="ver in selectedItemVersions.versions" :key="ver.id" class="ver-row">
            <div>
              <strong>{{ formatSize(ver.size) }}</strong>
              <p class="muted">{{ formatTime(ver.createdAt || ver.mtime) }}</p>
            </div>
            <button type="button" class="primary" :disabled="busy" @click="onRestore(ver.id)">
              <RotateCcw :size="14" />
              <span>恢复此版本</span>
            </button>
          </li>
        </ul>
        <p v-else class="muted empty">该文件尚无可用快照。</p>
      </div>
    </section>
  </div>
</template>

<style scoped>
/* 历史面板采用左右双栏，左侧略窄以突出右侧版本详情 */
.history-grid {
  display: grid;
  grid-template-columns: minmax(220px, 1fr) minmax(260px, 1.2fr);
  gap: 14px;
}

/* 窄屏下切换为上下单栏布局 */
@media (max-width: 760px) {
  .history-grid {
    grid-template-columns: 1fr;
  }
}

/* 文件与版本列表去除默认列表样式 */
.file-list,
.ver-list {
  list-style: none;
  margin: 12px 0 0;
  padding: 0;
  display: flex;
  flex-direction: column;
  gap: 8px;
}

/* 文件选择按钮占满宽度并左对齐 */
.file-btn {
  width: 100%;
  justify-content: flex-start;
  text-align: left;
  padding: 9px 10px;
}

/* 当前选中文件使用强调浅色底 */
.file-btn.active {
  background: var(--copper-wash);
  border-color: var(--copper);
}

/* 单个版本行：左侧大小/时间，右侧恢复按钮 */
.ver-row {
  display: flex;
  flex-wrap: wrap;
  justify-content: space-between;
  align-items: center;
  gap: 8px;
  padding: 10px;
  border: 1px solid var(--line);
  border-radius: 3px;
  background: var(--surface-raised);
}

/* 当前文件路径与空状态提示保持上边距 */
.current-file,
.empty {
  margin-top: 8px;
}
</style>
