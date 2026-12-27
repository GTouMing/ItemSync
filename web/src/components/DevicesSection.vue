<script setup lang="ts">
/**
 * 同步组概览与局域网设备信任面板组件。
 *
 * 上半部分展示选中同步组的名称、组 ID、运行状态、同步目录、端口与最近同步摘要，
 * 并提供立即同步、重命名、启停与移除组四个操作入口；下半部分展示局域网设备列表
 * 与本地信任开关，并说明成对信任的交互含义。
 *
 * Props:
 * - group: 当前选中同步组摘要，未选中时为 null
 * - status: 当前组运行状态，未选中或未加载时为 null
 * - devices: 组内已知设备列表
 * - busy: 请求进行中禁用操作控件
 *
 * Emits:
 * - sync: 立即同步当前组
 * - rename: 打开重命名弹窗
 * - toggle-enabled: 切换启用/停用
 * - delete: 打开移除确认
 * - toggle-trust(deviceId, trusted): 切换设备本地信任
 */
import { Monitor, RefreshCw, Pencil, Power, Trash2, FolderOpen } from '@lucide/vue';
import type { DeviceRow, GroupStatus, GroupSummary } from '../types/management.ts';

withDefaults(
  defineProps<{
    /** 当前选中同步组摘要。 */
    group: GroupSummary | null;
    /** 当前组运行状态摘要。 */
    status: GroupStatus | null;
    /** 组内设备列表。 */
    devices: DeviceRow[];
    /** 请求进行中标记。 */
    busy?: boolean;
  }>(),
  { busy: false }
);

const emit = defineEmits<{
  /** 立即同步当前选中组。 */
  sync: [];
  /** 打开重命名弹窗。 */
  rename: [];
  /** 打开更换同步根目录弹窗。 */
  'change-root': [];
  /** 切换当前组启用状态。 */
  'toggle-enabled': [];
  /** 打开移除同步组确认。 */
  delete: [];
  /** 切换指定设备的本地信任开关。 */
  'toggle-trust': [deviceId: string, trusted: boolean];
}>();

/** 将设备在线状态枚举转换为中文标签。 */
function presenceLabel(presence: string): string {
  if (presence === 'ONLINE') return '在线';
  if (presence === 'OFFLINE') return '离线';
  return '未检查';
}

/** 将远端信任状态枚举转换为中文标签，兼容 NOT_TRUSTED 与 UNTRUSTED 两种值。 */
function remoteTrustLabel(remoteTrust: string): string {
  if (remoteTrust === 'TRUSTED') return '对方已信任';
  if (remoteTrust === 'NOT_TRUSTED' || remoteTrust === 'UNTRUSTED') return '对方未信任';
  return '对方状态未知';
}

/**
 * 读取复选框的勾选状态并向上抛出信任切换事件。
 *
 * 使用显式事件读取函数而不是在模板内直接访问 `$event.target`，既保证 TypeScript 类型安全，
 * 也把 DOM 事件边界收敛在脚本层。
 */
function onTrustChange(device: DeviceRow, event: Event): void {
  const target = event.target as HTMLInputElement | null;
  if (target) emit('toggle-trust', device.id, target.checked);
}
</script>

