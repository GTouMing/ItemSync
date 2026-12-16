# ItemSync Web 管理控制台（标准 Vue 3 + Vite 课程设计演示端）

本目录为标准 **Vue 3 + Vite + `.vue` 单文件组件（SFC）** 工程，作为课程设计答辩演示界面，同时支持：

1. **离线演示模式（默认）**：无需启动后端，直接在浏览器内存中模拟全部管理接口（默认演示密码 `itemsync`），可完整演示密码解锁、同步组管理、局域网设备与成对信任、手动同步、冲突处理、CAS 版本历史恢复与同步规则配置。
2. **实机联调模式**：构建产物位于 `web/dist/`；当启动 Flutter 桌面端（`app/`）时，Dart 本地回环 `ManagementHttpServer` 会自动托管 `web/dist/`，打开桌面端「本机设置」中显示的 `http://127.0.0.1:<port>` 即可自动切换为实机联调模式，直连真实 `ItemSyncNode`。

## 目录结构

```text
web/
  index.html
  vite.config.js
  package.json
  src/
    main.js
    App.vue
    api/managementClient.js      # 实机 HTTP 客户端 + 离线演示客户端
    composables/useManagement.js # 统一组合式状态管理
    components/                  # LockCard / GroupSidebar / GroupModal / Devices / Conflicts / History / Rules / Settings
    styles/theme.css             # 沿用 ItemSync 纸白与铜棕视觉变量
    devices.js / trust.js / sync.js / conflicts.js / removal.js / fixtures.js
  test/
    *.test.js                    # Node 原生单元测试
```

## 常用命令

在 `web/` 目录下执行（需要 Node.js 20+）：

```powershell
npm install
npm run dev      # 启动 Vite 开发服务器（离线演示模式，答辩推荐）
npm test         # 运行全部前端逻辑与接口客户端单元测试
npm run build    # 构建生产产物到 web/dist/（供 Flutter 桌面端内嵌托管）
npm run preview  # 本地预览生产构建产物
```
