/**
 * 课程设计演示端使用的初始 fixture 数据。
 *
 * mock API 首次启动时从本文件复制一份内存状态。把固定数据与状态变更逻辑分开，
 * 可以让测试每次创建 mock 实例都从同一份确定基线开始，并保证离线演示与真实接口
 * 的数据结构（尤其是冲突、版本历史与同步规则）保持一致。
 */

import type {
  ConflictRow,
  DeviceRow,
  GroupSummary,
  HistoryItem,
  RuleRow,
  VersionRow,
} from './types/management.ts';

/**
 * 预置的三个同步组。
 *
 * - work2026 与 home2026 处于启用状态，用于演示在线设备、冲突、版本历史与规则；
 * - arch2026 处于停用状态，用于演示停用组的只读提示与状态面板。
 * 三个组 ID 均为 8 位小写字母或数字，符合管理契约中的组 ID 格式要求。
 */
export const sampleGroups: GroupSummary[] = [
  { id: 'work2026', name: '工作资料', enabled: true },
  { id: 'home2026', name: '家庭共享', enabled: true },
  { id: 'arch2026', name: '归档资料', enabled: false },
];

/**
 * 工作资料组内的三台示例设备。
 *
 * - 工作站：在线且本机已信任，对端也已信任（用于演示完整双向信任）；
 * - 随身手机：在线且本机已信任，但远端信任状态未知（用于演示远程探测加载中/未知状态）；
 * - 笔记本：离线且本机未信任（用于演示离线设备与未信任开关）。
 */
const desktopDevice: DeviceRow = {
  id: 'desk-0184',
  name: '工作站',
  presence: 'ONLINE',
  locallyTrusted: true,
  remoteTrust: 'TRUSTED',
};

/** 在线手机设备的基准数据；home2026 通过展开覆盖本机信任与远端信任字段。 */
const phoneDevice: DeviceRow = {
  id: 'mob-0342',
  name: '随身手机',
  presence: 'ONLINE',
  locallyTrusted: true,
  remoteTrust: 'UNKNOWN',
};

/** 离线笔记本设备的基准数据，用于演示离线设备与未信任开关的组合。 */
const laptopDevice: DeviceRow = {
  id: 'lap-0765',
  name: '笔记本',
  presence: 'OFFLINE',
  locallyTrusted: false,
  remoteTrust: 'UNKNOWN',
};

/**
 * 按组返回设备列表副本。
 *
 * 返回新数组与新对象，避免调用方直接修改 fixture 常量，污染后续测试或演示状态。
 */
export function sampleDevices(groupId: string): DeviceRow[] {
  switch (groupId) {
    case 'work2026':
      return [desktopDevice, phoneDevice, laptopDevice].map((device) => ({ ...device }));
    case 'home2026':
      return [{ ...phoneDevice, locallyTrusted: false, remoteTrust: 'NOT_TRUSTED' }];
    case 'arch2026':
      return [laptopDevice, desktopDevice].map((device) => ({ ...device }));
    default:
      return [];
  }
}

/**
 * 预览用冲突数据：只有 work2026 预置两条未解决冲突，
 * 一条带冲突副本路径，另一条缺失本地版本与副本信息，用于验证列表渲染的边界分支。
 */
export function sampleConflicts(groupId: string): ConflictRow[] {
  if (groupId !== 'work2026') return [];
  return [
    {
      id: 'conf-0001',
      path: '项目/预算表.xlsx',
      detectedAt: '2026-02-03T04:05:06Z',
      copyPath: '项目/预算表 (本机副本).xlsx',
      localVersion: 'ver-local-1',
      remoteVersion: 'ver-remote-2',
    },
    {
      id: 'conf-0002',
      path: '笔记/会议纪要.md',
      detectedAt: '2026-02-04T09:10:11Z',
      copyPath: null,
      localVersion: null,
      remoteVersion: 'ver-remote-3',
    },
  ];
}

/**
 * 预置的历史文件列表：演示左侧文件选择与右侧版本快照联动。
 *
 * work2026 提供三个不同文件（文档、演示文稿、笔记）；home2026 提供一个图片文件；
 * arch2026 保持空列表，用于演示“暂无历史版本记录”的空状态。
 */
