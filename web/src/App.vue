<script setup lang="ts">
/**
 * 应用根组件。
 *
 * 负责组装整体页面骨架：顶部品牌与模式切换栏、左侧同步组侧边栏、右侧功能区标签页
 * （设备与信任、冲突处理、版本历史、同步规则、本机设置）以及新建/加入/重命名弹窗。
 * 所有业务状态与网络请求都委托给 `useManagement` 组合式函数，子组件通过 props 接收数据、
 * 通过事件向上触发动作，保持组件之间的低耦合与可复用性。
 *
 * 页面状态流：
 * - `authState` 不为 unlocked 时只渲染 `LockCard`；
 * - 解锁后渲染 `workspace`：左侧 `GroupSidebar` 控制组选择与全量同步，右侧按 `activeTab`
 *   条件渲染对应业务面板；
 * - 顶部错误/成功提示条直接读取 `mgmt.error` / `mgmt.notice`，关闭时调用 `clearFeedback`；
 * - 弹窗统一由 `GroupModal` 承载，`modalKind` 只决定表单布局，提交后由 `onModalSubmit` 分发。
 *
 * 设计要点：
 * - 根组件不保存业务实体数据，仅保存纯 UI 状态（当前标签页、弹窗开关与用途）；
 * - 每个业务面板的 props/events 与 `types/management.ts` 中的接口类型一一对应；
 * - 所有网络调用均在状态层完成，组件层没有 fetch 或 URL 拼接，便于测试和复用。
 */

import { ref, onMounted } from 'vue';
import { Layers, RefreshCw, Lock } from '@lucide/vue';
import { useManagement } from './composables/useManagement.ts';
import type { GroupFormKind, GroupFormPayload } from './types/management.ts';
import LockCard from './components/LockCard.vue';
import GroupSidebar from './components/GroupSidebar.vue';
import GroupModal from './components/GroupModal.vue';
import DevicesSection from './components/DevicesSection.vue';
import ConflictsSection from './components/ConflictsSection.vue';
import HistorySection from './components/HistorySection.vue';
import RulesSection from './components/RulesSection.vue';
import SettingsPanel from './components/SettingsPanel.vue';

/** 右侧功能区标签页标识。 */
type WorkspaceTab = 'devices' | 'conflicts' | 'history' | 'rules' | 'settings';

/** 标签页定义：key 供状态判断，label 为页面展示文案。 */
interface TabDefinition {
  key: WorkspaceTab;
  label: string;
}

/**
 * 管理控制台组合式状态：包含全部响应式数据与动作函数。
 *
 * 根组件本身不直接调用任何接口，只做两件事：
 * 1. 通过 props 把响应式数据传给侧边栏、各业务面板与弹窗；
 * 2. 通过事件把子组件动作转交 mgmt 的对应方法，并在成功后关闭弹窗或切换标签页。
 */
const mgmt = useManagement();
const activeTab = ref<WorkspaceTab>('devices');
const modalOpen = ref(false);
const modalKind = ref<GroupFormKind>('create');

/**
 * 右侧标签页配置：顺序与模板中渲染顺序一致。
 *
 * key 使用联合类型约束，新增标签时编译器会提示补全面板分支；
 * label 仅面向中文界面展示，如后续需要国际化的可迁移为文案字典。
 */
const tabs: TabDefinition[] = [
  { key: 'devices', label: '概览与设备' },
  { key: 'conflicts', label: '冲突处理' },
  { key: 'history', label: '版本历史' },
  { key: 'rules', label: '同步规则' },
  { key: 'settings', label: '本机设置' },
];

/**
 * 组件挂载后自动探测运行模式并初始化认证状态。
 *
 * `bootstrap` 内部会根据当前访问来源决定 live 或 demo：由 Dart ManagementHttpServer 托管时
 * 自动进入实机联调；通过 Vite dev/preview 打开的常规演示地址则进入 demo 并请求 mock API。
 * 使用 `void` 明确表示不等待初始化完成，界面先渲染 checking 状态由状态层决定后续切换。
 */
onMounted(() => {
  void mgmt.bootstrap();
});

/**
 * 打开新建/加入/重命名弹窗并记录表单用途。
 *
 * modalKind 决定 GroupModal 显示的字段集合与标题，重复打开时组件内部会按 kind 重置输入；
 * 关闭弹窗只修改 modalOpen，不保留上次未提交的表单状态。
 */
