# ItemSync

ItemSync 是面向 Windows 和 Android 的轻量去中心化双向文件同步小工具。架构概念与安全边界对齐 [Syncthing](https://github.com/syncthing/syncthing)（不与官方 Syncthing 客户端线上互通），以纯 Dart 实现共享同步核心，以 Flutter 提供双端统一主客户端，并附带标准 Vue 3 + Vite 管理控制台用于课程设计演示。

> 项目仍在开发中。请先使用独立测试目录验证，并保留重要文件的独立备份；文件同步不能代替备份。

## 当前能力与边界

| 模块 | 当前实现 |
| --- | --- |
| `packages/itemsync_core` | 领域模型、项级版本向量、`.isignore`（扫描与应用双重过滤）、Windows 路径可逆转义、SQLite（9 表）元数据存储、CAS 文件级版本历史（默认近 10 版淘汰与孤儿 Blob GC）、全量清单双向同步与冲突副本、自签名 ECDSA P-256 X.509 证书、默认 TLS + 通道绑定双向认证与入站信任拦截、流式分块传输、UDP 组播发现、PBKDF2 本机界面锁与回环 HTTP 管理服务 |
| `app/` | Flutter Windows / Android 主客户端：本机密码锁屏、同步组增删改启停（含目录选择）、组内设备在线列表与本地信任开关、手动同步、冲突裁决、版本历史恢复、目录监听与定时闹钟规则、中英双语切换、Windows 一体化无边框标题栏、Android 前台通知、Wi-Fi 组播锁与原生目录选择 |
| `web/` | 标准 Vue 3 + TypeScript + Vite 单文件组件演示端：默认通过 Vite mock API（`/api/*` JSON + `fetch`）离线演示（默认密码 `itemsync`），也可直连桌面端回环 `ManagementHttpServer` 实机联调 |

当前定位与已知限制：

- **轻量按需工具**：打开即用、按需同步；不包含 Windows 托盘/开机自启、系统锁屏撤会话、进程监听触发器，也不包含 Android 开机自启与强保活。Android 目录选择通过系统“所有文件访问权限”（`MANAGE_EXTERNAL_STORAGE`）获取真实物理路径，因此最低支持 Android 11（API 30）（见 [ADR-0004](docs/adr/0004-lightweight-on-demand-platform-scope.md)）。
- **安全与演进边界**：节点间默认启用自签名 X.509 证书 TLS 传输、通道绑定双向认证与按组双向指纹信任（首次信任为 TOFU）；当前仅接入局域网 UDP 组播发现，远程公网/中继适配与 Android 真机联调见 [设计概览：当前剩余待完善项](docs/design.md#7-当前剩余待完善项)。
- **本机密码定位**：本机密码仅锁定界面查看与操作，不加密同步根文件或本地数据库；静态数据安全依赖操作系统全盘加密。

## 仓库结构

```text
packages/itemsync_core/   纯 Dart 同步核心与本地回环管理服务
app/                      Flutter Windows + Android 主客户端
web/                      标准 Vue 3 + Vite 课程设计演示端（说明见 web/README.md）
GLOSSARY.md               领域词汇表
docs/
  design.md               架构设计、同步流程与当前代码缺口清单
  管理接口契约.md          桌面端回环 HTTP 演示契约
  adr/                    核心架构决策记录（0001–0004）
```

## 本地运行与测试

前置条件：

- Dart SDK `^3.6.0` 与 Flutter SDK（Windows 桌面构建需 Visual Studio C++ 桌面工具链；Android 构建需配置 Android SDK，运行需 Android 11 / API 30 及以上）。
- 运行或构建 `web/` 演示端需要 Node.js 22.18+（推荐 24）与 npm；单元测试直接运行 TypeScript 源码依赖原生类型剥离。

### 1. 安装依赖与核心测试

在仓库根目录执行（Dart Pub Workspace 会统一解析 `packages/itemsync_core` 与 `app`）：

```powershell
dart pub get
dart test packages/itemsync_core/test
```

### 2. 运行 Flutter 客户端与测试

在 `app/` 目录下执行：

```powershell
flutter test
flutter run -d windows
```

构建 Android 调试包：

```powershell
flutter build apk --debug
```

### 3. 运行 Vue 3 演示端与测试

在 `web/` 目录下执行（详细说明见 [web/README.md](web/README.md)）：

```powershell
npm install
npm test
npm run typecheck
npm run lint
npm run format:check
npm run dev      # 启动 mock API 演示模式（默认密码 itemsync，经 /api 发送 fetch 请求）
npm run build    # 构建生产产物到 web/dist/，供 Flutter 桌面端托管联调
```

## 文档索引

- [领域词汇表](GLOSSARY.md)：项目唯一术语定义。
- [设计概览](docs/design.md)：整体架构、数据模型、同步流程、平台边界与当前代码缺口。
- [管理接口契约](docs/管理接口契约.md)：桌面端回环 HTTP 管理服务接口约定。
- 核心 ADR：
  - [0001：纯 Dart 核心 + Flutter 主客户端 + Vue 3 可选演示端](docs/adr/0001-dart-core-flutter-primary-vue-demo.md)
  - [0002：对齐 Syncthing 的证书身份、mTLS 指纹固定与按组双向信任](docs/adr/0002-syncthing-aligned-identity-and-trust.md)
  - [0003：全量清单 + 版本向量 + 整文件流式传输的简约双向同步](docs/adr/0003-simple-full-manifest-bidirectional-sync.md)
  - [0004：打开即用、按需同步的轻量平台边界](docs/adr/0004-lightweight-on-demand-platform-scope.md)
- [开发约定](AGENTS.md)

## 许可证

除另有声明外，ItemSync 的原创源码和文档采用 **Mozilla Public License 2.0（MPL-2.0）**，完整条款见 [LICENSE](LICENSE)。第三方依赖与运行时保留其各自许可证。
