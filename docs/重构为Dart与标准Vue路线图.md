# ItemSync 重构为 Dart/Flutter + 标准 Vue 模板路线图

> 目标：先精简并收敛现有 Java/Web 逻辑，再完全使用 Dart/Flutter 重写核心与主交互端（覆盖 Windows + Android），最后将 `web/` 升级为标准 Vue 3 + Vite 模板用于课程设计演示。

## 总体原则

- `master` 保持为阶段一精简后的 Java 稳定基线（作为协议、同步算法与边界行为对照）；阶段二与阶段三在长期分支 `v2-dart` 上推进，待 `packages/itemsync_core` 核心引擎与网络层完成后渐进移除旧 Java/Gradle 目录。
- 保留**文件级版本历史与 CAS 恢复**、**双向同步与冲突副本**、**局域网直连（TLS + 成对信任）**、**本机密码锁界面**等核心能力。
- Android 端仅保留极薄原生层（前台保活服务与 Wi-Fi 组播锁），其余业务逻辑与界面全部收敛到 Dart/Flutter。
- 每完成一步精简或重写，都运行对应自动化测试验证，不带着未验证的改动进入下一阶段。

---

## 阶段一：精简现有代码与逻辑收敛

目标：去掉历史包袱和过度复杂的状态机，把系统行为收敛为最小、清晰、易用 Dart 复现的契约。

### 1.1 外围模块与冗余资源清理（已完成）

- [x] 移除 `cli/` 离线命令行模块及 [settings.gradle.kts](../settings.gradle.kts) 引用。
- [x] 移除 Android 过渡期 `debug/DebugAdminProvider` 与旧原生界面遗留的未引用资源文件。
- [x] 移除 Windows 进程监听触发器（`ProcessWatcher`、`ProcessDiff`、`TriggerConfig.ProcessEvent`、`PlatformCapability.PROCESS_WATCH`），触发器收敛为手动同步、定时闹钟与目录变更监听。
- [x] 将同步组两步冻结等待删除（`RemovalState`、`requestRemoval` / `cancelRemoval`、`/groups/{id}/removal` 轮询）简化为“二次确认 + 直接 `/groups/{id}/delete`（同步中返回 409）”。
- [x] 验证通过：`web/` 39 项单元测试与构建、Gradle 全模块单元测试通过。

### 1.2 下一批逻辑简化重点（已完成）

- [x] **清理历史配置与迁移兼容逻辑**（已完成并验证）
  - 移除 `DesktopConfig` / `AndroidSyncConfig` 中旧单组配置格式兼容与自动迁移代码。
  - 移除 `DesktopRuntime` 中的旧版口令迁移路径（Swing 迁移弹窗）。
  - 将 `MetadataMigrations`（`001`–`004` 四步历史迁移脚本）合并为单一干净的 `001_init.sql` Schema。
- [x] **收敛增量清单变更日志（`sinceSequence` / `ManifestCursor`）**（已完成并验证）
  - 移除 `item_change` / `sync_cursor` 表、`CursorRepository`、`ManifestSnapshot`、`sinceSequence` / `sequence` 协议字段与 `planPartial` 增量规划分支，统一为全量清单对比，并在 `pendingPush > 0` 时通知对端。
- [x] **固化统一管理接口契约文档**（已完成）
  - 已沉淀至 [管理接口契约.md](管理接口契约.md)，统一记录认证会话、同步组、设备与信任、同步/冲突/版本历史、规则与本机设置全部路由及状态码，作为阶段二 Dart 本地 HTTP 服务与阶段三标准 Vue 演示端的接口基准。
- [x] **第二轮深度死代码与兼容层清理**（已完成并验证）
  - 移除废弃 `peer` 表、`Peer` 领域模型与 `PeerRepository` / `SqlPeerRepository`。
  - 移除未使用的 `HELLO` / `HELLO_ACK` 帧类型与 `Hello` 载荷，以及 `JmDnsPeerDiscovery` 旧单组 `groupId` TXT 兼容分支。
  - 移除无生产调用方的单组旧外观 `SyncNode` 与中间接口 `PeerGroup`，统一使用 `SyncDevice` + `GroupRuntime`。
  - 移除 `DesktopReset`、`DesktopConfig.changeGroup` 及 `DesktopService` 中十余个旧单组重载方法。
  - 移除浏览器跨标签页票据接力（`/handoff`、`/claim`、`web/src/navigation.js`）。

**阶段一验收标准**：现有 Java 单元测试与 `web/` 前端测试全部通过；管理接口契约清晰无历史兼容分支。

---

## 阶段二：完全使用 Dart/Flutter 重写

