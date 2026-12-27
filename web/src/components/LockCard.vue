<script setup lang="ts">
/**
 * 锁屏卡片组件。
 *
 * 负责两件事：首次启动时让用户设置并确认本机管理密码，或后续启动时输入密码解锁控制台。
 * 组件不直接调用接口，只做本地表单校验并向上触发 `submit` 事件，由父级状态层完成网络请求。
 *
 * Props:
 * - mode: 当前运行模式，用于在演示模式显示默认密码提示
 * - authState: 鉴权状态（setup 表示首次设置，locked 表示需要解锁）
 * - busy: 父级请求进行中时禁用提交按钮
 * - error: 父级返回的接口错误文案
 *
 * Emits:
 * - submit(password): 表单校验通过后提交明文密码
 */
import { ref } from 'vue';
import { ShieldCheck } from '@lucide/vue';
import type { AuthState, ManagementMode } from '../types/management.ts';

const props = withDefaults(
  defineProps<{
    /** 当前客户端运行模式：demo 显示演示密码提示，live 不显示。 */
    mode: ManagementMode;
    /** 鉴权状态：setup 需要输入两次密码，locked 只需要输入一次。 */
    authState: AuthState;
    /** 请求进行中标记，禁用提交按钮避免重复提交。 */
    busy?: boolean;
    /** 上层接口返回的错误文本。 */
    error?: string;
  }>(),
  { busy: false, error: '' }
);

const emit = defineEmits<{
  /** 提交表单密码，由父级调用 setupPassword / unlock。 */
  submit: [password: string];
}>();

// 表单本地状态：两次密码输入与本地校验错误互不干扰父级反馈条。
const password = ref('');
const confirmPassword = ref('');
const localError = ref('');

/**
 * 提交前做本地校验：
 * 1. 密码不能为空；
 * 2. 首次设置时两次输入必须一致；
 * 校验通过后只把主密码交给父级，确认密码仅用于本地比对。
 */
function onSubmit(): void {
  localError.value = '';
  if (!password.value) {
    localError.value = '请输入本机管理密码';
    return;
  }
  if (props.authState === 'setup' && password.value !== confirmPassword.value) {
    localError.value = '两次输入的密码不一致';
    return;
  }
  emit('submit', password.value);
}
</script>

<template>
  <!-- 居中锁屏卡片：所有交互都集中在一个表单内，支持回车提交 -->
  <section class="lock-wrap">
    <form class="card lock-card" @submit.prevent="onSubmit">
      <!-- 标题区：项目图标、名称与当前状态说明 -->
      <div class="lock-head">
        <ShieldCheck class="lock-icon" />
        <h1>ItemSync</h1>
        <p class="muted">
          {{
            authState === 'setup'
              ? '首次启动请设置本机管理密码'
              : '输入本机管理密码以解锁同步控制台'
          }}
        </p>
      </div>

      <!-- 仅在离线演示模式提示默认密码，方便答辩现场快速进入 -->
      <div v-if="mode === 'demo'" class="demo-tip">
        当前为<strong>离线课程设计演示模式</strong>，默认演示密码：<code>itemsync</code>
      </div>

      <!-- 主密码输入框：复用同一输入框覆盖设置与解锁两种流程 -->
      <label class="field">
        <span>{{ authState === 'setup' ? '设置初始密码' : '本机密码' }}</span>
        <input v-model="password" type="password" autocomplete="current-password" autofocus />
      </label>

      <!-- 首次设置时额外显示确认密码输入框 -->
      <label v-if="authState === 'setup'" class="field">
        <span>确认密码</span>
        <input v-model="confirmPassword" type="password" autocomplete="new-password" />
      </label>

      <!-- 本地校验错误优先于父级接口错误展示 -->
      <p v-if="localError || error" class="alert error" role="alert">
        {{ localError || error }}
      </p>

      <!-- 提交按钮根据流程显示不同文案，并在请求中禁用 -->
      <button type="submit" class="primary full" :disabled="busy">
        {{ busy ? '处理中…' : authState === 'setup' ? '设置并进入' : '解锁控制台' }}
      </button>
    </form>
  </section>
</template>

<style scoped>
/* 外层容器：占满可用高度并将卡片居中 */
.lock-wrap {
  flex: 1;
  display: grid;
  place-items: center;
  padding: 24px;
}

/* 卡片自身：固定最大宽度，表单元素竖向排列 */
.lock-card {
  width: 100%;
  max-width: 420px;
  display: flex;
  flex-direction: column;
  gap: 14px;
}

/* 标题区：图标、标题与说明文案居中排列 */
.lock-head {
  text-align: center;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 6px;
}

/* 品牌图标使用主题强调色 */
.lock-icon {
  width: 36px;
  height: 36px;
  color: var(--copper);
}

/* 演示模式提示条：使用铜棕浅色底以区别于普通文案 */
.demo-tip {
  background: var(--copper-wash);
  border: 1px solid var(--line-strong);
  border-radius: 3px;
  padding: 8px 12px;
  font-size: 13px;
}

/* 输入框字段容器：标签与输入框纵向排布 */
.field {
  display: flex;
  flex-direction: column;
  gap: 6px;
  font-size: 13px;
  font-weight: 600;
}

/* 全宽主按钮 */
.full {
  width: 100%;
}
</style>
