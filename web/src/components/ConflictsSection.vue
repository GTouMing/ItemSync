<script setup>
import { resolutions, conflictStamp } from '../conflicts.js';

defineProps({
  conflicts: { type: Array, required: true },
  busy: { type: Boolean, default: false },
});

const emit = defineEmits(['resolve']);
</script>

<template>
  <section class="card">
    <h3>未解决冲突 ({{ conflicts.length }})</h3>
    <p v-if="!conflicts.length" class="muted empty">当前同步组没有未处理的冲突。</p>
    <ul v-else class="conflict-list">
      <li v-for="item in conflicts" :key="item.id" class="conflict-item">
        <div>
          <strong class="mono">{{ item.path }}</strong>
          <p v-if="item.copyPath" class="muted">冲突副本：<code class="mono">{{ item.copyPath }}</code></p>
          <p class="muted">发现时间：{{ conflictStamp(item.detectedAt) }}</p>
        </div>
        <div class="btn-group">
          <button
            v-for="opt in resolutions"
            :key="opt.choice"
            type="button"
            :class="{ primary: opt.choice === 'keep-local' }"
            :disabled="busy"
            @click="emit('resolve', item.id, opt.choice)"
          >
            {{ opt.label }}
          </button>
        </div>
      </li>
    </ul>
  </section>
</template>

<style scoped>
.conflict-list {
  list-style: none;
  margin: 12px 0 0;
  padding: 0;
  display: flex;
  flex-direction: column;
  gap: 10px;
}

.conflict-item {
  border: 1px solid var(--line);
  border-radius: 3px;
  background: var(--surface-raised);
  padding: 12px;
  display: flex;
  flex-direction: column;
  gap: 10px;
}

.btn-group {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
}

.empty {
  margin-top: 10px;
}
</style>
