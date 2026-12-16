<script setup>
import { ref } from 'vue';
import { ShieldCheck } from '@lucide/vue';

const props = defineProps({
  mode: { type: String, required: true },
  authState: { type: String, required: true },
  busy: { type: Boolean, default: false },
  error: { type: String, default: '' },
});

const emit = defineEmits(['submit']);

const password = ref('');
const confirmPassword = ref('');
const localError = ref('');

function onSubmit() {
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
  <section class="lock-wrap">
    <form class="card lock-card" @submit.prevent="onSubmit">
      <div class="lock-head">
        <ShieldCheck class="lock-icon" />
        <h1>ItemSync</h1>
        <p class="muted">
          {{ authState === 'setup' ? '首次启动请设置本机管理密码' : '输入本机管理密码以解锁同步控制台' }}
        </p>
      </div>

      <div v-if="mode === 'demo'" class="demo-tip">
        当前为<strong>离线课程设计演示模式</strong>，默认演示密码：<code>itemsync</code>
      </div>

      <label class="field">
        <span>{{ authState === 'setup' ? '设置初始密码' : '本机密码' }}</span>
        <input v-model="password" type="password" autocomplete="current-password" autofocus />
      </label>

      <label v-if="authState === 'setup'" class="field">
        <span>确认密码</span>
        <input v-model="confirmPassword" type="password" autocomplete="new-password" />
      </label>

      <p v-if="localError || error" class="alert error" role="alert">
        {{ localError || error }}
      </p>

      <button type="submit" class="primary full" :disabled="busy">
        {{ busy ? '处理中…' : authState === 'setup' ? '设置并进入' : '解锁控制台' }}
      </button>
    </form>
  </section>
</template>

<style scoped>
.lock-wrap {
  flex: 1;
  display: grid;
  place-items: center;
  padding: 24px;
}

.lock-card {
  width: 100%;
  max-width: 420px;
  display: flex;
  flex-direction: column;
  gap: 14px;
}

.lock-head {
  text-align: center;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 6px;
}

.lock-icon {
  width: 36px;
  height: 36px;
  color: var(--copper);
}

.demo-tip {
  background: var(--copper-wash);
  border: 1px solid var(--line-strong);
  border-radius: 3px;
  padding: 8px 12px;
  font-size: 13px;
}

.field {
  display: flex;
  flex-direction: column;
  gap: 6px;
  font-size: 13px;
  font-weight: 600;
}

.full {
  width: 100%;
}
</style>
