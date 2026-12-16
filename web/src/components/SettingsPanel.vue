<script setup>
defineProps({
  mode: { type: String, required: true },
  nodeStatus: { type: Object, default: null },
  dataDirPath: { type: String, default: '' },
});
</script>

<template>
  <div class="stack">
    <section class="card">
      <h3>本机节点信息</h3>
      <dl v-if="nodeStatus" class="kv-list">
        <dt>运行模式</dt>
        <dd>{{ mode === 'live' ? '实机联调（Dart ManagementHttpServer）' : '离线课程设计演示（浏览器内存模拟）' }}</dd>
        <dt>节点名称</dt>
        <dd>{{ nodeStatus.displayName }}</dd>
        <dt>Node ID</dt>
        <dd class="mono">{{ nodeStatus.nodeId }}</dd>
        <dt>Device ID</dt>
        <dd class="mono">{{ nodeStatus.deviceId }}</dd>
        <dt>局域网同步端口</dt>
        <dd class="mono">{{ nodeStatus.port }}</dd>
        <dt>证书指纹 (SHA-256)</dt>
        <dd class="mono break">{{ nodeStatus.fingerprint }}</dd>
        <dt>数据目录</dt>
        <dd class="mono break">{{ dataDirPath || '未提供' }}</dd>
      </dl>
    </section>

    <section class="card">
      <h3>架构说明（课程设计答辩参考）</h3>
      <p class="muted arch-text">
        ItemSync 采用无中心局域网对等架构：纯 Dart 核心引擎 <code>itemsync_core</code> 负责 SQLite
        元数据、CAS 内容寻址版本库、版本向量同步规划、TLS 指纹固定与 UDP 组播发现；Flutter 提供 Windows
        与 Android 统一主客户端，并向本机回环地址暴露管理 HTTP 契约供标准 Vue 3 + Vite 控制台联调演示。
      </p>
    </section>
  </div>
</template>

<style scoped>
.stack {
  display: flex;
  flex-direction: column;
  gap: 14px;
}

.kv-list {
  margin: 12px 0 0;
  display: grid;
  grid-template-columns: 160px 1fr;
  gap: 8px 12px;
}

.kv-list dt {
  color: var(--muted);
  font-size: 13px;
}

.kv-list dd {
  margin: 0;
}

.break {
  overflow-wrap: anywhere;
}

.arch-text {
  margin-top: 8px;
  line-height: 1.7;
}
</style>
