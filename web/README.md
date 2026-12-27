# ItemSync Web 管理控制台（Vue 3 + TypeScript + Vite 课程设计演示端）

本目录为标准 **Vue 3 + TypeScript + Vite + `.vue` 单文件组件（SFC）** 工程，作为课程设计答辩演示界面，同时支持：

1. **离线 mock 演示模式（默认）**：运行 `npm run dev` 时由 Vite 中间件托管 `mock/mockApi.ts` 提供的 `/api/*` JSON 接口。演示客户端通过真实 `fetch` 请求与 mock API 交互（默认演示密码 `itemsync`），在浏览器 Network 面板中可直接观察全部前后端数据交互，覆盖密码解锁、同步组管理、局域网设备与成对信任、手动同步、冲突处理、CAS 版本历史恢复与同步规则配置。
2. **实机联调模式**：构建产物位于 `web/dist/`；当启动 Flutter 桌面端（`app/`）时，Dart 本地回环 `ManagementHttpServer` 会自动托管 `web/dist/`，打开桌面端「本机设置」中显示的 `http://127.0.0.1:<port>` 即可自动切换为实机联调模式，直连真实 `ItemSyncNode`，请求与响应遵循 `docs/管理接口契约.md`。

## 目录结构

```text
web/
  index.html
  vite.config.js                 # Vite + Vue 插件 + mock API 中间件
  mock/
    mockApi.ts                   # 内存 mock 后端，提供 /api/* JSON 接口
    viteMockPlugin.js            # 开发/预览服务器中间件适配
  src/
    main.ts
    App.vue
    env.d.ts
    types/management.ts          # 管理领域类型与 ManagementClient 接口
    api/managementClient.ts      # fetch 实机客户端 + /api mock 演示客户端
    composables/useManagement.ts # 统一组合式状态管理
    components/                  # LockCard / GroupSidebar / GroupModal / Devices / Conflicts / History / Rules / Settings
    sync.ts / conflicts.ts / fixtures.ts
    styles/theme.css             # ItemSync 纸白与铜棕视觉变量
  test/
    *.test.js                    # Node 原生单元测试（20 项）
  eslint.config.js
  .prettierrc.json
  tsconfig.json
```

## 常用命令

在 `web/` 目录下执行（需要 Node.js 22.18+，推荐 Node.js 24；测试直接运行 TypeScript 源码依赖原生类型剥离）：

```powershell
npm install
npm run dev          # 启动 Vite 开发服务器（默认 mock API 演示模式，答辩推荐）
npm run preview      # 预览生产构建产物（同样挂载 mock API 中间件）
npm test             # 运行全部前端逻辑与接口客户端单元测试（20 项）
npm run typecheck    # vue-tsc 类型检查
npm run lint         # ESLint 检查
npm run format:check # Prettier 格式检查
npm run format       # Prettier 自动格式化
npm run build        # 构建生产产物到 web/dist/（供 Flutter 桌面端内嵌托管）
```

## 演示模式与网络请求

- **解锁**：默认演示密码 `itemsync`；mock API 返回 `{ token }`，后续请求携带 `X-ItemSync-Session: demo-token`。
- **数据格式**：mock API 所有业务请求与响应均为 `application/json; charset=utf-8`；默认数据来自 `src/fixtures.ts`，每次启动为一份独立内存状态。
- **实机联调**：live 客户端遵循 `docs/管理接口契约.md`（请求体 `text/plain;charset=UTF-8`，业务响应 JSON）；演示模式使用 `/api/*` 独立前缀，两者通过 `ManagementClient` 抽象隔离，组件层不直接拼接 URL。
- **测试**：`test/demo-client.test.js` 通过注入 fetch 桩验证 mock 全流程网络请求、JSON 与令牌；`test/sync-conflicts.test.js` 覆盖同步与冲突状态机的失败映射、竞态及互斥逻辑。
