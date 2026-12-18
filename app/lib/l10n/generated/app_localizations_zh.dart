// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get appTitle => 'ItemSync';

  @override
  String get brandSubtitleCompact => '局域网双向同步';

  @override
  String get brandHeroTitle => '无中心局域网双向同步';

  @override
  String get brandHeroDescription =>
      '文件直接在你的 Windows 与 Android 设备之间流动，不经过第三方云端，每次变更保留可追溯的内容寻址快照。';

  @override
  String get brandSpecTrustTitle => '成对互信与指纹固定';

  @override
  String get brandSpecTrustDetail => '同组可见不等于自动同步，须由两端分别确认信任';

  @override
  String get brandSpecHistoryTitle => '文件级 CAS 版本历史';

  @override
  String get brandSpecHistoryDetail => '冲突自动保留副本，误覆盖可随时恢复历史快照';

  @override
  String get brandTagline => 'LOCAL-FIRST PEER WORKBENCH';

  @override
  String get lockBadgeSetup => '首次初始化';

  @override
  String get lockBadgeLocked => '管理界面已锁定';

  @override
  String get lockHeadingSetup => '设置本机密码';

  @override
  String get lockHeadingUnlock => '解锁 ItemSync';

  @override
  String get lockSubtitleSetup => '首次启动请设置本机管理密码';

  @override
  String get lockSubtitleUnlock => '输入本机管理密码以解锁同步控制台';

  @override
  String get lockFieldSetupLabel => '本机管理密码';

  @override
  String get lockFieldUnlockLabel => '本机密码';

  @override
  String get lockFieldConfirmLabel => '确认本机密码';

  @override
  String get lockShowPasswordTooltip => '显示密码';

  @override
  String get lockHidePasswordTooltip => '隐藏密码';

  @override
  String get lockSubmitSetup => '保存密码并进入';

  @override
  String get lockSubmitUnlock => '解锁控制台';

  @override
  String get lockSecurityNote =>
      '本机密码仅保护管理界面操作，不中断后台已建立的局域网同步，也不会加密同步目录中的原始文件。';

  @override
  String get lockValidationEmpty => '请输入初始密码';

  @override
  String get lockValidationMismatch => '两次输入的密码不一致';

  @override
  String get tabOverviewDevices => '概览与设备';

  @override
  String get tabConflicts => '冲突处理';

  @override
  String get tabHistory => '版本历史';

  @override
  String get tabRules => '同步规则';

  @override
  String get tabSettings => '本机设置';

  @override
  String get headerWorkbench => '工作台';

  @override
  String get tooltipCopyGroupId => '点击复制同步组 ID';

  @override
  String snackbarGroupIdCopied(String groupId) {
    return '已复制同步组 ID：$groupId';
  }

  @override
  String get tooltipRefreshStatus => '刷新状态';

  @override
  String get actionSyncAll => '同步全部';

  @override
  String get tooltipLockUi => '锁定界面';

  @override
  String get actionClose => '关闭';

  @override
  String get actionCancel => '取消';

  @override
  String sidebarGroupsTitle(int count) {
    return '同步组 ($count/5)';
  }

  @override
  String get sidebarEmptyHint => '暂无同步组\n可在下方新建或加入已有同步组';

  @override
  String get statusRunning => '运行中';

  @override
  String get statusDisabled => '已停用';

  @override
  String get actionCreateGroup => '新建同步组';

  @override
  String get actionJoinGroup => '加入已有组';

  @override
  String get dialogJoinGroupTitle => '加入已有同步组';

  @override
  String get dialogCreateGroupTitle => '新建同步组';

  @override
  String get dialogJoinGroupDesc => '输入另一台设备显示的 8 位组 ID，并指定本机存放文件的同步根目录。';

  @override
  String get dialogCreateGroupDesc =>
      '新建组将生成 8 位组 ID；同组其他设备输入该 ID 并建立双向信任即可同步。';

  @override
  String get fieldGroupIdLabel => '8 位同步组 ID';

  @override
  String get fieldGroupIdHint => '例如 abcd1234';

  @override
  String get fieldGroupNameLabel => '同步组名称';

  @override
  String get fieldGroupNameHint => '例如 课程设计资料';

  @override
  String get fieldGroupRootLabel => '本地同步根目录路径';

  @override
  String get fieldGroupRootHint => '例如 D:\\Sync\\Project';

  @override
  String get actionJoinGroupSubmit => '加入同步组';

  @override
  String get actionCreateGroupSubmit => '创建同步组';

  @override
  String get labelSyncRoot => '同步根目录';

  @override
  String get actionSyncNow => '立即同步';

  @override
  String get telemetryRunState => '运行状态';

  @override
  String get telemetryListening => '正在监听';

  @override
  String get telemetryDisabled => '已停用';

  @override
  String get telemetrySyncPort => '同步端口';

  @override
  String get telemetryNotListening => '未监听';

  @override
  String get telemetryOpenConflicts => '未处理冲突';

  @override
  String telemetryConflictsCount(int count) {
    return '$count 项';
  }

  @override
  String get telemetryKnownDevices => '局域网已知设备';

  @override
  String telemetryDevicesCount(int count) {
    return '$count 台';
  }

  @override
  String get telemetryLastSync => '最近同步计数';

  @override
  String telemetryLastSyncValue(
      int pulled, int deleted, int conflicts, int pendingPush) {
    return '拉取 $pulled / 删除 $deleted / 冲突 $conflicts / 待推 $pendingPush';
  }

  @override
  String get trustWarningBanner =>
      '检测到同组局域网在线设备，但当前尚未信任任何设备。请在下方成对信任列表中核对设备 ID 后开启信任。';

  @override
  String lastErrorBanner(String error) {
    return '最近同步错误：$error';
  }

  @override
  String get actionRename => '重命名';

  @override
  String get actionChangeRoot => '更换目录';

  @override
  String get actionDisableGroup => '停用同步组';

  @override
  String get actionEnableGroup => '启用同步组';

  @override
  String get actionDeleteGroup => '移除同步组';

  @override
  String get dialogRenameTitle => '重命名同步组';

  @override
  String get actionSaveName => '保存名称';

  @override
  String get dialogChangeRootTitle => '更换同步根目录';

  @override
  String get fieldNewRootLabel => '新同步目录路径';

  @override
  String get actionConfirmChange => '确认更换';

  @override
  String get dialogDeleteGroupTitle => '确认移除同步组';

  @override
  String dialogDeleteGroupContent(String name) {
    return '将移除同步组“$name”的配置、历史元数据与设备信任记录，磁盘上的同步目录文件会被保留。';
  }

  @override
  String get actionConfirmDelete => '确认移除';

  @override
  String get sectionPeerTrustTitle => '局域网设备与成对信任';

  @override
  String get sectionPeerTrustSubtitle => '两端各自确认信任后才允许交换清单与文件';

  @override
  String get peersEmptyTitle => '暂未发现同组局域网设备';

  @override
  String get peersEmptyEnabledHint =>
      '请确认另一台设备已加入相同的 8 位同步组 ID，且位于同一局域网并允许 UDP 组播发现。';

  @override
  String get peersEmptyDisabledHint => '当前同步组已停用，启用后将恢复局域网设备发现。';

  @override
  String get colDeviceIdentity => '设备与标识';

  @override
  String get colPresence => '在线状态';

  @override
  String get colLocalTrust => '本机信任对方';

  @override
  String get colRemoteTrustAndLink => '对方信任与链路状态';

  @override
  String get presenceOnline => '在线';

  @override
  String get presenceOffline => '离线';

  @override
  String get presenceUnchecked => '未检测';

  @override
  String get presenceDisabled => '未检测（组已停用）';

  @override
  String get trustTrusted => '已信任';

  @override
  String get trustUntrusted => '未信任';

  @override
  String localTrustLabel(String status) {
    return '本机：$status';
  }

  @override
  String remoteTrustLabel(String status) {
    return '对方：$status';
  }

  @override
  String get remoteTrusted => '已信任本机';

  @override
  String get remoteUntrusted => '未信任本机';

  @override
  String get remoteUnknown => '未知';

  @override
  String get trustSummaryMutual => '双方均已确认信任';

  @override
  String get trustSummaryLocalOnly => '本机已信任，等待对方确认';

  @override
  String get trustSummaryLocalUnknownRemote => '本机已信任，对方信任状态未知';

  @override
  String get trustSummaryRemoteOnly => '对方已信任本机，本机尚未开启信任';

  @override
  String get trustSummaryNeither => '本机未信任该设备，不会同步文件';

  @override
  String get conflictsSelectGroupHint => '请先选择或创建一个同步组以查看冲突记录。';

  @override
  String get conflictsEmptyTitle => '当前同步组没有未处理的冲突';

  @override
  String get conflictsEmptyDesc => '当两台设备同时修改同一文件时，系统会自动保留冲突副本并在此列出，供你决定保留哪一版。';

  @override
  String get conflictBadgeOpen => '待处理冲突';

  @override
  String conflictDetectedAt(String time) {
    return '发现时间：$time';
  }

  @override
  String conflictLocalCopy(String path) {
    return '本地冲突副本：$path';
  }

  @override
  String get actionKeepLocal => '保留本地';

  @override
  String get actionKeepRemote => '保留远端';

  @override
  String get actionKeepBoth => '保留两份';

  @override
  String get historySelectGroupHint => '请先选择或创建一个同步组以查看文件版本历史。';

  @override
  String get historyEmptyTitle => '暂无已索引的文件版本';

  @override
  String get historyEmptyDesc =>
      '回到「概览与设备」点击“立即同步”扫描本地根目录后，文件快照会自动记录到 CAS 版本库。';

  @override
  String historyTrackedFiles(int count) {
    return '已追踪文件 ($count)';
  }

  @override
  String historySnapshotsHeader(String path) {
    return 'CAS 历史快照：$path';
  }

  @override
  String historySheetTitle(String path) {
    return '历史版本：$path';
  }

  @override
  String get historyNoSnapshots => '该文件尚无历史快照。';

  @override
  String get historyCurrentVersion => '当前版本';

  @override
  String historyRecordedAt(String time) {
    return '记录时间：$time';
  }

  @override
  String get actionRestoreVersion => '恢复此版本';

  @override
  String get rulesSelectGroupHint => '请先选择或创建一个同步组以配置同步规则。';

  @override
  String rulesHeader(int count) {
    return '自动触发规则 ($count)';
  }

  @override
  String get rulesSubtitle => '支持目录文件变更防抖触发，或按周与固定时间定时同步。';

  @override
  String get actionAddRule => '添加规则';

  @override
  String get rulesEmptyHint => '尚未配置自动触发规则，可点击右上角“添加规则”启用目录监听或定时闹钟。';

  @override
  String get ruleDirectoryDesc => '目录内容变化时自动同步';

  @override
  String get ruleDirectoryKind => '目录变更触发';

  @override
  String get ruleAlarmKind => '定时闹钟触发';

  @override
  String ruleAlarmDesc(String days, String time, String zone) {
    return '每周 $days $time ($zone)';
  }

  @override
  String get tooltipDeleteRule => '删除规则';

  @override
  String get dialogAddRuleTitle => '新增同步触发规则';

  @override
  String get ruleSegmentDirectory => '目录变更';

  @override
  String get ruleSegmentAlarm => '定时闹钟';

  @override
  String get fieldAlarmTimeLabel => '触发时间 (HH:mm)';

  @override
  String get weekdayMon => '周一';

  @override
  String get weekdayTue => '周二';

  @override
  String get weekdayWed => '周三';

  @override
  String get weekdayThu => '周四';

  @override
  String get weekdayFri => '周五';

  @override
  String get weekdaySat => '周六';

  @override
  String get weekdaySun => '周日';

  @override
  String get settingsAppearanceTitle => '界面语言';

  @override
  String get settingsLanguageLabel => '显示语言';

  @override
  String get settingsLanguageDesc => '默认跟随操作系统语言，也可随时切换并立即生效。';

  @override
  String get langSystem => '跟随系统';

  @override
  String get langZh => '简体中文';

  @override
  String get langEn => 'English';

  @override
  String get settingsNodeIdentityTitle => '本机节点身份';

  @override
  String get settingsNodeName => '节点名称';

  @override
  String get settingsNodeId => 'Node ID';

  @override
  String get settingsDeviceId => 'Device ID';

  @override
  String get settingsSyncPort => '局域网同步端口';

  @override
  String get settingsTlsFingerprint => 'TLS 证书指纹';

  @override
  String get tooltipCopyFingerprint => '复制证书指纹';

  @override
  String get snackbarFingerprintCopied => '已复制证书指纹';

  @override
  String get settingsStorageTitle => '数据存储与 Web 演示端联调';

  @override
  String get settingsDataDir => '本地数据目录';

  @override
  String get actionOpenDir => '打开目录';

  @override
  String get settingsLocalHttp => '本地管理 HTTP 服务';

  @override
  String get actionCopyAddress => '复制地址';

  @override
  String get snackbarHttpOriginCopied => '已复制本地管理服务地址';

  @override
  String get settingsLocalHttpDesc =>
      '该地址仅绑定本机回环 127.0.0.1，用于连接标准 Vue 3 课程设计演示端。';

  @override
  String get emptyZeroGroupsTitle => '尚未配置同步组';

  @override
  String get emptyZeroGroupsDesc =>
      '每个同步组绑定本机一个独立根目录，并生成 8 位组 ID。你可以新建一个同步组，或输入另一台设备的组 ID 加入同步。';

  @override
  String get timeUnknown => '时间未知';

  @override
  String get startupFailedTitle => 'ItemSync 启动失败';

  @override
  String get fbPasswordEmpty => '密码不能为空';

  @override
  String get fbPasswordRequired => '请输入本机密码';

  @override
  String get fbPasswordWrong => '密码错误';

  @override
  String get fbPasswordSet => '已设置本机密码并解锁';

  @override
  String fbGroupCreated(String id) {
    return '已创建同步组 $id';
  }

  @override
  String fbGroupJoined(String id) {
    return '已加入同步组 $id';
  }

  @override
  String fbGroupRenamed(String name) {
    return '已重命名为 $name';
  }

  @override
  String get fbGroupEnabled => '已启用同步组';

  @override
  String get fbGroupDisabled => '已停用同步组';

  @override
  String get fbGroupRootChanged => '已更新同步根目录';

  @override
  String get fbGroupDeleted => '已移除同步组（本地文件已保留）';

  @override
  String fbDeviceTrusted(String id) {
    return '已信任设备 $id';
  }

  @override
  String fbDeviceUntrusted(String id) {
    return '已取消信任设备 $id';
  }

  @override
  String get fbSyncLocalOnly => '已完成本地索引扫描（当前无在线互信设备）';

  @override
  String fbSyncCompleted(int pulled, int conflicts) {
    return '同步完成：拉取 $pulled 项，冲突 $conflicts 项';
  }

  @override
  String fbSyncAllCompleted(int sessions, int pulled) {
    return '全部同步完成：共执行 $sessions 次对端会话，拉取 $pulled 项';
  }

  @override
  String get fbConflictResolved => '冲突已处理';

  @override
  String get fbVersionRestored => '已恢复到所选历史版本';

  @override
  String get fbRuleAdded => '已添加同步规则';

  @override
  String get fbRuleDeleted => '已删除同步规则';

  @override
  String get fbDataDirOpened => '已打开数据目录';

  @override
  String get fbDataDirUnsupported => '当前平台不支持直接打开目录';
}
