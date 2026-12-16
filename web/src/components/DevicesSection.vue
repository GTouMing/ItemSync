<script setup>
import { Monitor, RefreshCw, Pencil, Power, Trash2 } from '@lucide/vue';

defineProps({
  group: { type: Object, default: null },
  status: { type: Object, default: null },
  devices: { type: Array, required: true },
  busy: { type: Boolean, default: false },
});

const emit = defineEmits(['sync', 'rename', 'toggle-enabled', 'delete', 'toggle-trust']);

function presenceLabel(presence) {
  if (presence === 'ONLINE') return '在线';
  if (presence === 'OFFLINE') return '离线';
  return '未检查';
}

function remoteTrustLabel(remoteTrust) {
  if (remoteTrust === 'TRUSTED') return '对方已信任';
  if (remoteTrust === 'NOT_TRUSTED' || remoteTrust === 'UNTRUSTED') return '对方未信任';
  return '对方状态未知';
}
</script>

<template>
  <div v-if="group && status" class="stack">
    <section class="card">
      <div class="group-header">
        <div>
          <div class="title-row">
            <h2>{{ group.name }}</h2>
            <span class="badge mono">{{ group.id }}</span>
            <span class="badge" :class="status.running ? 'ok' : ''">
              {{ status.running ? '运行中' : '已停用' }}
            </span>
          </div>
          <p class="muted">同步目录：<code class="mono">{{ status.root }}</code></p>
          <p v-if="status.running" class="muted">
            同步端口：{{ status.port }} · 未解决冲突：{{ status.openConflicts ?? 0 }}
          </p>
          <p v-if="status.lastRun" class="muted">
            最近同步：拉取 {{ status.lastRun.pulled }} / 删除 {{ status.lastRun.deleted }} / 冲突 {{ status.lastRun.conflicts }} / 待推送 {{ status.lastRun.pendingPush }}
          </p>
        </div>
        <div class="action-row">
          <button type="button" class="primary" :disabled="busy || !status.running" @click="emit('sync')">
            <RefreshCw :size="14" />
            <span>立即同步</span>
          </button>
          <button type="button" :disabled="busy" @click="emit('rename')">
            <Pencil :size="14" />
            <span>重命名</span>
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

      <p v-if="status.trustWarning" class="alert warn-note">
        检测到局域网在线设备，但当前组尚未信任任何设备，请在下方开启信任开关以建立双向同步。
      </p>
    </section>

    <section class="card">
      <h3>局域网设备与成对信任</h3>
      <p v-if="!devices.length" class="muted empty">
        暂未发现同组局域网设备。确保对端已加入相同同步组 ID 且位于同一局域网。
      </p>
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

          <label class="trust-toggle">
            <input
              type="checkbox"
              :checked="dev.locallyTrusted"
              :disabled="busy"
              @change="emit('toggle-trust', dev.id, $event.target.checked)"
            />
            <span>{{ dev.locallyTrusted ? '本机已信任' : '本机未信任' }}</span>
          </label>
        </li>
      </ul>
    </section>
  </div>
  <p v-else class="card muted">请先在左侧选择或新建一个同步组。</p>
</template>

<style scoped>
.stack {
  display: flex;
  flex-direction: column;
  gap: 14px;
}

.group-header {
  display: flex;
  flex-wrap: wrap;
  justify-content: space-between;
  gap: 12px;
}

.title-row {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 8px;
  margin-bottom: 6px;
}

.action-row {
  display: flex;
  flex-wrap: wrap;
  align-items: flex-start;
  gap: 8px;
}

.warn-note {
  margin-top: 12px;
  background: var(--warning-wash);
  border-color: var(--warning);
  color: var(--warning);
}

.device-list {
  list-style: none;
  margin: 12px 0 0;
  padding: 0;
  display: flex;
  flex-direction: column;
  gap: 10px;
}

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

.device-info {
  display: flex;
  align-items: center;
  gap: 10px;
}

.device-title {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 6px;
}

.trust-toggle {
  display: inline-flex;
  align-items: center;
  gap: 8px;
  font-size: 13px;
  font-weight: 600;
  cursor: pointer;
}

.empty {
  margin-top: 10px;
}
</style>