function openModal(kind: GroupFormKind): void {
  modalKind.value = kind;
  modalOpen.value = true;
}

/**
 * 处理弹窗提交：按表单用途分发到状态层对应动作。
 *
 * 只有操作成功时才关闭弹窗，失败时保留用户输入供修改；状态层会在顶部显示失败原因。
 * 三个分支对应 GroupFormKind 的全部取值，使用独立 if 分支保持可读性并便于后续扩展字段。
 */
async function onModalSubmit(payload: GroupFormPayload): Promise<void> {
  let ok = false;
  if (payload.kind === 'create') {
    ok = await mgmt.createGroup(payload.name, payload.rootPath);
  } else if (payload.kind === 'join') {
    ok = await mgmt.joinGroup(payload.groupId, payload.name, payload.rootPath);
  } else if (payload.kind === 'rename') {
    ok = await mgmt.renameSelectedGroup(payload.name);
  } else if (payload.kind === 'root') {
    ok = await mgmt.changeSelectedGroupRoot(payload.rootPath);
  }
  if (ok) modalOpen.value = false;
}

/**
 * 移除同步组前弹出浏览器确认框，防止误操作丢失组配置。
 *
 * 此时仅删除后端元数据与设备信任记录，磁盘同步目录文件保留；
 * 因此确认文案明确提示“本地目录文件会被保留”，降低用户对数据丢失的担忧。
 */
async function confirmDeleteGroup(): Promise<void> {
  const group = mgmt.selectedGroup.value;
  if (!group) return;
  if (window.confirm(`确认移除同步组「${group.name}」？本地目录文件会被保留。`)) {
    await mgmt.deleteSelectedGroup();
  }
}
</script>

<template>
  <!-- 页面外壳：顶部栏固定，下方根据鉴权状态切换锁屏卡片或主工作区 -->
  <div class="app-shell">
    <!--
      顶部栏：
      - 左侧展示品牌图标、项目名与当前运行模式徽章（实机联调 / 离线演示）；
      - 右侧提供模式切换按钮，以及解锁后可见的刷新与锁定入口；
      - 所有按钮在 busy 状态禁用，避免模式切换或刷新与当前请求并发。
    -->
    <header class="topbar">
      <div class="brand">
        <Layers :size="20" class="brand-icon" />
        <strong>ItemSync</strong>
        <!-- 通过颜色区分实机联调（ok）与离线演示（warn） -->
        <span class="badge" :class="mgmt.mode.value === 'live' ? 'ok' : 'warn'">
          {{ mgmt.mode.value === 'live' ? '实机联调模式' : '离线演示模式' }}
        </span>
      </div>

      <div class="topbar-actions">
        <!-- 演示与实机联调双向切换；切换后重新探测认证状态 -->
        <button
          type="button"
          :disabled="mgmt.busy.value"
          @click="mgmt.initMode(mgmt.mode.value === 'demo' ? 'live' : 'demo')"
        >
          切换为{{ mgmt.mode.value === 'demo' ? '实机联调' : '离线演示' }}
        </button>

        <!-- 仅解锁状态下显示刷新与锁定入口 -->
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

    <!-- 未解锁时展示锁屏卡片，提交事件由状态层统一处理 -->
    <LockCard
      v-if="mgmt.authState.value !== 'unlocked'"
      :mode="mgmt.mode.value"
      :auth-state="mgmt.authState.value"
      :busy="mgmt.busy.value"
      :error="mgmt.error.value"
      @submit="mgmt.submitPassword"
    />

    <!--
      解锁后展示主工作区：
      - 左侧 GroupSidebar 负责同步组列表、选中切换与“同步全部”；
      - 右侧内容区依次展示顶部反馈条、功能标签栏和当前激活的业务面板；
      - 组件之间只通过 props/events 通信，所有数据修改请求都转发给 mgmt 状态层。
    -->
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
        <!-- 顶部反馈条：错误优先于普通成功提示分别占位 -->
        <div v-if="mgmt.error.value" class="alert error" role="alert">
          <span>{{ mgmt.error.value }}</span>
          <button type="button" @click="mgmt.clearFeedback">关闭</button>
        </div>
        <div v-if="mgmt.notice.value" class="alert info" role="status">
          <span>{{ mgmt.notice.value }}</span>
          <button type="button" @click="mgmt.clearFeedback">关闭</button>
        </div>

        <!--
          功能标签页切换栏：
          - 五个标签与 WorkspaceTab 联合类型一一对应；
          - 冲突标签在存在未解决冲突时显示数量徽章，提醒用户优先处理；
          - activeTab 只保存在根组件，不持久化，刷新后可重新进入默认“概览与设备”。
        -->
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

        <!--
          各业务面板按当前标签页条件渲染，保持互相独立的 props/events 约定：
          - DevicesSection：同步组状态、设备列表、信任开关与组操作；
          - ConflictsSection：未解决冲突列表与三种裁决操作；
          - HistorySection：历史文件列表、版本快照与恢复；
          - RulesSection：规则列表与新增规则表单；
          - SettingsPanel：节点身份、数据目录与架构说明（只读展示）。
        -->
        <DevicesSection
          v-if="activeTab === 'devices'"
          :group="mgmt.selectedGroup.value"
          :status="mgmt.groupStatus.value"
          :devices="mgmt.devices.value"
          :busy="mgmt.busy.value"
          @sync="mgmt.syncSelectedGroup"
          @rename="openModal('rename')"
          @change-root="openModal('root')"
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

    <!--
      全局表单弹窗：新建 / 加入 / 重命名复用同一个 GroupModal。
      pick-root 透传状态层的目录选择动作；submit 由 onModalSubmit 根据 kind 分发，
      成功后才关闭弹窗，失败则保留用户输入并在顶部反馈条显示接口错误。
    -->
    <GroupModal
      :open="modalOpen"
      :kind="modalKind"
      :initial-name="mgmt.selectedGroup.value?.name || ''"
      :initial-root="mgmt.groupStatus.value?.root || ''"
      :mode="mgmt.mode.value"
      :busy="mgmt.busy.value"
      :pick-root="mgmt.pickRootDirectory"
      @close="modalOpen = false"
      @submit="onModalSubmit"
    />
  </div>
