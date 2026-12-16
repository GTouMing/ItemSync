<script setup>
import { History, RotateCcw } from '@lucide/vue';

defineProps({
  items: { type: Array, required: true },
  selectedItemVersions: { type: Object, required: true },
  busy: { type: Boolean, default: false },
});

const emit = defineEmits(['inspect', 'restore']);

function formatSize(bytes) {
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
}

function formatTime(iso) {
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? iso : d.toLocaleString('zh-CN', { hour12: false });
}
</script>

<template>
  <div class="history-grid">
    <section class="card">
      <h3>已追踪文件 ({{ items.length }})</h3>
      <p v-if="!items.length" class="muted empty">暂无文件版本记录，点击“立即同步”扫描本地目录后可查看。</p>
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

    <section class="card">
      <h3>CAS 历史快照</h3>
      <p v-if="!selectedItemVersions.itemId" class="muted empty">
        在左侧选择一个文件以查看其内容寻址（CAS）历史版本并执行恢复。
      </p>
      <div v-else>
        <p class="muted current-file">文件：<code class="mono">{{ selectedItemVersions.path }}</code></p>
        <ul v-if="selectedItemVersions.versions.length" class="ver-list">
          <li v-for="ver in selectedItemVersions.versions" :key="ver.id" class="ver-row">
            <div>
              <strong>{{ formatSize(ver.size) }}</strong>
              <p class="muted">{{ formatTime(ver.createdAt || ver.mtime) }}</p>
            </div>
            <button
              type="button"
              class="primary"
              :disabled="busy"
              @click="emit('restore', selectedItemVersions.itemId, ver.id)"
            >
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
.history-grid {
  display: grid;
  grid-template-columns: minmax(220px, 1fr) minmax(260px, 1.2fr);
  gap: 14px;
}

@media (max-width: 760px) {
  .history-grid {
    grid-template-columns: 1fr;
  }
}

.file-list,
.ver-list {
  list-style: none;
  margin: 12px 0 0;
  padding: 0;
  display: flex;
  flex-direction: column;
  gap: 8px;
}

.file-btn {
  width: 100%;
  justify-content: flex-start;
  text-align: left;
  padding: 9px 10px;
}

.file-btn.active {
  background: var(--copper-wash);
  border-color: var(--copper);
}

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

.current-file,
.empty {
  margin-top: 8px;
}
</style>
