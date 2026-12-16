<script setup>
import { ref, onMounted } from 'vue';
import { Layers, RefreshCw, Lock } from '@lucide/vue';
import { useManagement } from './composables/useManagement.js';
import LockCard from './components/LockCard.vue';
import GroupSidebar from './components/GroupSidebar.vue';
import GroupModal from './components/GroupModal.vue';
import DevicesSection from './components/DevicesSection.vue';
import ConflictsSection from './components/ConflictsSection.vue';
import HistorySection from './components/HistorySection.vue';
import RulesSection from './components/RulesSection.vue';
import SettingsPanel from './components/SettingsPanel.vue';

const mgmt = useManagement();
const activeTab = ref('devices'); // 'devices' | 'conflicts' | 'history' | 'rules' | 'settings'
const modalOpen = ref(false);
const modalKind = ref('create');

const tabs = [
  { key: 'devices', label: '概览与设备' },
  { key: 'conflicts', label: '冲突处理' },
  { key: 'history', label: '版本历史' },
  { key: 'rules', label: '同步规则' },
  { key: 'settings', label: '本机设置' },
];

onMounted(() => {
  mgmt.bootstrap();
});

function openModal(kind) {
  modalKind.value = kind;
  modalOpen.value = true;
}

async function onModalSubmit(payload) {
  let ok = false;
  if (payload.kind === 'create') {
    ok = await mgmt.createGroup(payload.name, payload.rootPath);
  } else if (payload.kind === 'join') {
    ok = await mgmt.joinGroup(payload.groupId, payload.name, payload.rootPath);
  } else if (payload.kind === 'rename') {
    ok = await mgmt.renameSelectedGroup(payload.name);
  }
  if (ok) modalOpen.value = false;
}

async function confirmDeleteGroup() {
  const g = mgmt.selectedGroup.value;
  if (!g) return;
  if (window.confirm(`确认移除同步组「${g.name}」？本地目录文件会被保留。`)) {
    await mgmt.deleteSelectedGroup();
  }
}
</script>

<template>
  <div class="app-shell">
    <header class="topbar">
      <div class="brand">
        <Layers :size="20" class="brand-icon" />
        <strong>ItemSync</strong>
        <span class="badge" :class="mgmt.mode.value === 'live' ? 'ok' : 'warn'">
          {{ mgmt.mode.value === 'live' ? '实机联调模式' : '离线演示模式' }}
        </span>
      </div>

      <div class="topbar-actions">
        <button
          type="button"
          :disabled="mgmt.busy.value"
          @click="mgmt.initMode(mgmt.mode.value === 'demo' ? 'live' : 'demo')"
        >
          切换为{{ mgmt.mode.value === 'demo' ? '实机联调' : '离线演示' }}
        </button>

        <template v-if="mgmt.authState.value === 'unlocked'">
          <button type="button" :disabled="mgmt.busy.value" @click="mgmt.refreshAll">
            <RefreshCw :size="14" />
            <span>刷新</span>
          </button>
          <button type="button" @click="mgmt.lock">
            <Lock :size="14" />
            <span>锁定</span>
          </button>
        </template>
      </div>
    </header>

    <LockCard
      v-if="mgmt.authState.value !== 'unlocked'"
      :mode="mgmt.mode.value"
      :auth-state="mgmt.authState.value"
      :busy="mgmt.busy.value"
      :error="mgmt.error.value"
      @submit="mgmt.submitPassword"
    />

    <main v-else class="workspace">
      <GroupSidebar
        :groups="mgmt.groups.value"
        :selected-group-id="mgmt.selectedGroupId.value"
        :busy="mgmt.busy.value"
        @select="mgmt.selectGroup"
        @create="openModal('create')"
        @join="openModal('join')"
        @sync-all="mgmt.syncAllGroups"
      />

      <section class="content">
        <div v-if="mgmt.error.value" class="alert error" role="alert">
          <span>{{ mgmt.error.value }}</span>
          <button type="button" @click="mgmt.clearFeedback">关闭</button>
        </div>
        <div v-if="mgmt.notice.value" class="alert info" role="status">
          <span>{{ mgmt.notice.value }}</span>
          <button type="button" @click="mgmt.clearFeedback">关闭</button>
        </div>

        <nav class="tabbar" aria-label="功能分区">
          <button
            v-for="tab in tabs"
            :key="tab.key"
            type="button"
            :class="{ primary: activeTab === tab.key }"
            @click="activeTab = tab.key"
          >
            {{ tab.label }}
            <span v-if="tab.key === 'conflicts' && mgmt.conflicts.value.length" class="tab-count">
              {{ mgmt.conflicts.value.length }}
            </span>
          </button>
        </nav>

        <DevicesSection
          v-if="activeTab === 'devices'"
          :group="mgmt.selectedGroup.value"
          :status="mgmt.groupStatus.value"
          :devices="mgmt.devices.value"
          :busy="mgmt.busy.value"
          @sync="mgmt.syncSelectedGroup"
          @rename="openModal('rename')"
          @toggle-enabled="mgmt.toggleGroupEnabled"
          @delete="confirmDeleteGroup"
          @toggle-trust="mgmt.setDeviceTrust"
        />

        <ConflictsSection
          v-else-if="activeTab === 'conflicts'"
          :conflicts="mgmt.conflicts.value"
          :busy="mgmt.busy.value"
          @resolve="mgmt.resolveConflict"
        />

        <HistorySection
          v-else-if="activeTab === 'history'"
          :items="mgmt.historyItems.value"
          :selected-item-versions="mgmt.selectedItemVersions.value"
          :busy="mgmt.busy.value"
          @inspect="mgmt.inspectVersions"
          @restore="mgmt.restoreVersion"
        />

        <RulesSection
          v-else-if="activeTab === 'rules'"
          :rules="mgmt.rules.value"
          :busy="mgmt.busy.value"
          @add="mgmt.addRule"
          @toggle="mgmt.setRuleEnabled"
          @delete="mgmt.deleteRule"
        />

        <SettingsPanel
          v-else
          :mode="mgmt.mode.value"
          :node-status="mgmt.nodeStatus.value"
          :data-dir-path="mgmt.dataDirPath.value"
        />
      </section>
    </main>

    <GroupModal
      :open="modalOpen"
      :kind="modalKind"
      :initial-name="mgmt.selectedGroup.value?.name || ''"
      :mode="mgmt.mode.value"
      :busy="mgmt.busy.value"
      :pick-root="mgmt.pickRootDirectory"
      @close="modalOpen = false"
      @submit="onModalSubmit"
    />
  </div>
</template>

<style scoped>
.app-shell {
  min-height: 100vh;
  display: flex;
  flex-direction: column;
}

.topbar {
  background: var(--surface);
  border-bottom: 1px solid var(--line);
  padding: 10px 20px;
  display: flex;
  flex-wrap: wrap;
  justify-content: space-between;
  align-items: center;
  gap: 12px;
}

.brand,
.topbar-actions {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 10px;
}

.brand-icon {
  color: var(--copper);
}

.workspace {
  flex: 1;
  width: 100%;
  max-width: 1200px;
  margin: 0 auto;
  padding: 20px;
  display: grid;
  grid-template-columns: 270px 1fr;
  gap: 18px;
  align-items: start;
}

@media (max-width: 820px) {
  .workspace {
    grid-template-columns: 1fr;
  }
}

.content {
  display: flex;
  flex-direction: column;
  gap: 14px;
  min-width: 0;
}

.tabbar {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
}

.tab-count {
  background: rgba(255, 255, 255, 0.25);
  border-radius: 999px;
  padding: 0 6px;
  font-size: 11px;
}
</style>