</template>

<style scoped>
/*
 * 根布局样式。
 *
 * 该部分只定义应用级栅格与顶部栏，具体面板外观位于各组件 scoped style 中；
 * 响应式断点 820px 用于在窄屏下将侧边栏与内容区改为上下排列，保证移动端可操作。
 */

/* 应用外壳占满视口，纵向分为顶部栏与主区域 */
.app-shell {
  min-height: 100vh;
  display: flex;
  flex-direction: column;
}

/*
 * 顶部栏样式：在宽屏下品牌区与操作区两端对齐；
 * 小屏下 wrap 自动换行，避免刷新、锁定与模式切换按钮被挤出视口。
 */
/* 顶部栏：品牌与操作按钮分列左右 */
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

/* 品牌区与操作区都使用横向弹性排列 */
.brand,
.topbar-actions {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 10px;
}

/* 品牌图标使用强调色 */
.brand-icon {
  color: var(--copper);
}

/*
 * 工作区栅格：左侧固定 270px 侧边栏，右侧内容区占据剩余空间；
 * 最大宽度 1200px 在宽屏下居中，避免答辩投影时内容被拉伸过宽。
 */
/* 主工作区：左侧固定宽度侧边栏 + 右侧内容区，居中限制最大宽度 */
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

/* 窄屏时侧边栏与内容区切换为上下堆叠 */
@media (max-width: 820px) {
  .workspace {
    grid-template-columns: 1fr;
  }
}

/*
 * 内容区与标签栏样式：
 * - 内容区始终纵向堆叠（反馈条 → 标签栏 → 面板），min-width: 0 防止长文本撑破栅格；
 * - 标签栏允许换行，保证窄屏时五个标签仍可点击；
 * - 冲突数量徽章使用半透明底色，叠加在 primary 按钮上仍有足够对比度。
 */
/* 内容区纵向排列反馈条、标签栏与当前面板 */
.content {
  display: flex;
  flex-direction: column;
  gap: 14px;
  min-width: 0;
}

/* 标签栏按钮允许换行 */
.tabbar {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
}

/* 冲突数量徽章使用半透明白底圆形胶囊 */
.tab-count {
  background: rgba(255, 255, 255, 0.25);
  border-radius: 999px;
  padding: 0 6px;
  font-size: 11px;
}
</style>
