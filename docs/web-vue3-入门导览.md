# ItemSync 管理页 Vue 3 入门导览

按「从零往上」的顺序讲：先看最外层的外壳，再一层层往里，最后做对比。所有术语第一次出现时给出全称。

## 第零层：先建立心智模型

这个前端不是「一个网站」，而是**随应用一起安装的本地管理界面**。

它的全部职责是四件事：设置或输入本机密码、创建或加入同步组、查看某组的设备状态、开关开机自启。文件同步本身完全在 Java 里跑，Vue 一行都不碰。

物理形态：编译完成后是**三个超文本标记语言文件 + 两个脚本 + 一个样式表**，可以直接用浏览器以本地文件方式打开。运行时不需要服务器，不需要联网，也不需要安装任何前端工具。

---

## 第一层：三个超文本标记语言外壳（最外层）

这是最容易被忽略但最重要的一层——**三个外壳共用同一份内部代码**。

| 文件 | 绑定脚本 | 用途 |
|---|---|---|
| [`web/index.html`](../web/index.html) | `preview.js`、`preview.css` | 固定数据的交互预览，**不交付** |
| [`web/live.html`](../web/live.html) | `live.js`、`live.css` | Windows 本机管理页，由系统浏览器打开 |
| [`web/android.html`](../web/android.html) | `live.js`、`live.css` | 安卓应用内嵌页 |

三个文件的正文都只有一行：

```html
<div id="app"></div><script src="/live.js" defer></script>
```

含义是：页面本身没有任何内容，所有界面都由 [`web/src/live.js`](../web/src/live.js) 在挂载点 `#app` 里生成。

[`web/android.html`](../web/android.html) 唯一多出来的东西是根元素上的 `data-platform="android"`。[`web/src/live.js`](../web/src/live.js) 第一行读到它，就决定「这次要用安卓的原生通道通信，而不是网络请求」。

顺带一提，[`web/index.html`](../web/index.html) 里写了内容安全策略（Content Security Policy，浏览器用来限制页面能加载什么资源的规则），其中 `connect-src 'none'` 表示这个预览页**禁止任何网络请求**——故意的，防止误把预览当真实接口。

---

## 第二层：模板 `web/src/page.html`

这是一个普通文件，后缀是 `.html`，但内容是 Vue 的模板语法。

它还有一个反常识的地方：**它不是单文件组件**（Single File Component，把模板、脚本、样式写在同一个 `.vue` 文件里的写法——这个项目一个都没有）。模板是独立的，脚本是独立的。

模板里能看到的 Vue 语法就那么几类：

- `v-if` / `v-else-if` / `v-else`：整个应用的「页面切换」全靠它
- `v-for`：渲染组列表和设备表格
- `v-model`：密码、组名、组标识的输入
- `@click` / `@submit.prevent` / `@change`：事件
- `:class` / `:disabled` / `:aria-current`：动态属性
- `{{ }}`：文本插值
- `<component :is="...">`：按设备类型动态选图标组件

整个文件是一个四分支结构，从顶到底：

1. 正在选择目录 / 正在确认解锁状态 → 一张等待页
2. `blocked` 为真 → 门禁页（设密码、解锁、或「暂时无法确认」加重试）
3. 否则 → 工作区（左侧组列表 + 右侧内容）
4. 工作区内部再按 `form` 变量在「组详情 / 创建 / 加入 / 改名」之间切换

**这就是它没有路由的原因**：所谓「页面」只是一个变量的不同取值。

关键点：这个模板在**构建时**就被编译成了普通 JavaScript 函数。运行的时候浏览器里没有模板编译器，只有编译结果。这是体积和启动速度上的取舍。

---

## 第三层：两个入口脚本

### `web/src/live.js` —— 真正的产品入口

结构非常统一，就是一句话：

```js
createApp({ render, components: {...}, setup() { ... } }).mount('#app');
```

逐个零件解释：

- `render` 来自第二层的模板编译产物
- `components` 是把图标组件注册进来（图标来自 `@lucide/vue` 这个组件库）
- `setup()` 是组合式应用程序接口（Composition API）的写法：所有状态和逻辑写在里面，最后 `return` 一个对象，模板直接使用这个对象上的名字
- `.mount('#app')` 把整个应用挂到那个空 div 上

`setup()` 里做了这些事：