目标：用纯 Dart 实现同步核心与网络传输，用 Flutter 实现 Windows + Android 主交互客户端，并内置本地回环 HTTP 管理服务供 Vue 演示端联调。

### 2.1 目标目录结构

```text
packages/
  itemsync_core/          # 纯 Dart 核心包（领域模型、SQLite 存储、扫描/规划/应用、CAS 版本、TLS 帧协议、发现、本地 HTTP 管理服务）
app/                      # Flutter 主客户端（Windows + Android 响应式 UI + 托盘/自启 + Android 极薄原生前台服务/组播锁）
web/                      # 标准 Vue 3 + Vite 课程设计演示端（阶段三升级）
```

### 2.2 分步实施顺序

1. **纯 Dart 核心引擎（`packages/itemsync_core`，已完成）**
   - [x] 领域模型、身份标识、规范化路径与 `.isignore` 规则。
   - [x] SQLite 元数据存储（`sqlite3`）与文件系统 CAS Blob 存储、版本历史与恢复。
   - [x] 本地扫描、双向同步规划、冲突副本生成与安全落地。
   - [x] 触发器调度（手动、定时闹钟、目录变更防抖）。
   - [x] 补齐与原 Java 版等价的 `dart test` 核心契约与同步测试。
2. **纯 Dart 网络、发现、节点编排与管理服务（已完成）**
   - [x] TLS + SHA-256 证书指纹固定（`SecureSocket` + `onBadCertificate`）与成对信任校验。
   - [x] 帧编解码协议与分块文件传输（`SyncTransportServer` / `SocketRemotePeer`）。
   - [x] 局域网 UDP 组播发现（`LanDiscovery`）与在线状态跟踪（`PresenceTracker`）。
   - [x] 本机密码哈希（PBKDF2-HMAC-SHA256）、会话令牌管理、`ItemSyncNode`、`LocalManagementBackend` 与 `ManagementHttpServer`（对齐 [管理接口契约.md](管理接口契约.md)）。
   - [x] 双节点端到端同步、冲突解决、版本恢复与 HTTP 管理集成测试。
3. **渐进移除旧 Java/Gradle 目录（已完成）**
   - [x] 在 `v2-dart` 上移除旧 Java/Gradle 模块（`master` 分支完整保留阶段一 Java 基线）。
4. **Flutter 主交互端（`app/`，已完成核心实现）**
   - [x] 桌面宽屏双栏 + 移动单栏响应式界面：解锁/设置密码、同步组管理、设备在线与双向信任、立即同步、冲突处理、版本历史恢复、同步规则、本机设置。
   - [x] 桌面端自动启动回环 `ManagementHttpServer`，供标准 Vue 演示端直连联调。
   - [x] Android 极薄原生 Kotlin 层：`SyncForegroundService` 前台保活、`WifiManager.MulticastLock` 组播锁与 `MethodChannel` 桥接。
   - [ ] Windows 系统托盘与开机自启注册表集成（按需后续补充）。

**阶段二验收标准**：`dart test` 全量通过；Windows 与 Android 双端可在局域网内互相发现、建立双向信任并完成双向文件同步、冲突处理与版本恢复。

---

## 阶段三：升级标准 Vue 模板（课程设计演示，已完成）

目标：将 `web/` 从定制 `esbuild` 单模板重构为标准 **Vue 3 + Vite + `.vue` 单文件组件** 工程，用于课程设计答辩演示。

1. **工程标准化（已完成）**：
   - [x] 移除定制 `esbuild` 脚本与 `src/page.html`，升级为标准 Vite + `@vitejs/plugin-vue` 工程（`src/App.vue`、`src/components/`、`src/composables/`、`src/api/`、`src/styles/`）。
2. **双模式演示支持（已完成）**：
   - [x] **离线演示模式**：基于浏览器内存模拟全部管理接口（默认演示密码 `itemsync`），无需后端即可演示密码解锁、同步组管理、设备信任、手动同步、冲突处理、CAS 版本历史恢复与同步规则。
   - [x] **实机联调模式**：自动探测并直连 Dart `ManagementHttpServer`（`http://127.0.0.1:<port>`），支持由 Flutter 桌面端直接托管 `web/dist/`。
3. **测试与文档（已完成）**：
   - [x] 保留全部既有领域状态测试并新增 `demo-client.test.js`，共 41 项单元测试全部通过；已更新 [web/README.md](../web/README.md) 补齐答辩运行说明。

**阶段三验收标准**：`npm test` 与 `npm run build` 通过；离线演示模式与连接 Dart 后端的实机模式均可正常演示全部核心流程。
