<script setup lang="ts">
/**
 * 同步触发规则面板组件。
 *
 * 上半部分展示当前组已配置的规则并提供启用开关与删除按钮；下半部分是可折叠在页面中的
 * “添加同步规则”表单，支持目录监听与定时闹钟两种规则类型。组件只负责表单输入与本地校验，
 * 增加、启停、删除动作通过事件交给状态层调用后端。
 *
 * 表单状态流：
 * - ruleType 在 directory 与 alarm 间切换；directory 时隐藏时间与星期字段；
 * - alarm 模式下选择星期按钮至少保留一天，提交时读取浏览器时区作为 zone；
 * - 提交不直接 await 网络结果，而是 emit('add', config) 由父级统一处理成功/失败提示。
 *
 * Props:
 * - rules: 当前组的同步规则列表
 * - busy: 请求进行中禁用表单与规则控件
 *
 * Emits:
 * - add(config): 新增一条规则配置
 * - toggle(ruleId, enabled): 启用或停用一条规则
 * - delete(ruleId): 删除一条规则
 */
import { ref } from 'vue';
import { Folder, Clock, Trash2, Plus } from '@lucide/vue';
import type { RuleConfigInput, RuleRow } from '../types/management.ts';

withDefaults(
  defineProps<{
    /** 当前组的同步规则列表。 */
    rules: RuleRow[];
    /** 请求进行中标记。 */
    busy?: boolean;
  }>(),
  { busy: false }
);

const emit = defineEmits<{
  /** 新增同步规则。 */
  add: [config: RuleConfigInput];
  /** 启用或停用规则。 */
  toggle: [ruleId: string, enabled: boolean];
  /** 删除规则。 */
  delete: [ruleId: string];
}>();

// 添加规则表单的本地状态：默认选中目录监听，闹钟默认 22:30 与周一/三/五。
const ruleType = ref<'directory' | 'alarm'>('directory');
const alarmTime = ref('22:30');
const selectedDays = ref<string[]>(['MONDAY', 'WEDNESDAY', 'FRIDAY']);

/**
 * 星期选项与中文短标签的映射，顺序按周一到周日排列。
 *
 * 使用元组数组而不是对象，保证渲染顺序稳定并可直接在模板中解构 [key, label]；
 * key 与后端 AlarmTriggerConfig 的 days 枚举值（MONDAY...SUNDAY）保持一致。
 */
const dayOptions: ReadonlyArray<readonly [string, string]> = [
  ['MONDAY', '周一'],
  ['TUESDAY', '周二'],
  ['WEDNESDAY', '周三'],
  ['THURSDAY', '周四'],
  ['FRIDAY', '周五'],
  ['SATURDAY', '周六'],
  ['SUNDAY', '周日'],
];

/**
 * 切换某个星期选项：
 * - 已选中则尝试移除，但至少保留一天，避免后端拒绝空 days 数组；
 * - 未选中则追加到当前数组。
 */
function toggleDay(day: string): void {
  if (selectedDays.value.includes(day)) {
    if (selectedDays.value.length > 1) {
      selectedDays.value = selectedDays.value.filter((item) => item !== day);
    }
  } else {
    selectedDays.value = [...selectedDays.value, day];
  }
}

/**
 * 提交新增规则：
 * - directory 类型直接发送 { type: 'directory' }；
 * - alarm 类型根据浏览器时区补充 zone 字段，与后端 AlarmTriggerConfig 校验保持一致。
 */
function submitRule(): void {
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

/**
 * 读取规则启用复选框状态并向上抛出 toggle 事件。
 *
 * 同样把 DOM 事件边界收敛在脚本中，通过 target 类型收窄读取 checked，
 * 避免模板内直接访问 $event.target 带来的类型告警；busy 期间父级会禁用复选框，
 * 因此这里无需重复判断请求状态。
 */
function onRuleToggle(rule: RuleRow, event: Event): void {
  const target = event.target as HTMLInputElement | null;
  if (target) emit('toggle', rule.id, target.checked);
}
</script>

<template>
  <!-- 规则面板整体纵向排列 -->
  <div class="stack">
    <!--
      已配置规则卡片：
      - 规则按可读描述（readable）直接展示，空列表时提示可添加类型；
      - 每行左侧按 kind 选择文件夹或时钟图标，右侧提供启用开关与删除按钮；
      - 复选框与删除按钮在 busy 期间禁用，避免请求未完成时重复触发。
    -->
    <!-- 已配置规则卡片 -->
    <section class="card">
      <h3>已配置触发规则 ({{ rules.length }})</h3>
      <p v-if="!rules.length" class="muted empty">
        暂无自动触发规则，可在下方添加目录变更监听或定时闹钟。
      </p>
      <!-- 规则行：按规则类型展示图标、可读描述、启用开关与删除按钮 -->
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
                @change="onRuleToggle(rule, $event)"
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

    <!--
      添加规则表单：
      - 单选按钮在目录监听与定时闹钟之间切换；
      - 闹钟类型展开时间输入与星期多选按钮；
      - 提交只负责本地表单校验并 emit add，网络交互与结果反馈由父级状态层处理。
    -->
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

      <!--
        闹钟类型专属字段：
        - time 使用原生 time 输入并标记 required；
        - 星期按钮基于 dayOptions 渲染，选中态以 primary 样式区分；
        - 至少保留一天的限制由 toggleDay 保证，提交时 days 永不为空。
      -->
      <!-- 只有在闹钟类型下显示时间和星期选择 -->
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
/*
 * 规则面板布局说明：
 * - 卡片与表单竖向堆叠，统一使用 .stack 的 14px 间距；
 * - 单条规则行在宽屏下左右分布信息与操作，窄屏时自动换行；
 * - 表单内单选与星期按钮使用弹性换行，避免窄屏溢出；
 * - 所有按钮/输入框外观继承全局 theme.css，这里只负责局部排列与尺寸。
 */

/* 规则面板整体纵向排列 */
.stack {
  display: flex;
  flex-direction: column;
  gap: 14px;
}

/* 规则列表去除默认列表样式 */
.rule-list {
  list-style: none;
  margin: 12px 0 0;
  padding: 0;
  display: flex;
  flex-direction: column;
  gap: 8px;
}

/* 单条规则行：信息区与操作区左右分布 */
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

/* 常用横向排列容器 */
.rule-info,
.rule-ops,
.toggle,
.type-row,
.radio {
  display: flex;
  align-items: center;
  gap: 8px;
}

/* 添加规则表单纵向布局 */
.add-form {
  display: flex;
  flex-direction: column;
  gap: 12px;
}

/* 闹钟字段区纵向排列 */
.alarm-fields {
  display: flex;
  flex-direction: column;
  gap: 10px;
}

/* 时间输入框限制宽度并纵向排列标签 */
.time-field {
  max-width: 180px;
  display: flex;
  flex-direction: column;
  gap: 4px;
  font-size: 13px;
  font-weight: 600;
}

/* 星期按钮组允许换行 */
.days-row {
  display: flex;
  flex-wrap: wrap;
  gap: 6px;
}

/* 空状态提示与标题保持间距 */
.empty {
  margin-top: 10px;
}
</style>