<template>
  <!-- 有选中组且状态已加载时展示组概览与设备列表 -->
  <div v-if="group && status" class="stack">
    <!-- 同步组概览卡片：标题、目录信息与操作按钮 -->
    <section class="card">
      <div class="group-header">
        <div>
          <!-- 标题行：组名、8 位组 ID 与运行状态徽章 -->
          <div class="title-row">
            <h2>{{ group.name }}</h2>
            <span class="badge mono">{{ group.id }}</span>
            <span class="badge" :class="status.running ? 'ok' : ''">
              {{ status.running ? '运行中' : '已停用' }}
            </span>
          </div>
          <!-- 同步根目录与运行时统计：端口、开放冲突与最近一次同步计数 -->
          <p class="muted">
            同步目录：<code class="mono">{{ status.root }}</code>
          </p>
          <p v-if="status.running" class="muted">
            同步端口：{{ status.port }} · 未解决冲突：{{ status.openConflicts ?? 0 }}
          </p>
          <p v-if="status.lastRun" class="muted">
            最近同步：拉取 {{ status.lastRun.pulled }} / 删除 {{ status.lastRun.deleted }} / 冲突
            {{ status.lastRun.conflicts }} / 待推送 {{ status.lastRun.pendingPush }}
          </p>
        </div>
        <!-- 右侧操作区：忙碌状态或组停用时禁用对应按钮 -->
        <div class="action-row">
          <button
            type="button"
            class="primary"
            :disabled="busy || !status.running"
            @click="emit('sync')"
          >
            <RefreshCw :size="14" />
            <span>立即同步</span>
          </button>
          <button type="button" :disabled="busy" @click="emit('rename')">
            <Pencil :size="14" />
            <span>重命名</span>
          </button>
          <button type="button" :disabled="busy" @click="emit('change-root')">
            <FolderOpen :size="14" />
            <span>更换目录</span>
          </button>
          <button type="button" :disabled="busy" @click="emit('toggle-enabled')">
            <Power :size="14" />
            <span>{{ group.enabled ? '停用' : '启用' }}</span>
          </button>
          <button type="button" class="danger" :disabled="busy" @click="emit('delete')">
            <Trash2 :size="14" />
            <span>移除组</span>
          </button>
        </div>
      </div>

      <!-- 发现局域网在线设备但尚未信任任何设备时给出显著告警 -->
      <p v-if="status.trustWarning" class="alert warn-note">
        检测到局域网在线设备，但当前组尚未信任任何设备，请在下方开启信任开关以建立双向同步。
      </p>
    </section>

    <!-- 设备与成对信任卡片 -->
    <section class="card">
      <h3>局域网设备与成对信任</h3>
      <!-- 无设备时说明可能原因 -->
      <p v-if="!devices.length" class="muted empty">
        暂未发现同组局域网设备。确保对端已加入相同同步组 ID 且位于同一局域网。
      </p>
      <!-- 设备行：展示名称、在线/信任徽章与本地信任开关 -->
      <ul v-else class="device-list">
        <li v-for="dev in devices" :key="dev.id" class="device-row">
          <div class="device-info">
            <Monitor :size="18" />
            <div>
              <div class="device-title">
                <strong>{{ dev.name }}</strong>
                <span class="badge" :class="dev.presence === 'ONLINE' ? 'ok' : ''">
                  {{ presenceLabel(dev.presence) }}
                </span>
                <span class="badge">{{ remoteTrustLabel(dev.remoteTrust) }}</span>
              </div>
              <small class="muted mono">{{ dev.id }}</small>
            </div>
          </div>

          <!-- 本地信任开关：切换后立即写回后端并刷新组状态 -->
          <label class="trust-toggle">
            <input
              type="checkbox"
              :checked="dev.locallyTrusted"
              :disabled="busy"
              @change="onTrustChange(dev, $event)"
            />
            <span>{{ dev.locallyTrusted ? '本机已信任' : '本机未信任' }}</span>
          </label>
        </li>
      </ul>
    </section>
  </div>
  <!-- 未选中同步组时的占位提示 -->
  <p v-else class="card muted">请先在左侧选择或新建一个同步组。</p>
</template>

<style scoped>
/* 面板整体纵向堆叠卡片 */
.stack {
  display: flex;
  flex-direction: column;
  gap: 14px;
}

/* 组概览头部：信息区与操作区可换行并左右分散 */
.group-header {
  display: flex;
  flex-wrap: wrap;
  justify-content: space-between;
  gap: 12px;
}

/* 标题行：组名与徽章横向排列 */
.title-row {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 8px;
  margin-bottom: 6px;
}

/* 操作按钮行允许换行 */
.action-row {
  display: flex;
  flex-wrap: wrap;
  align-items: flex-start;
  gap: 8px;
}

/* 信任告警条使用警告主题色 */
.warn-note {
  margin-top: 12px;
  background: var(--warning-wash);
  border-color: var(--warning);
  color: var(--warning);
}

/* 设备列表：去除默认列表样式并纵向排列 */
.device-list {
  list-style: none;
  margin: 12px 0 0;
  padding: 0;
  display: flex;
  flex-direction: column;
  gap: 10px;
}

/* 单台设备卡片：信息与开关分居左右两端 */
.device-row {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  padding: 10px 12px;
  border: 1px solid var(--line);
  border-radius: 3px;
  background: var(--surface-raised);
}

/* 设备图标与信息组横向排列 */
.device-info {
  display: flex;
  align-items: center;
  gap: 10px;
}

/* 设备名称与两个状态徽章横向排列 */
.device-title {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 6px;
}

/* 信任开关采用可点击标签包裹复选框 */
.trust-toggle {
  display: inline-flex;
  align-items: center;
  gap: 8px;
  font-size: 13px;
  font-weight: 600;
  cursor: pointer;
}

/* 空状态提示与标题保持间距 */
.empty {
  margin-top: 10px;
}
</style>
