<script setup>
import { ref, watch } from 'vue';

const props = defineProps({
  open: { type: Boolean, default: false },
  kind: { type: String, default: 'create' }, // 'create' | 'join' | 'rename'
  initialName: { type: String, default: '' },
  mode: { type: String, default: 'demo' },
  busy: { type: Boolean, default: false },
  pickRoot: { type: Function, required: true },
});

const emit = defineEmits(['close', 'submit']);

const groupId = ref('');
const name = ref('');
const rootPath = ref('');
const localError = ref('');

watch(
  () => [props.open, props.kind, props.initialName],
  () => {
    if (!props.open) return;
    groupId.value = '';
    name.value = props.kind === 'rename' ? props.initialName : '';
    rootPath.value = '';
    localError.value = '';
  },
  { immediate: true },
);

async function onPick() {
  localError.value = '';
  const picked = await props.pickRoot();
  if (picked) rootPath.value = picked;
}

function onSubmit() {
  localError.value = '';
  if (!name.value.trim()) {
    localError.value = '请输入同步组名称';
    return;
  }
  if (props.kind === 'join' && !/^[a-z0-9]{8}$/i.test(groupId.value.trim())) {
    localError.value = '请输入 8 位字母/数字同步组 ID';
    return;
  }
  if (props.kind !== 'rename' && !rootPath.value.trim()) {
    localError.value = '请先选择或填写同步根目录';
    return;
  }
  emit('submit', {
    kind: props.kind,
    groupId: groupId.value.trim().toLowerCase(),
    name: name.value.trim(),
    rootPath: rootPath.value.trim(),
  });
}
</script>

<template>
  <div v-if="open" class="modal-backdrop" role="dialog" aria-modal="true">
    <form class="card modal-box" @submit.prevent="onSubmit">
      <h3>
        {{ kind === 'create' ? '新建同步组' : kind === 'join' ? '加入已有同步组' : '重命名同步组' }}
      </h3>

      <label v-if="kind === 'join'" class="field">
        <span>8 位同步组 ID</span>
        <input v-model="groupId" type="text" maxlength="8" placeholder="例如 work2026" />
      </label>

      <label class="field">
        <span>同步组名称</span>
        <input v-model="name" type="text" maxlength="80" placeholder="例如 课程设计资料" />
      </label>

      <div v-if="kind !== 'rename'" class="field">
        <span>本地同步根目录</span>
        <div class="pick-row">
          <input
            v-model="rootPath"
            type="text"
            :readonly="mode === 'live'"
            :placeholder="mode === 'live' ? '请点击右侧选择系统目录' : '例如 D:\\Sync\\Demo'"
          />
          <button type="button" :disabled="busy" @click="onPick">选择目录</button>
        </div>
      </div>

      <p v-if="localError" class="alert error" role="alert">{{ localError }}</p>

      <div class="modal-actions">
        <button type="button" :disabled="busy" @click="emit('close')">取消</button>
        <button type="submit" class="primary" :disabled="busy">确认保存</button>
      </div>
    </form>
  </div>
</template>

<style scoped>
.modal-backdrop {
  position: fixed;
  inset: 0;
  background: rgba(23, 27, 30, 0.45);
  display: grid;
  place-items: center;
  padding: 16px;
  z-index: 40;
}

.modal-box {
  width: 100%;
  max-width: 440px;
  display: flex;
  flex-direction: column;
  gap: 14px;
}

.field {
  display: flex;
  flex-direction: column;
  gap: 6px;
  font-size: 13px;
  font-weight: 600;
}

.pick-row {
  display: flex;
  gap: 8px;
}

.modal-actions {
  display: flex;
  justify-content: flex-end;
  gap: 8px;
}
</style>
