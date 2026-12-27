/**
 * 课程设计演示端的共享领域类型定义。
 *
 * 本文件是前端与 Dart ManagementHttpServer 契约、mock API 服务、组合式状态层以及各 SFC 组件之间的
 * 唯一类型来源。所有接口字段与 `docs/管理接口契约.md` 以及真实后端响应保持一致，避免在组件中
 * 重复声明松散对象结构。
 */

/** 前端运行模式：demo 表示本地 mock API 演示；live 表示直连桌面端回环 ManagementHttpServer。 */
export type ManagementMode = 'demo' | 'live';

/** 管理界面鉴权状态：checking 为启动探测中，setup 为首次设置密码，locked 为已锁定，unlocked 为已解锁。 */
export type AuthState = 'checking' | 'setup' | 'locked' | 'unlocked';

/** 冲突裁决选项：与后端 ConflictResolution 枚举及接口契约的字符串取值一一对应。 */
export type ConflictChoice = 'keep-local' | 'keep-remote' | 'keep-both';

/** 同步组弹窗的四种表单用途：新建、加入已有组、重命名与更换同步根目录。 */
export type GroupFormKind = 'create' | 'join' | 'rename' | 'root';

/** 设备在线状态：由局域网发现结果得出，NOT_CHECKED 表示尚未完成在线探测。 */
export type DevicePresence = 'ONLINE' | 'OFFLINE' | 'NOT_CHECKED';

/** 远端信任状态：由已认证 TLS 通道实时探测，UNKNOWN 表示暂无法确认。 */
export type RemoteTrust = 'TRUSTED' | 'NOT_TRUSTED' | 'UNTRUSTED' | 'UNKNOWN';

/** 同步组摘要：左侧边栏与新建/加入流程使用的最小信息集合。 */
export interface GroupSummary {
  /** 不可变的 8 位小写字母或数字组 ID。 */
  id: string;
  /** 用户在界面中可修改的本地组名。 */
  name: string;
  /** 当前组是否启用；停用后不会发现或同步。 */
  enabled: boolean;
}

/** 同步组内的一台已知设备。 */
export interface DeviceRow {
  /** 设备 ID，由对端节点设备标识生成。 */
  id: string;
  /** 对端展示名称。 */
  name: string;
  /** 在线状态。 */
  presence: DevicePresence;
  /** 本机是否已信任该设备（本地信任开关）。 */
  locallyTrusted: boolean;
  /** 对端是否信任本机（经 TLS 通道实时探测）。 */
  remoteTrust: RemoteTrust;
}

/** 设备列表接口响应。 */
export interface DeviceListResponse {
  group: string;
  devices: DeviceRow[];
}

/** 未解决冲突条目。 */
export interface ConflictRow {
  id: string;
  path: string;
  detectedAt: string | null;
  copyPath?: string | null;
  localVersion?: string | null;
  remoteVersion?: string | null;
}

/** 冲突列表接口响应。 */
export interface ConflictListResponse {
  group: string;
  conflicts: ConflictRow[];
}

/** 已追踪的历史文件条目。 */
export interface HistoryItem {
  id: string;
  path: string;
}

/** 历史文件列表接口响应。 */
export interface HistoryListResponse {
  group: string;
  items: HistoryItem[];
}

/** 单个 CAS 历史快照。 */
export interface VersionRow {
  id: string;
  size: number;
  mtime: string;
  createdAt: string;
}

/** 版本列表与恢复接口响应。 */
export interface VersionsResponse {
  group: string;
  versions: VersionRow[];
}

/** 历史面板中当前选中文件的版本集合。 */
export interface SelectedItemVersions {
  itemId: string | null;
  path: string;
  versions: VersionRow[];
}

/** 同步规则配置输入：与 `docs/管理接口契约.md` 中的 JSON 规则结构保持一致。 */
export type RuleConfigInput =
  { type: 'directory' } | { type: 'alarm'; days: string[]; time: string; zone: string };

/** 同步规则条目。 */
export interface RuleRow {
  id: string;
  enabled: boolean;
  kind: 'directory' | 'alarm' | string;
  config: Record<string, unknown>;
  readable: string;
}

/** 规则列表接口响应。 */
export interface RulesResponse {
  group: string;
  rules: RuleRow[];
}

/** 一次同步运行的计数结果。 */
export interface SyncCounters {
  pulled: number;
  deleted: number;
  conflicts: number;
  pendingPush: number;
}

/** 最近一次同步运行的摘要，包含服务端返回的可选时间字段。 */
export interface LastRunSummary extends SyncCounters {
  at?: string;
}

/** 本机节点状态。 */
export interface NodeStatus {
  nodeId: string;
  deviceId: string;
  displayName: string;
  fingerprint: string;
  port: number;
  running: boolean;
  groupCount: number;
  enabledGroupCount: number;
}

