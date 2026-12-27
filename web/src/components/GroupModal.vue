<script setup lang="ts">
/**
 * 同步组表单弹窗组件。
 *
 * 同一个弹窗复用四种表单用途：新建同步组（create）、加入已有同步组（join）、
 * 重命名（rename）与更换同步根目录（root）。
 * 组件负责表单字段展示、本地校验与目录选择按钮交互，提交时通过 `submit` 事件交给 App / 状态层。
 *
 * Props:
 * - open: 弹窗是否可见
 * - kind: 表单用途 create / join / rename / root
 * - initialName: 重命名时的初始名称
 * - initialRoot: 更换根目录时的当前根目录
 * - mode: 当前运行模式，live 模式下目录选择失败会给出输入提示
 * - busy: 请求进行中禁用按钮
 * - pickRoot: 宿主导航目录选择器函数，返回所选路径或 null
 *
 * Emits:
 * - close: 关闭弹窗
 * - submit(payload): 提交经过本地校验的表单载荷
 */
import { ref, watch } from 'vue';
import type { GroupFormKind, GroupFormPayload, ManagementMode } from '../types/management.ts';

const props = withDefaults(
  defineProps<{
    /** 控制弹窗显示的开关。 */
    open?: boolean;
    /** 当前表单用途。 */
    kind?: GroupFormKind;
    /** 重命名场景下的初始名称。 */
    initialName?: string;
    /** 更换根目录场景下的当前根目录。 */
    initialRoot?: string;
    /** 当前运行模式。 */
    mode?: ManagementMode;
    /** 请求进行中禁用所有按钮。 */
    busy?: boolean;
    /** 调用宿主系统目录选择器，取消或不可用时返回 null。 */
    pickRoot: () => Promise<string | null>;
  }>(),
  { open: false, kind: 'create', initialName: '', initialRoot: '', mode: 'demo', busy: false }
);

const emit = defineEmits<{
  /** 关闭弹窗且不提交。 */
  close: [];
  /** 通过本地校验后提交表单。 */
  submit: [payload: GroupFormPayload];
}>();

// 表单字段状态：打开弹窗时按 kind 重新初始化。
const groupId = ref<string>('');
const name = ref<string>('');
const rootPath = ref<string>('');
const localError = ref<string>('');

/**
 * 监听弹窗打开与用途变化：每次打开都清空上次输入，避免残留值误导用户。
 * 重命名场景直接回填原组名，其余场景等待用户输入。
 */
watch(
  () => [props.open, props.kind, props.initialName, props.initialRoot],
  () => {
    if (!props.open) return;
    groupId.value = '';
    name.value = props.kind === 'rename' ? props.initialName : '';
    rootPath.value = props.kind === 'root' ? props.initialRoot : '';
    localError.value = '';
  },
  { immediate: true }
);

/**
 * 调用宿主目录选择器：成功则回填同步根目录；live 模式未选到时给出手工输入提示；
 * 用户主动取消时保持静默，不显示错误。
 */
async function onPick(): Promise<void> {
  localError.value = '';
  const picked = await props.pickRoot();
  if (picked) {
    rootPath.value = picked;
  } else if (props.mode === 'live') {
    localError.value = '当前宿主未提供系统目录选择器，请直接在输入框中填写目录绝对路径';
  }
}

/**
 * 提交前校验表单：
 * - 除更换根目录外组名必填；
 * - 加入已有组时 ID 必须为 8 位字母或数字；
 * - 新建/加入/更换目录时同步根目录必填；
 * 校验全部通过后统一 trim 并转为小写组 ID 后向上提交。
 */
function onSubmit(): void {
  localError.value = '';
  if (props.kind !== 'root' && !name.value.trim()) {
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
  <!-- 弹窗遮罩：点击仅内部表单处理，遮罩不关闭以避免误触丢失输入 -->
  <div v-if="open" class="modal-backdrop" role="dialog" aria-modal="true">
    <form class="card modal-box" @submit.prevent="onSubmit">
      <!-- 标题随表单用途切换 -->
      <h3>
        {{
          kind === 'create'
            ? '新建同步组'
            : kind === 'join'
              ? '加入已有同步组'
              : kind === 'root'
                ? '更换同步根目录'
                : '重命名同步组'
        }}
      </h3>

      <!-- 加入已有组时显示 8 位组 ID 输入框 -->
      <label v-if="kind === 'join'" class="field">
        <span>8 位同步组 ID</span>
        <input v-model="groupId" type="text" maxlength="8" placeholder="例如 work2026" />
      </label>

      <!-- 组名称在新建、加入与重命名场景下需要填写；更换根目录时隐藏 -->
      <label v-if="kind !== 'root'" class="field">
        <span>同步组名称</span>
        <input v-model="name" type="text" maxlength="80" placeholder="例如 课程设计资料" />
      </label>

      <!-- 更换根目录提示：原目录文件保留，仅调整本组绑定的根路径 -->
      <p v-if="kind === 'root'" class="muted">
        更换后将保留原目录文件，仅调整当前同步组绑定的本地根目录。
      </p>

      <!-- 新建、加入与更换目录场景需要选择本地同步根目录 -->
      <div v-if="kind !== 'rename'" class="field">
        <span>{{ kind === 'root' ? '新的本地同步根目录' : '本地同步根目录' }}</span>
        <div class="pick-row">
          <input v-model="rootPath" type="text" placeholder="例如 D:\Sync\Demo" />
          <button type="button" :disabled="busy" @click="onPick">选择目录</button>
        </div>
      </div>

      <!-- 本地校验或目录选择失败时展示错误 -->
      <p v-if="localError" class="alert error" role="alert">{{ localError }}</p>

      <!-- 底部操作按钮：取消只关闭弹窗，确认触发 submit -->
      <div class="modal-actions">
        <button type="button" :disabled="busy" @click="emit('close')">取消</button>
        <button type="submit" class="primary" :disabled="busy">确认保存</button>
      </div>
    </form>
  </div>
</template>

<style scoped>
/* 固定定位遮罩，居中承载弹窗卡片 */
.modal-backdrop {
  position: fixed;
  inset: 0;
  background: rgba(23, 27, 30, 0.45);
  display: grid;
  place-items: center;
  padding: 16px;
  z-index: 40;
}

/* 弹窗卡片：限制最大宽度并纵向排列表单字段 */
.modal-box {
  width: 100%;
  max-width: 440px;
  display: flex;
  flex-direction: column;
  gap: 14px;
}

/* 表单字段标签与输入框组合 */
.field {
  display: flex;
  flex-direction: column;
  gap: 6px;
  font-size: 13px;
  font-weight: 600;
}

/* 目录输入框与选择按钮横向排列 */
.pick-row {
  display: flex;
  gap: 8px;
}

/* 弹窗底部按钮右对齐 */
.modal-actions {
  display: flex;
  justify-content: flex-end;
  gap: 8px;
}
</style>
