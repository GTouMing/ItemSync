// 预览用的固定数据：同步组、设备与冲突，仅供 page preview 演示布局和状态。
export const sampleGroups = [
  { id: 'work2026', name: '工作资料', enabled: true },
  { id: 'home2026', name: '家庭共享', enabled: true },
  { id: 'arch2026', name: '归档资料', enabled: false }
];

const desktop = { id: 'desk-0184', name: '工作站', type: 'desktop', online: true, local: true, remote: '已信任' };
const phone = { id: 'mob-0342', name: '随身手机', type: 'phone', online: true, local: true, remote: '未知' };
const laptop = { id: 'lap-0765', name: '笔记本', type: 'laptop', online: false, local: false, remote: '未知' };
export function sampleDevices(id) {
  switch (id) {
    case 'work2026': return [desktop, phone, laptop];
    case 'home2026': return [{ ...phone, local: false, remote: '未信任' }];
    case 'arch2026': return [laptop, desktop];
    default: return [];
  }
}

/** 第一个示例组的两条未解决冲突，让处理控件有内容可操作。 */
export function sampleConflicts(id) {
  if (id !== 'work2026') return [];
  return [
    { id: 'conf-0001', path: '项目/预算表.xlsx', detectedAt: '2026-02-03T04:05:06Z',
      copyPath: '项目/预算表 (本机副本).xlsx', localVersion: 'ver-local-1', remoteVersion: 'ver-remote-2' },
    { id: 'conf-0002', path: '笔记/会议纪要.md', detectedAt: '2026-02-04T09:10:11Z',
      copyPath: null, localVersion: null, remoteVersion: 'ver-remote-3' }
  ];
}
