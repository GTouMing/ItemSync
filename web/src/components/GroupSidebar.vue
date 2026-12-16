<script setup>
import { Folder, Plus, LogIn, RefreshCw } from '@lucide/vue';

defineProps({
  groups: { type: Array, required: true },
  selectedGroupId: { type: String, default: null },
  busy: { type: Boolean, default: false },
});

const emit = defineEmits(['select', 'create', 'join', 'sync-all']);
</script>

<template>
  <aside class="sidebar card">
    <div class="sidebar-head">
      <h2>同步组 ({{ groups.length }}/5)</h2>
      <button type="button" :disabled="busy" @click="emit('sync-all')">
        <RefreshCw :size="14" />
        <span>同步全部</span>
      </button>
    </div>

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

    <div class="sidebar-actions">
      <button type="button" class="primary" :disabled="busy || groups.length >= 5" @click="emit('create')">
        <Plus :size="15" />
        <span>新建同步组</span>
      </button>
      <button type="button" :disabled="busy || groups.length >= 5" @click="emit('join')">
        <LogIn :size="15" />
        <span>加入已有组</span>
      </button>
    </div>
  </aside>
</template>

<style scoped>
.sidebar {
  display: flex;
  flex-direction: column;
  gap: 12px;
  min-width: 250px;
}

.sidebar-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
}

.group-list {
  list-style: none;
  margin: 0;
  padding: 0;
  display: flex;
  flex-direction: column;
  gap: 6px;
}

.group-item {
  width: 100%;
  justify-content: flex-start;
  text-align: left;
  padding: 10px 12px;
}

.group-item.active {
  background: var(--copper-wash);
  border-color: var(--copper);
}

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

.empty-hint {
  text-align: center;
  padding: 16px 0;
}

.sidebar-actions {
  margin-top: auto;
  display: flex;
  flex-direction: column;
  gap: 8px;
  padding-top: 8px;
  border-top: 1px solid var(--line);
}
</style>
