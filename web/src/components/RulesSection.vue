<script setup>
import { ref } from 'vue';
import { Folder, Clock, Trash2, Plus } from '@lucide/vue';

defineProps({
  rules: { type: Array, required: true },
  busy: { type: Boolean, default: false },
});

const emit = defineEmits(['add', 'toggle', 'delete']);

const ruleType = ref('directory');
const alarmTime = ref('22:30');
const selectedDays = ref(['MONDAY', 'WEDNESDAY', 'FRIDAY']);

const dayOptions = [
  ['MONDAY', '周一'],
  ['TUESDAY', '周二'],
  ['WEDNESDAY', '周三'],
  ['THURSDAY', '周四'],
  ['FRIDAY', '周五'],
  ['SATURDAY', '周六'],
  ['SUNDAY', '周日'],
];

function toggleDay(day) {
  if (selectedDays.value.includes(day)) {
    if (selectedDays.value.length > 1) {
      selectedDays.value = selectedDays.value.filter((d) => d !== day);
    }
  } else {
    selectedDays.value = [...selectedDays.value, day];
  }
}

function submitRule() {
  if (ruleType.value === 'directory') {
    emit('add', { type: 'directory' });
    return;
  }
  const zone = Intl.DateTimeFormat().resolvedOptions().timeZone || 'Asia/Shanghai';
  emit('add', {
    type: 'alarm',
    days: selectedDays.value,
    time: alarmTime.value,
    zone,
  });
}
</script>

<template>
  <div class="stack">
    <section class="card">
      <h3>已配置触发规则 ({{ rules.length }})</h3>
      <p v-if="!rules.length" class="muted empty">暂无自动触发规则，可在下方添加目录变更监听或定时闹钟。</p>
      <ul v-else class="rule-list">
        <li v-for="rule in rules" :key="rule.id" class="rule-row">
          <div class="rule-info">
            <Folder v-if="rule.kind === 'directory'" :size="16" />
            <Clock v-else :size="16" />
            <span>{{ rule.readable }}</span>
          </div>
          <div class="rule-ops">
            <label class="toggle">
              <input
                type="checkbox"
                :checked="rule.enabled"
                :disabled="busy"
                @change="emit('toggle', rule.id, $event.target.checked)"
              />
              <span>{{ rule.enabled ? '启用' : '停用' }}</span>
            </label>
            <button type="button" class="danger" :disabled="busy" @click="emit('delete', rule.id)">
              <Trash2 :size="14" />
              <span>删除</span>
            </button>
          </div>
        </li>
      </ul>
    </section>

    <form class="card add-form" @submit.prevent="submitRule">
      <h3>添加同步规则</h3>
      <div class="type-row">
        <label class="radio">
          <input v-model="ruleType" type="radio" value="directory" />
          <span>目录变更自动同步</span>
        </label>
        <label class="radio">
          <input v-model="ruleType" type="radio" value="alarm" />
          <span>定时闹钟触发</span>
        </label>
      </div>

      <div v-if="ruleType === 'alarm'" class="alarm-fields">
        <label class="time-field">
          <span>触发时间</span>
          <input v-model="alarmTime" type="time" required />
        </label>
        <div class="days-row">
          <button
            v-for="[key, label] in dayOptions"
            :key="key"
            type="button"
            :class="{ primary: selectedDays.includes(key) }"
            @click="toggleDay(key)"
          >
            {{ label }}
          </button>
        </div>
      </div>

      <div>
        <button type="submit" class="primary" :disabled="busy">
          <Plus :size="14" />
          <span>保存规则</span>
        </button>
      </div>
    </form>
  </div>
</template>

<style scoped>
.stack {
  display: flex;
  flex-direction: column;
  gap: 14px;
}

.rule-list {
  list-style: none;
  margin: 12px 0 0;
  padding: 0;
  display: flex;
  flex-direction: column;
  gap: 8px;
}

.rule-row {
  display: flex;
  flex-wrap: wrap;
  justify-content: space-between;
  align-items: center;
  gap: 10px;
  padding: 10px 12px;
  border: 1px solid var(--line);
  border-radius: 3px;
  background: var(--surface-raised);
}

.rule-info,
.rule-ops,
.toggle,
.type-row,
.radio {
  display: flex;
  align-items: center;
  gap: 8px;
}

.add-form {
  display: flex;
  flex-direction: column;
  gap: 12px;
}

.alarm-fields {
  display: flex;
  flex-direction: column;
  gap: 10px;
}

.time-field {
  max-width: 180px;
  display: flex;
  flex-direction: column;
  gap: 4px;
  font-size: 13px;
  font-weight: 600;
}

.days-row {
  display: flex;
  flex-wrap: wrap;
  gap: 6px;
}

.empty {
  margin-top: 10px;
}
</style>