/** 同步组运行状态。 */
export interface GroupStatus {
  running: boolean;
  group: string;
  name: string;
  root: string;
  nodeId?: string;
  fingerprint?: string;
  port?: number;
  openConflicts?: number;
  trustWarning?: boolean;
  lastError?: string | null;
  lastRun?: LastRunSummary | null;
}

/** 新建/加入/重命名弹窗向 App 提交的表单载荷。 */
export interface GroupFormPayload {
  kind: GroupFormKind;
  groupId: string;
  name: string;
  rootPath: string;
}

/** 新建/加入接口返回的组 ID 包装结构（mock API 使用；live 接口直接返回文本）。 */
export interface GroupIdResponse {
  id: string;
}

/** 变更同步根目录的响应。 */
export interface GroupRootResponse {
  group: string;
  root: string;
  appliesOnRestart: boolean;
}

/** 启用/停用同步组的响应。 */
export interface GroupEnabledResponse {
  group: string;
  enabled: boolean;
  appliesOnRestart: boolean;
}

/** 数据目录接口响应。 */
export interface DataDirResponse {
  path: string;
}

/** 演示模式目录选择接口响应。 */
export interface PickDirectoryResponse {
  path: string;
}

/** 管理接口客户端抽象：live 与 demo 两种实现共享同一组方法签名。 */
export interface ManagementClient {
  /** 当前客户端运行模式。 */
  readonly mode: ManagementMode;
  /** 是否持有有效会话令牌。 */
  readonly isAuthenticated: boolean;
  /** 查询是否处于首次初始化或已锁定的状态。 */
  checkState(): Promise<'setup' | 'locked'>;
  /** 首次设置本机密码，成功后签发会话令牌。 */
  setupPassword(password: string): Promise<string>;
  /** 使用本地密码解锁，返回会话令牌。 */
  unlock(password: string): Promise<string>;
  /** 主动注销当前会话。 */
  release(): Promise<void>;
  /** 读取全部同步组摘要。 */
  listGroups(): Promise<GroupSummary[]>;
  /** 调用宿主系统目录选择器，取消时返回 null。 */
  pickDirectory(): Promise<string | null>;
  /** 新建同步组并返回新生成的 8 位组 ID。 */
  createGroup(name: string, rootPath?: string): Promise<string>;
  /** 以已有 8 位组 ID 加入同步组。 */
  joinGroup(groupId: string, name: string, rootPath?: string): Promise<string>;
  /** 重命名指定同步组并返回保存后的名称。 */
  renameGroup(groupId: string, newName: string): Promise<string>;
  /** 修改同步组的本地同步根目录。 */
  changeGroupRoot(groupId: string, newRootPath: string): Promise<GroupRootResponse>;
  /** 启用或停用同步组。 */
  setGroupEnabled(groupId: string, enabled: boolean): Promise<GroupEnabledResponse>;
  /** 移除同步组元数据，不删除磁盘文件。 */
  deleteGroup(groupId: string): Promise<void>;
  /** 读取本机节点状态。 */
  nodeStatus(): Promise<NodeStatus>;
  /** 读取指定同步组的运行状态。 */
  groupStatus(groupId: string): Promise<GroupStatus>;
  /** 读取组内已知设备列表。 */
  listDevices(groupId: string): Promise<DeviceListResponse>;
  /** 设置某台设备的本地信任开关并返回刷新后的设备列表。 */
  setDeviceTrust(groupId: string, deviceId: string, trusted: boolean): Promise<DeviceListResponse>;
  /** 手动同步指定同步组。 */
  syncGroup(groupId: string): Promise<SyncCounters[]>;
  /** 手动同步全部已启用同步组。 */
  syncAll(): Promise<SyncCounters[]>;
  /** 读取指定组未解决的冲突。 */
  listConflicts(groupId: string): Promise<ConflictListResponse>;
  /** 提交冲突裁决并返回更新后的冲突列表。 */
  resolveConflict(
    groupId: string,
    conflictId: string,
    choice: ConflictChoice
  ): Promise<ConflictListResponse>;
  /** 读取存在历史版本的文件列表。 */
  listHistory(groupId: string): Promise<HistoryListResponse>;
  /** 读取指定文件的历史版本列表。 */
  listVersions(groupId: string, itemId: string): Promise<VersionsResponse>;
  /** 将指定历史版本恢复为目标文件的新本地版本。 */
  restoreVersion(groupId: string, itemId: string, versionId: string): Promise<VersionsResponse>;
  /** 读取指定组的同步规则列表。 */
  listRules(groupId: string): Promise<RulesResponse>;
  /** 新增同步规则并返回更新后的列表。 */
  addRule(groupId: string, config: RuleConfigInput): Promise<RulesResponse>;
  /** 启用或停用某条同步规则。 */
  setRuleEnabled(groupId: string, ruleId: string, enabled: boolean): Promise<RulesResponse>;
  /** 删除某条同步规则。 */
  deleteRule(groupId: string, ruleId: string): Promise<RulesResponse>;
  /** 读取本机数据目录路径。 */
  dataDir(): Promise<DataDirResponse>;
}
