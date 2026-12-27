<script setup lang="ts">
/**
 * 未解决冲突处理面板组件。
 *
 * 展示当前同步组的未解决冲突列表：每条冲突显示路径、可选冲突副本路径与发现时间，
 * 并提供保留本机、保留远端、两者都保留三个裁决按钮。组件不执行网络请求，
 * 裁决动作通过 `resolve` 事件交给 App 的状态层处理。
 *
 * Props:
 * - conflicts: 当前组未解决的冲突列表
 * - busy: 请求进行中禁用所有裁决按钮
 *
 * Emits:
 * - resolve(conflictId, choice): 用户选择某种冲突裁决方式
 */
import { resolutions, conflictStamp } from '../conflicts.ts';
import type { ConflictChoice, ConflictRow } from '../types/management.ts';

withDefaults(
  defineProps<{
    /** 当前同步组的未解决冲突列表。 */
    conflicts: ConflictRow[];
    /** 请求进行中标记。 */
    busy?: boolean;
  }>(),
  { busy: false }
);

const emit = defineEmits<{
  /** 提交某条冲突的裁决选项。 */
  resolve: [conflictId: string, choice: ConflictChoice];
}>();
</script>

<template>
  <!-- 冲突卡片：标题带当前未解决冲突数量 -->
  <section class="card">
    <h3>未解决冲突 ({{ conflicts.length }})</h3>
    <!-- 无冲突时展示空状态 -->
    <p v-if="!conflicts.length" class="muted empty">当前同步组没有未处理的冲突。</p>
    <!-- 冲突列表：每条包含路径、副本信息、发现时间与三个裁决按钮 -->
    <ul v-else class="conflict-list">
      <li v-for="item in conflicts" :key="item.id" class="conflict-item">
        <div>
          <!-- 冲突原路径始终展示，是用户判断冲突的依据 -->
          <strong class="mono">{{ item.path }}</strong>
          <!-- 存在冲突副本时展示副本路径 -->
          <p v-if="item.copyPath" class="muted">
            冲突副本：<code class="mono">{{ item.copyPath }}</code>
          </p>
          <!-- 发现时间在无法解析时显示为“时间未知” -->
          <p class="muted">发现时间：{{ conflictStamp(item.detectedAt) }}</p>
        </div>
        <!-- 三种裁决按钮横向排列，默认强调保留本机 -->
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
/* 冲突列表纵向排列 */
.conflict-list {
  list-style: none;
  margin: 12px 0 0;
  padding: 0;
  display: flex;
  flex-direction: column;
  gap: 10px;
}

/* 单条冲突卡片：信息区与操作区纵向堆叠 */
.conflict-item {
  border: 1px solid var(--line);
  border-radius: 3px;
  background: var(--surface-raised);
  padding: 12px;
  display: flex;
  flex-direction: column;
  gap: 10px;
}

/* 裁决按钮组允许换行 */
.btn-group {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
}

/* 空状态提示与标题保持间距 */
.empty {
  margin-top: 10px;
}
</style>