**（1）状态**
用 `ref` 声明普通响应式值（当前场景、密码、组列表、表单模式、错误信息……），用 `shallowRef` 声明**只关心整体替换、不需要深度监听**的值（设备页状态、开机自启状态）——后者是性能取舍。

**（2）授权代际号 `epoch`**
这是全文件最需要理解的设计。它是一个整数，每次锁定就加一。所有异步请求返回后第一件事都是检查「我的版本号还算数吗」，不算数就直接丢弃结果。

作用：锁定后，之前发出的请求即使慢吞吞回来，也不能把设备数据重新刷到屏幕上。

**（3）统一请求函数 `api`**
一行分流：

```js
const api = (path, body) => android
  ? androidPort.request(path, token, body)
  : fetch(path, { method: 'POST', ... });
```

安卓走原生通道，Windows 走本机网络请求。**两条完全不同的传输路径被包装成同一个形状**，所以后面几十处业务代码两边共用，一句都不用分叉。

**（4）两组指针管理**
`onMounted` 里注册所有监听（页面可见性变化、窗口获得/失去焦点、页面卸载与恢复），`onUnmounted` 里一一注销并停掉十五秒定时刷新。这是「组件销毁要清理」的标准动作。

**（5）暴露给模板**
最后 `return` 出一个大对象，含状态、方法、以及两个 `computed`（`blocked`、`group`）。模板里出现的每个名字都在这里。

### `web/src/main.js` —— 预览入口

结构和 [`web/src/live.js`](../web/src/live.js) 几乎一样，差别是：

- 不联网，数据来自 [`web/src/fixtures.js`](../web/src/fixtures.js)
- 把「真实请求」替换成直接返回假数据
- 多一个场景下拉框，用来切换「正常 / 查询失败 / 授权不确定 / 已锁定 / 首次设置 / 无组」六种状态

它的价值是：**让设计和交互评审不需要跑后端**。所以它不打包进任何交付物。

---

## 第四层：三个不依赖 Vue 的纯逻辑文件

这一层是架构重心。它们**没有一行 Vue 代码**，这是刻意的。

### `web/src/devices.js` —— 设备页状态机

导出 `devicePage(read, now, changed)`，用闭包保存三样东西：当前状态、按组缓存、修订号。

状态有六种：`idle`（空闲）、`loading`（加载中）、`ready`（就绪）、`stale`（上次结果）、`failed`（从未成功）、`deleted`（组已删）。

核心手法和 [`web/src/live.js`](../web/src/live.js) 的 `epoch` 同源——`revision` 修订号：

```js
const request = ++revision;
const rows = await read(group);
if (request !== revision) return;   // 迟到的结果直接扔掉
```

这套逻辑还区分了两种失败：**组被删了**（`deleted`）和**查询不通**（`unavailable`）。后者又分两种情况：有上次成功结果就显示 `stale` 并保留时间戳，从来没有成功过就是 `failed`。这条区分直接对应产品要求「不能把查询失败说成设备离线」。

**为什么放这里而不是组件里？** 因为它不依赖 Vue，可以被 Node 自带的测试运行器直接测试。[`web/test/devices.test.js`](../web/test/devices.test.js) 里五个用例专门打竞态、失败降级、授权撤销。这是全项目唯一有单元测试的前端模块。

### `web/src/android-management.js` —— 原生通道封装

安卓内嵌页不能用网络请求，只能用浏览器提供给原生应用的消息通道（`window.postMessage` + `MessageChannel`），原生侧回一个「消息端口」（`MessagePort`）。

这个文件把「端口 + 自增编号 + 待办表 + 超时」这一整套协议，包装成和 `fetch` 完全相同的返回形状——一个 `Response` 对象。

所以上层写 `const r = await api('/groups')` 之后，`r.status`、`r.json()`、`r.text()` 全部照常可用，完全感觉不到底下是原生调用。

它还负责把原生推来的生命周期事件（切后台、切前台、锁屏、返回键）转发出去。

### `web/src/navigation.js` —— 服务工作线程

「服务工作线程」（Service Worker）是浏览器在页面之外单独运行的一段脚本，可以拦截本页发出的网络请求。

这里只用它做一件很窄的事：**刷新页面或新开标签页时，让用户不用重新输密码**。

流程是这样的：

