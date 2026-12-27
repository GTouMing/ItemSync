/**
 * 课程设计演示端入口文件。
 *
 * 挂载根组件 App：读取全局设计变量样式主题，初始化 Vue 3 应用并覆盖 #app 容器。
 * 运行模式（mock 演示 / 实机联调）由 App 内部的 useManagement 启动探测，不在此处预设。
 */
import { createApp } from 'vue';
import './styles/theme.css';
import App from './App.vue';

/** 创建 Vue 3 应用实例并挂载到 index.html 的 #app 节点。 */
createApp(App).mount('#app');
