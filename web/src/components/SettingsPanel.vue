<script setup lang="ts">
/**
 * 本机设置面板组件。
 *
 * 展示两类只读信息：本机节点身份（运行模式、节点名称、Node/Device ID、同步端口、
 * 证书指纹与数据目录），以及面向课程设计答辩的架构说明。组件不触发任何接口请求，
 * 所有数据由父级状态层加载后通过 props 传入。
 *
 * Props:
 * - mode: 当前运行模式（demo 离线演示 / live 实机联调）
 * - nodeStatus: 节点状态对象，未加载时为 null
 * - dataDirPath: 本机数据目录路径，空字符串或未提供时展示占位文案
 */
import type { ManagementMode, NodeStatus } from '../types/management.ts';

withDefaults(
  defineProps<{
    /** 当前前端运行模式。 */
    mode: ManagementMode;
    /** 后端返回的节点状态；加载完成前为 null。 */
    nodeStatus: NodeStatus | null;
    /** 后端返回的数据目录路径。 */
    dataDirPath?: string;
  }>(),
  { dataDirPath: '' }
);
</script>

<template>
  <!-- 设置面板纵向堆叠两张卡片 -->
  <div class="stack">
    <!-- 本机节点信息卡片：仅当节点状态加载完成后展示键值列表 -->
    <section class="card">
      <h3>本机节点信息</h3>
      <dl v-if="nodeStatus" class="kv-list">
        <!-- 当前模式：明确区分离线演示与真实 Dart 管理服务 -->
        <dt>运行模式</dt>
        <dd>
          {{
            mode === 'live'
              ? '实机联调（Dart ManagementHttpServer）'
              : '离线课程设计演示（浏览器内存模拟）'
          }}
        </dd>
        <!-- 节点身份信息：Node ID 与 Device ID 用于成对信任定位对端 -->
        <dt>节点名称</dt>
        <dd>{{ nodeStatus.displayName }}</dd>
        <dt>Node ID</dt>
        <dd class="mono">{{ nodeStatus.nodeId }}</dd>
        <dt>Device ID</dt>
        <dd class="mono">{{ nodeStatus.deviceId }}</dd>
        <!-- 运行网络与证书指纹信息 -->
        <dt>局域网同步端口</dt>
        <dd class="mono">{{ nodeStatus.port }}</dd>
        <dt>证书指纹 (SHA-256)</dt>
        <dd class="mono break">{{ nodeStatus.fingerprint }}</dd>
        <!-- 本机数据目录：与用户同步根目录相互隔离 -->
        <dt>数据目录</dt>
        <dd class="mono break">{{ dataDirPath || '未提供' }}</dd>
      </dl>
    </section>

    <!-- 架构说明卡片：给答辩讲解提供项目整体背景 -->
    <section class="card">
      <h3>架构说明（课程设计答辩参考）</h3>
      <p class="muted arch-text">
        ItemSync 采用无中心局域网对等架构：纯 Dart 核心引擎 <code>itemsync_core</code>
        负责 SQLite 元数据、CAS 内容寻址版本库、版本向量同步规划、TLS 指纹固定与 UDP
        组播发现；Flutter 提供 Windows 与 Android 统一主客户端，并向本机回环地址暴露管理 HTTP
        契约供标准 Vue 3 + Vite 控制台联调演示。
      </p>
    </section>
  </div>
</template>

<style scoped>
/* 设置面板纵向堆叠卡片 */
.stack {
  display: flex;
  flex-direction: column;
  gap: 14px;
}

/* 键值列表采用两列网格：左侧标签、右侧值 */
.kv-list {
  margin: 12px 0 0;
  display: grid;
  grid-template-columns: 160px 1fr;
  gap: 8px 12px;
}

/* 左侧标签使用次要文字颜色 */
.kv-list dt {
  color: var(--muted);
  font-size: 13px;
}

/* 去除浏览器默认 dd 外边距 */
.kv-list dd {
  margin: 0;
}

/* 长文本（指纹、路径）允许任意位置换行 */
.break {
  overflow-wrap: anywhere;
}

/* 架构说明段落放宽行高提升可读性 */
.arch-text {
  margin-top: 8px;
  line-height: 1.7;
}
</style>