1. 页面导航时被它拦下
2. 它去问当前所有还开着的管理页：「谁还有效的会话凭证？」
3. 有的话，拿那位的凭证去换一张**一次性票据**（`/handoff`）
4. 新页面加载后用票据换一个新会话（`/claim`）

文件第一行注释写得很明确：**不做缓存、不做持久化存储**。这才是它和「一般项目里用服务工作线程做离线缓存」最大的区别。

另外，它用 `event.resultingClientId` 而不是页面自己报的编号来对应「这张票是给哪个新页面的」——因为前者由浏览器分配，页面伪造不了。这是安全考量。

---

## 第五层：样式与构建

### `web/src/style.css`

一个扁平的手写样式表，没有任何预处理器。桌面双栏布局，`@media (max-width: 760px)` 转成单栏，`.android` 变体再把表格改成「每个字段一行」避免横向滚动。

### `web/build.js` 与 `web/package.json`

[`web/package.json`](../web/package.json) 只有三行有效信息：

- 依赖 `vue` 3.5.44 和 `@lucide/vue` 1.85.0，**版本号写死，不用 `^`**
- 开发依赖 `esbuild` 0.25.12
- 两个脚本：`test` 和 `build`

[`web/build.js`](../web/build.js) 是全部构建逻辑，做四件事：

1. 用 `esbuild` 打包，输出为**立即执行函数表达式**（Immediately Invoked Function Expression，一种把所有代码包进一个函数立刻执行的格式，不依赖模块加载器）
2. 挂一个自定义插件，遇到 `.html` 就调用 `vue/compiler-sfc` 的 `compileTemplate()` 把模板编译成渲染函数
3. 用 `define` 在编译期把几样东西关掉：`__VUE_OPTIONS_API__ = false`（选项式应用程序接口彻底禁用）、开发者工具关掉、环境设为生产
4. 分成两条分支：设了环境变量 `ITEMSYNC_ANDROID_WEB_ASSETS` 就只产安卓需要的三个文件；否则产预览 + 正式两套

没有开发服务器，没有模块热替换（Hot Module Replacement，改代码浏览器自动更新），没有源码映射，没有代码分割，没有代码检查工具。

### 两端怎么拿产物

- **Windows**：[`desktop/build.gradle.kts`](../desktop/build.gradle.kts) 里的 `buildManagementWeb` 先跑 `npm run build`，`syncManagementAssets` 把编译出的五个文件塞进 jar 的 `/management/` 目录；运行时 [`ManagementHttp.java`](../desktop/src/main/java/github/gtouming/itemsync/desktop/ManagementHttp.java) 用 Java 自带的轻量网络服务监听回环地址，把这些资源吐给系统浏览器。
- **安卓**：[`android/build.gradle.kts`](../android/build.gradle.kts) 里的 `installManagementWeb` 设置环境变量触发安卓分支构建，产物目录注册成安装包资源来源；运行时 [`ManagementActivity.java`](../android/src/main/java/github/gtouming/itemsync/android/ManagementActivity.java) 拦截页面请求，从资源里读文件返回。

---

## 完整数据流走一遍

理解架构最快的办法是跟一条真实路径。

**解锁：**

1. 页面加载 → `onMounted` 里调 `start()`
2. 服务工作线程尝试交接，拿不到票据
3. `retry()` 请求 `/state` → 返回 `setup` 或 `locked`
4. 用户输密码 → `enter()` → 请求 `/setup` 或 `/unlock`
5. 成功拿到令牌，存进闭包变量 `token`，**不写任何浏览器存储**
6. `retry()` 请求 `/groups` → 组列表渲染

**看设备：**

1. 点组 → `select(id)` → `page.select(id)`
2. [`web/src/devices.js`](../web/src/devices.js) 先把状态置为 `loading`，缓存里有旧值就一并带上
3. `read` 回调请求 `/devices/{id}`
4. 返回后先校验 `epoch` 和 `revision`，再决定发布哪种状态
5. `pageState` 更新 → 模板按 `phase` 重新渲染表格或提示

**锁定：**

1. 任何请求返回 401 → `hide('locked')`
2. `epoch` 加一，令牌清空，组列表清空，`page.clear()` 清缓存
3. 所有在途请求返回时都通不过校验，结果丢弃

---

## 和一般 Vue 项目的区别

