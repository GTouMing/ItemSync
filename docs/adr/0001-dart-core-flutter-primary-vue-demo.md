# 0001. 纯 Dart 核心 + Flutter 主客户端 + Vue 3 可选演示端

- Status: accepted

为了用一套精简代码同时覆盖 Windows 与 Android 并降低跨端维护成本，ItemSync 放弃原 Java 17 + Gradle 多模块与双端原生/浏览器管理页架构，改为纯 Dart 核心包（`packages/itemsync_core`）搭配 Flutter 跨平台主客户端（`app/`）；同时保留标准 Vue 3 + Vite 单文件组件工程（`web/`）与桌面回环 HTTP 接口，作为课程设计答辩用的可选演示壳。

## Considered Options

- **继续维护 Java 17 + Gradle + JavaFX/WebView**：需要分别适配桌面与 Android 两套 SQLite 驱动、两套界面壳以及 Android API 29 的 Java 语法兼容层，维护负担过重。
- **彻底移除 `web/` 只留 Flutter**：架构最纯粹，但当前仍需保留标准 Vue 3 演示端用于课程设计答辩展示。

## Consequences

- `packages/itemsync_core` 成为领域模型、存储、同步引擎与传输的唯一实现，Windows 与 Android 共享同一套 Dart 逻辑与 `sqlite3` 存储。
- `app/` 是唯一正式交互端，直接调用 `ManagementBackend`，不经过本地 HTTP 跳转。
- `web/` 与 `ManagementHttpServer` 仅作为桌面端可选演示/联调入口，不要求与 Flutter 端 1:1 复刻锁屏或全部交互细节。
- 旧 Java/Gradle 模块及相应文档不再维护（历史基线保留在 Git 历史与 `master` 分支）。