export const sampleHistoryByGroup: Record<string, HistoryItem[]> = {
  work2026: [
    { id: 'item-01', path: '报告/ItemSync课程设计报告.docx' },
    { id: 'item-02', path: '演示/答辩PPT.pptx' },
    { id: 'item-03', path: '笔记/同步算法推导.md' },
  ],
  home2026: [{ id: 'item-04', path: '相册/毕业合影.jpg' }],
  arch2026: [],
};

/**
 * 预置的文件历史版本快照：每个文件按从新到旧排列。
 *
 * item-01 保留三个版本，用于演示多次恢复后的版本增长；
 * item-02 保留两个版本；item-03 与 item-04 各只有一个版本，用于演示单版本文件。
 * 每个版本包含 id、字节大小、文件 mtime 与快照创建时间，字段与契约保持一致。
 */
export const sampleVersionsByItem: Record<string, VersionRow[]> = {
  'item-01': [
    {
      id: 'ver-103',
      size: 184320,
      mtime: '2026-06-12T14:20:00Z',
      createdAt: '2026-06-12T14:20:05Z',
    },
    {
      id: 'ver-102',
      size: 162816,
      mtime: '2026-06-11T21:10:00Z',
      createdAt: '2026-06-11T21:10:03Z',
    },
    {
      id: 'ver-101',
      size: 120400,
      mtime: '2026-06-10T09:00:00Z',
      createdAt: '2026-06-10T09:00:02Z',
    },
  ],
  'item-02': [
    {
      id: 'ver-202',
      size: 4210880,
      mtime: '2026-06-12T16:00:00Z',
      createdAt: '2026-06-12T16:00:02Z',
    },
    {
      id: 'ver-201',
      size: 3901200,
      mtime: '2026-06-11T18:30:00Z',
      createdAt: '2026-06-11T18:30:05Z',
    },
  ],
  'item-03': [
    { id: 'ver-301', size: 8420, mtime: '2026-06-10T20:15:00Z', createdAt: '2026-06-10T20:15:01Z' },
  ],
  'item-04': [
    {
      id: 'ver-401',
      size: 2450100,
      mtime: '2026-06-09T11:20:00Z',
      createdAt: '2026-06-09T11:20:01Z',
    },
  ],
};

/**
 * 预置的同步规则：work2026 包含目录监听与定时闹钟各一条。
 *
 * 目录规则 config 为 { type: 'directory' }；闹钟规则包含 days、time 与 zone 字段，
 * 与后端 AlarmTriggerConfig 校验及 `docs/管理接口契约.md` 中的规则 JSON 结构一致。
 * 其余同步组暂无规则，用于演示空规则列表与新增规则流程。
 */
export const sampleRulesByGroup: Record<string, RuleRow[]> = {
  work2026: [
    {
      id: 'rule-dir-1',
      enabled: true,
      kind: 'directory',
      config: { type: 'directory' },
      readable: '目录内容变化时自动同步',
    },
    {
      id: 'rule-alarm-1',
      enabled: true,
      kind: 'alarm',
      config: {
        type: 'alarm',
        days: ['MONDAY', 'WEDNESDAY', 'FRIDAY'],
        time: '22:30',
        zone: 'Asia/Shanghai',
      },
      readable: '每周 FRIDAY, MONDAY, WEDNESDAY 22:30 (Asia/Shanghai)',
    },
  ],
  home2026: [],
  arch2026: [],
};

/*
 * fixture 数据使用与维护说明：
 *
 * - 本文件只保存“初始状态”，不包含任何动作逻辑或时间相关计算，保证测试可重复；
 * - mockApi 在创建时通过映射与拷贝分离数据，本文件导出的常量本身不会被修改；
 * - 若新增同步组或文件示例，应同时检查对应的 devices/conflicts/history/versions/rules 映射，
 *   避免界面出现有组无设备、有文件无版本等不一致状态；
 * - 时间字段使用固定 ISO 字符串，便于冲突列表和版本列表的格式化测试得到稳定输出；
 * - 文件路径示例同时覆盖中文、空格与特殊符号，用来验证等宽字体与换行样式表现；
 * - mock 后端中的版本恢复、冲突删除等动作只在本份初始数据的基础上做内存变更，
 *   每个 createMockApi() 都从同一份干净的 fixture 重新开始，互不污染。
 */
