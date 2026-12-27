# ItemSync 设计概览

> 本文档描述 ItemSync 当前的精简架构与目标边界；领域术语以根目录 [GLOSSARY.md](../GLOSSARY.md) 为准，关键取舍见 `docs/adr/`。

## 1. 定位与设计原则

ItemSync 是面向个人设备的跨平台（Windows / Android）去中心化双向文件同步小工具，核心概念与安全模型对齐 [Syncthing](https://github.com/syncthing/syncthing)，但保持自研极简协议与轻量代码体量（不与官方 Syncthing 客户端线上互通）。

核心原则：

- **一套核心代码**：`packages/itemsync_core`（纯 Dart）承载领域模型、SQLite 元数据、内容寻址存储（CAS）、全量清单同步引擎、帧协议与局域网发现（见 [ADR-0001](adr/0001-dart-core-flutter-primary-vue-demo.md)）。
- **单一主端 + 可选演示端**：`app/`（Flutter）是 Windows 与 Android 的唯一主交互客户端；`web/`（Vue 3 + Vite）与桌面回环 `ManagementHttpServer` 仅作为课程设计演示与联调壳（见 [ADR-0001](adr/0001-dart-core-flutter-primary-vue-demo.md)）。
- **对齐 Syncthing 的安全底座**：节点以自签名 X.509 证书指纹标识身份，同步连接强制双向 TLS（mTLS）指纹固定与按组双向成对信任；为后续扩展远程同步（手动公网地址 / 中继转发）预留可插拔发现与传输层（见 [ADR-0002](adr/0002-syncthing-aligned-identity-and-trust.md)）。
- **简约同步内核**：全量清单 + 项级版本向量 + 墓碑 + 整文件流式传输 + 冲突副本 + 单一本地 CAS 文件版本历史 + 根级 `.isignore`（见 [ADR-0003](adr/0003-simple-full-manifest-bidirectional-sync.md)）。
- **轻量平台边界**：打开即用、按需同步；不做系统常驻守护、进程监听或重型后台保活（见 [ADR-0004](adr/0004-lightweight-on-demand-platform-scope.md)）。

## 2. 仓库与模块结构

仓库采用 Dart Pub Workspace（根目录 `pubspec.yaml`）管理 Dart/Flutter 工程，前端演示端独立位于 `web/`：

```text
packages/itemsync_core/   纯 Dart 核心库
  lib/src/domain/         标识类型（NodeId/DeviceId/GroupId/LogicalPath 等）、领域模型、VersionVector
  lib/src/path/           PathCodec（Windows 可逆百分号转义）与 PhysicalPathResolver
  lib/src/ignore/         .isignore 规则解析与匹配
  lib/src/store/          SqliteMetadataStore（9 表）与 FileSystemBlobStore（CAS）
  lib/src/sync/           FileScanner、LocalReconciler、SyncPlanner、LocalApplier、ConflictResolver、VersionHistoryService、SyncEngine、TriggerConfig
  lib/src/transport/      FrameCodec、FramePayloads、SyncTransportServer、SocketRemotePeer
  lib/src/discovery/      LanDiscovery（UDP 组播）与 PresenceTracker
  lib/src/management/     LocalPassword（PBKDF2-HMAC-SHA256）与 ManagementHttpServer
  lib/src/runtime/        NodeConfigStore、ItemSyncNode、LocalManagementBackend

app/                      Flutter 主客户端（Windows + Android）
  lib/state/              AppController（直调 ManagementBackend）与多语言偏好
  lib/ui/                 LockScreen、HomeShell（内外双层同步组布局）、GroupPanels、自定义无边框标题栏
  lib/platform/           DesktopWindowBridge（Windows）、AndroidPlatformBridge（Android）
  android/                极薄 Kotlin 原生层（MainActivity 目录选择 + SyncForegroundService 通知与组播锁）

web/                      标准 Vue 3 + TypeScript + Vite SFC 课程设计演示端（mock API 网络演示 / 桌面回环实机联调）
```

## 3. 数据模型与持久化

### 3.1 节点配置（`config.json` 与 `identity/`）

- `NodeIdentity` 首次启动时生成 ECDSA P-256 密钥对与自签名 X.509 v3 证书，原子持久化于 `<data>/identity/{cert.pem, key.pem}`，其 DER 的 SHA-256 即节点 `fingerprint`。
- `NodeConfigStore` 以原子临时文件重命名的方式持久化 `<data>/config.json`，包含：
  - 本机标识：`nodeId`、`deviceId`、`displayName`、`fingerprint`
  - 本机界面锁密码哈希：`passwordHash`（`pbkdf2-sha256$<iterations>$<salt>$<key>`，仅锁界面，不加密同步数据）
  - 同步组列表：`groups`（最多 `MAX_GROUPS = 5` 个；每组含不可变 8 位 `[a-z0-9]{8}` 组 ID、本地组名 `name`、唯一根目录 `rootPath`、`enabled`；禁止跨组相同或父子嵌套目录）
  - 按组证书指纹固定表：`trustedPeers`（`groupId -> { deviceId -> pinnedCertFingerprint }`）

### 3.2 元数据数据库（`<data>/itemsync.db`，SQLite WAL）

当前精简为 9 张表（见 `packages/itemsync_core/lib/src/store/metadata_store.dart`）：

| 表名 | 职责 |
| --- | --- |
| `sync_group` | 同步组元数据、本地逻辑时钟 `logical_clock`、根目录路径与 `.isignore` 快照 |
| `group_device` | 按 `(group_id, device_id)` 记录组内已知设备、证书指纹与最近在线时间 |
| `item` | 按 `(group_id, logical_path)` 唯一的同步项、类型（`FILE`/`DIRECTORY`）、当前版本与删除时间 |
| `item_vector` | 项级版本向量 `{node_id -> counter}` |
| `version` | 本机文件级版本历史记录（关联 `blob_hash`、大小、mtime、来源节点与向量） |
| `tombstone` | 删除墓碑及对应版本向量 |
| `conflict` | 未决与已决冲突记录（本机版本、远端版本、冲突副本路径 `copy_path` 与远端向量 `remote_vector`） |
| `trigger` | 组内同步规则（`ALARM` / `CONDITION`、JSON 配置与启用开关） |
| `sync_run` | 同步运行记录（三态 `RUNNING`/`COMPLETED`/`FAILED`、统计 JSON 与错误码） |

### 3.3 内容寻址存储（CAS）

文件内容按 SHA-256 存入 `<data>/blobs/<prefix>/<sha256>`（按哈希前两位分桶，写入 `<data>/tmp/` 临时文件后原子重命名），用于传输校验、内容去重与本机版本回滚。单文件默认保留最近 10 个版本（跳过当前版本与未解决冲突引用），淘汰版本、切换根目录或删除组时自动清理无引用 Blob。

## 4. 发现、传输与安全模型

### 4.1 发现层（可插拔扩展）

- **当前局域网发现**：`LanDiscovery` 使用 UDP 组播 `239.255.77.77:47809` 周期广播 JSON 通告（`v`、`nodeId`、`deviceId`、`name`、`groupIds`、`fingerprint`、`port`），`PresenceTracker` 按组维护在线状态并淘汰超时节点（默认 TTL 20 秒）。停用组与零组时不广播。
- **远程同步演进点**：发现层与传输连接解耦；后续支持远程同步时，仅需在发现/地址源层增加手动公网地址或中继地址解析，无需改动清单规划与本地应用逻辑。

### 4.2 帧协议

`FrameCodec` 使用 12 字节长度前缀帧头：

```text
[magic: 4B 'ISYN'][version: 1B = 1][type: 1B][reserved: 2B = 0][length: 4B BE][payload (<= 4 MiB)]
```

当前生效的帧类型：

- 通道绑定双向认证：`authChallenge(1)`（`nonce`、`serverFingerprint`） / `authProof(2)`（`groupId`、`certDer`、`signature`） / `authResult(14)`（`ok`、`trusted`）
- 远端信任查询：`trustStatusQuery(15)`（`groupId`） / `trustStatusReply(16)`（`groupId`、`trusted`）
- 连通检测：`ping(3)` / `pong(4)`
- 同步通知：`notify(9)`（`runId`、`groupId`、`clock`） / `notifyAck(10)`
- 清单交换：`manifestRequest(11)`（`groupId`） / `manifestPage(12)`（分页条目，500 条/页） / `manifestEnd(13)`（`totalEntries`）
- 文件拉取：`blobGet(5)`（`hash`、`offset`） / `blobChunk(6)`（`[hash:64B][offset:8B BE][data]`，64 KiB 双向流式分块） / `blobResult(7)`（`hash`、`ok`、`totalBytes`、`errorCode`）
- 通用错误：`error(8)`（`code`、`message`）

### 4.3 安全基线（对齐 Syncthing，见 ADR-0002）

- **设备身份**：由节点自签名 ECDSA P-256 X.509 证书 DER 的 SHA-256 指纹确定，静态数据保护依赖操作系统全盘加密。
- **传输加密与双向认证**：节点间默认强制启用 TLS 传输与服务器证书指纹固定；并在加密通道建立后立即执行绑定服务端证书指纹、随机挑战与组 ID 的客户端私钥签名认证（`AUTH_CHALLENGE` / `AUTH_PROOF` / `AUTH_RESULT`），避免依赖系统 CA 链的同时保证双方证书密码学验证。
- **按组双向信任与远端探测**：服务端对每条 `MANIFEST_REQUEST`、`BLOB_GET`、`NOTIFY` 实时复查 `(groupId, peerCertFingerprint)` 信任表与连接绑定组，未受信任或跨组请求一律拒绝（`unauthorized`）；设备列表通过同一端口的已认证通道并行探测在线设备的 `remoteTrust`（`TRUSTED` / `NOT_TRUSTED` / `UNKNOWN`）。
- **本机密码**：仅保护本机 UI 查看与操作，启动时锁定并支持手动锁定，不加密本地文件或数据库。

## 5. 同步流程与规则

1. **本地对账（`LocalReconciler`）**：递归扫描同步根，应用根级 `.isignore`（`.isignore` 本身参与同步且不可被忽略）；通过 `PathCodec` 将 Windows 非法字符/保留名/尾部空格点可逆转义回逻辑路径；对比本地数据库，更新变化项的版本向量、写入新 `FileVersion` 与 Blob，或为消失项记录 `Tombstone`。
2. **全量规划（`SyncPlanner`）**：向在线且已信任的对端拉取目标组全量清单，逐路径比较 `VersionVector`：
   - 远端严格更新 → `PullAction` 或 `DeleteLocalAction`
   - 本地严格更新 → 计入 `pendingPush`，本轮结束后向对端发送 `NOTIFY` 触发对方回拉
   - 向量不可比（并发修改或删改冲突）→ `ConflictAction`
3. **安全落盘与冲突副本（`LocalApplier`）**：
   - 拉取 Blob 并校验 SHA-256，写同目录临时文件后原子重命名替换目标文件。
   - 双边内容冲突时保留双方内容，生成带 `.conflict-<deviceId>-<yyyyMMdd-HHmmss>` 后缀的冲突副本并写入 `conflict` 表，供用户在界面裁决（`keep-local` / `keep-remote` / `keep-both`）。
4. **版本回滚（`VersionHistoryService`）**：从本地 CAS 恢复指定历史版本到目标路径，递增本机版本向量分量，作为新的本地变更参与后续同步。
5. **触发方式**：
   - 手动同步（单组 / 全部启用组）。
   - 目录监听规则（`{"type":"directory"}`）：监听同步根文件系统事件，经防抖后触发同步。
   - 闹钟规则（`{"type":"alarm","days":[...],"time":"HH:mm","zone":"..."}`）：按星期与时刻触发同步。

## 6. 平台边界

- **Windows**：Flutter 无边框桌面窗口（`DesktopWindowBridge`，含原生目录选择）；打开即运行节点与本地回环 HTTP 演示服务，退出窗口即结束进程。不包含系统托盘、注册表开机自启、锁屏撤会话或进程监控。
- **Android**：最低支持 Android 11（API 30）。Flutter 界面 + 极薄 Kotlin 原生层：`SyncForegroundService` 持有常驻通知与 `WifiManager.MulticastLock`；`MainActivity` 承接原生目录选择，按需引导授予 `MANAGE_EXTERNAL_STORAGE` 后调用系统 `ACTION_OPEN_DOCUMENT_TREE`，并将所选目录解析为真实物理路径回传 Dart 层。不包含开机广播、精确闹钟/WorkManager 复活等常驻保活能力。

## 7. 当前剩余待完善项

以下边界项尚未在当前版本落地，后续按需演进：

1. **远程同步适配层**：当前仅接入局域网 UDP 组播发现，尚未新增手动公网地址或中继转发适配（底层 TLS 与按组指纹固定已完成）。
2. **跨平台细粒度边界**：
   - 目录监听防抖当前固定 `500ms`，闹钟触发器按本机 `DateTime.now()` 比对，尚未按规则中的 `zone` 时区字段做跨时区换算。
   - Windows 超长路径 `\\?\` 前缀与大小写碰撞冲突副本生成（`PathCodec.windowsCaseFoldKey`）尚未接入落盘流程。
3. **Android 真机联调**：Android 端自签证书 TLS 同步与 Wi-Fi 组播发现仍需在真机局域网环境下完成端到端实测。