| 方面 | 一般 Vue 项目 | 这个项目 |
|---|---|---|
| 构建工具 | Vite，带开发服务器 | esbuild，一条命令出静态文件 |
| 组件写法 | `.vue` 单文件组件 + `<script setup>` | 独立 `.html` 模板 + 独立 `.js` 入口，零单文件组件 |
| 模板编译 | 运行时编译（或构建时编译，两者都有） | **只在构建时编译**，运行时无编译器 |
| 组件树 | 几十上百个组件，层层嵌套 | **一个根组件**，模板一次性展开 |
| 组件通信 | `defineProps` / `defineEmits` | 不用；`setup()` 返回一个大对象，靠闭包共享 |
| 路由 | vue-router，多路由懒加载 | **没有路由**，`v-if` 加一个状态变量 |
| 状态管理 | Pinia，模块化 store | **没有 store 库**，`ref` / `shallowRef` 加闭包 |
| 类型 | TypeScript | 纯 JavaScript，契约靠 Java 侧的记录类型（record） |
| 应用程序接口风格 | 选项式和组合式都可能用 | `__VUE_OPTIONS_API__` 设为 `false`，**编译期禁止选项式** |
| 开发体验 | 模块热替换、开发服务器、源码映射 | 都没有；改代码要重新 `npm run build` |
| 代码检查 | 代码检查工具加格式化工具 | 都没有配置 |
| 测试 | 组件测试加端到端测试 | 只有一个纯逻辑模块的单元测试（`node --test`） |
| 资源加载 | 依赖网络分发、可能用内容分发网络 | 全部随包，可离线，禁止外部资源 |
| 部署 | 部署到服务器 | 塞进 jar 和安装包，用本地回环地址或资源拦截 |
| 跨平台 | 通常只跑浏览器 | 一份脚本跑 Windows 浏览器和安卓内嵌页 |

再补充几个「一般项目会用、这里没有」的特性：`provide` / `inject`、`Teleport`、`Transition`、`KeepAlive`、`Suspense`、`<script setup>` 编译宏。都没有。全局只挂载一次，只有 `onMounted` 和 `onUnmounted` 两个生命周期。

---

## 为什么这么选

不是不会用，是目标不同。三条硬约束：

**一、必须离线。** 打包后的应用在断网、断局域网的环境下也要能打开、解锁、看设备。所以不能有开发服务器、不能有内容分发网络、不能有远程字体，连图标都得打进安装包。

**二、安全边界要小。** 页面加上了严格的内容安全策略，请求只允许发往本机回环地址，并且全部是提交型的。没有路由意味着没有「通过地址栏切换视图」这条路径；没有全局状态单例意味着没有「一个模块被污染，全站失效」的面。授权代际号和修订号两个计数器，就是这套思路的直接产物。

**三、交付物要简单。** 一个立即执行函数的脚本文件，加一个样式表，加三个外壳页面。Java 侧只要能提供文件就行，不需要理解前端工程。

代价也很清楚：没有开发服务器，迭代慢；没有类型，字段名拼错只能靠运行发现；没有组件拆分，最大的那个文件已经不容易读了。这些都写在 [`docs/ItemSync首轮交互设计稿.md`](ItemSync首轮交互设计稿.md) 里，是有意识的取舍，不是没做到。

---

## 建议的阅读顺序

如果要从零开始读代码，按这个顺序最省力：

1. [`web/live.html`](../web/live.html) —— 三行，先知道入口在哪
2. [`web/src/page.html`](../web/src/page.html) —— 看界面到底长什么样，有哪些名字被用到
3. [`web/src/live.js`](../web/src/live.js) 的 `setup()` 开头到 `api` 定义 —— 搞懂状态和请求分流
4. [`web/src/devices.js`](../web/src/devices.js) —— 最短最完整的状态机，读完就懂竞态处理
5. [`web/src/live.js`](../web/src/live.js) 剩余部分 —— 带着「这些名字模板里出现过」的印象回去看，会快很多
6. [`web/src/navigation.js`](../web/src/navigation.js) 和 [`web/src/android-management.js`](../web/src/android-management.js) —— 两个可选增强，最后看
7. [`web/build.js`](../web/build.js) —— 最后看，理解产物是怎么拼起来的

[`web/src/main.js`](../web/src/main.js) 和 [`web/src/fixtures.js`](../web/src/fixtures.js) 可以跳过，它们只是预览用的替身。
