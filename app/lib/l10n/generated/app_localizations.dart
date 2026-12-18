import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
      : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('zh')
  ];

  /// No description provided for @appTitle.
  ///
  /// In zh, this message translates to:
  /// **'ItemSync'**
  String get appTitle;

  /// No description provided for @brandSubtitleCompact.
  ///
  /// In zh, this message translates to:
  /// **'局域网双向同步'**
  String get brandSubtitleCompact;

  /// No description provided for @brandHeroTitle.
  ///
  /// In zh, this message translates to:
  /// **'无中心局域网双向同步'**
  String get brandHeroTitle;

  /// No description provided for @brandHeroDescription.
  ///
  /// In zh, this message translates to:
  /// **'文件直接在你的 Windows 与 Android 设备之间流动，不经过第三方云端，每次变更保留可追溯的内容寻址快照。'**
  String get brandHeroDescription;

  /// No description provided for @brandSpecTrustTitle.
  ///
  /// In zh, this message translates to:
  /// **'成对互信与指纹固定'**
  String get brandSpecTrustTitle;

  /// No description provided for @brandSpecTrustDetail.
  ///
  /// In zh, this message translates to:
  /// **'同组可见不等于自动同步，须由两端分别确认信任'**
  String get brandSpecTrustDetail;

  /// No description provided for @brandSpecHistoryTitle.
  ///
  /// In zh, this message translates to:
  /// **'文件级 CAS 版本历史'**
  String get brandSpecHistoryTitle;

  /// No description provided for @brandSpecHistoryDetail.
  ///
  /// In zh, this message translates to:
  /// **'冲突自动保留副本，误覆盖可随时恢复历史快照'**
  String get brandSpecHistoryDetail;

  /// No description provided for @brandTagline.
  ///
  /// In zh, this message translates to:
  /// **'LOCAL-FIRST PEER WORKBENCH'**
  String get brandTagline;

  /// No description provided for @lockBadgeSetup.
  ///
  /// In zh, this message translates to:
  /// **'首次初始化'**
  String get lockBadgeSetup;

  /// No description provided for @lockBadgeLocked.
  ///
  /// In zh, this message translates to:
  /// **'管理界面已锁定'**
  String get lockBadgeLocked;

  /// No description provided for @lockHeadingSetup.
  ///
  /// In zh, this message translates to:
  /// **'设置本机密码'**
  String get lockHeadingSetup;

  /// No description provided for @lockHeadingUnlock.
  ///
  /// In zh, this message translates to:
  /// **'解锁 ItemSync'**
  String get lockHeadingUnlock;

  /// No description provided for @lockSubtitleSetup.
  ///
  /// In zh, this message translates to:
  /// **'首次启动请设置本机管理密码'**
  String get lockSubtitleSetup;

  /// No description provided for @lockSubtitleUnlock.
  ///
  /// In zh, this message translates to:
  /// **'输入本机管理密码以解锁同步控制台'**
  String get lockSubtitleUnlock;

  /// No description provided for @lockFieldSetupLabel.
  ///
  /// In zh, this message translates to:
  /// **'本机管理密码'**
  String get lockFieldSetupLabel;

  /// No description provided for @lockFieldUnlockLabel.
  ///
  /// In zh, this message translates to:
  /// **'本机密码'**
  String get lockFieldUnlockLabel;

  /// No description provided for @lockFieldConfirmLabel.
  ///
  /// In zh, this message translates to:
  /// **'确认本机密码'**
  String get lockFieldConfirmLabel;

  /// No description provided for @lockShowPasswordTooltip.
  ///
  /// In zh, this message translates to:
  /// **'显示密码'**
  String get lockShowPasswordTooltip;

  /// No description provided for @lockHidePasswordTooltip.
  ///
  /// In zh, this message translates to:
  /// **'隐藏密码'**
  String get lockHidePasswordTooltip;

  /// No description provided for @lockSubmitSetup.
  ///
  /// In zh, this message translates to:
  /// **'保存密码并进入'**
  String get lockSubmitSetup;

  /// No description provided for @lockSubmitUnlock.
  ///
  /// In zh, this message translates to:
  /// **'解锁控制台'**
  String get lockSubmitUnlock;

  /// No description provided for @lockSecurityNote.
  ///
  /// In zh, this message translates to:
  /// **'本机密码仅保护管理界面操作，不中断后台已建立的局域网同步，也不会加密同步目录中的原始文件。'**
  String get lockSecurityNote;

  /// No description provided for @lockValidationEmpty.
  ///
  /// In zh, this message translates to:
  /// **'请输入初始密码'**
  String get lockValidationEmpty;

  /// No description provided for @lockValidationMismatch.
  ///
  /// In zh, this message translates to:
  /// **'两次输入的密码不一致'**
  String get lockValidationMismatch;

  /// No description provided for @tabOverviewDevices.
  ///
  /// In zh, this message translates to:
  /// **'概览与设备'**
  String get tabOverviewDevices;

  /// No description provided for @tabConflicts.
  ///
  /// In zh, this message translates to:
  /// **'冲突处理'**
  String get tabConflicts;

  /// No description provided for @tabHistory.
  ///
  /// In zh, this message translates to:
  /// **'版本历史'**
  String get tabHistory;

  /// No description provided for @tabRules.
  ///
  /// In zh, this message translates to:
  /// **'同步规则'**
  String get tabRules;

  /// No description provided for @tabSettings.
  ///
  /// In zh, this message translates to:
  /// **'本机设置'**
  String get tabSettings;

  /// No description provided for @headerWorkbench.
  ///
  /// In zh, this message translates to:
  /// **'工作台'**
  String get headerWorkbench;

  /// No description provided for @tooltipCopyGroupId.
  ///
  /// In zh, this message translates to:
  /// **'点击复制同步组 ID'**
  String get tooltipCopyGroupId;

  /// No description provided for @snackbarGroupIdCopied.
  ///
  /// In zh, this message translates to:
  /// **'已复制同步组 ID：{groupId}'**
  String snackbarGroupIdCopied(String groupId);

  /// No description provided for @tooltipRefreshStatus.
  ///
  /// In zh, this message translates to:
  /// **'刷新状态'**
  String get tooltipRefreshStatus;

  /// No description provided for @actionSyncAll.
  ///
  /// In zh, this message translates to:
  /// **'同步全部'**
  String get actionSyncAll;

  /// No description provided for @tooltipLockUi.
  ///
  /// In zh, this message translates to:
  /// **'锁定界面'**
  String get tooltipLockUi;

  /// No description provided for @actionClose.
  ///
  /// In zh, this message translates to:
  /// **'关闭'**
  String get actionClose;

  /// No description provided for @actionCancel.
  ///
  /// In zh, this message translates to:
  /// **'取消'**
  String get actionCancel;

  /// No description provided for @sidebarGroupsTitle.
  ///
  /// In zh, this message translates to:
  /// **'同步组 ({count}/5)'**
  String sidebarGroupsTitle(int count);

  /// No description provided for @sidebarEmptyHint.
  ///
  /// In zh, this message translates to:
  /// **'暂无同步组\n可在下方新建或加入已有同步组'**
  String get sidebarEmptyHint;

  /// No description provided for @statusRunning.
  ///
  /// In zh, this message translates to:
  /// **'运行中'**
  String get statusRunning;

  /// No description provided for @statusDisabled.
  ///
  /// In zh, this message translates to:
  /// **'已停用'**
  String get statusDisabled;

  /// No description provided for @actionCreateGroup.
  ///
  /// In zh, this message translates to:
  /// **'新建同步组'**
  String get actionCreateGroup;

  /// No description provided for @actionJoinGroup.
  ///
  /// In zh, this message translates to:
  /// **'加入已有组'**
  String get actionJoinGroup;

  /// No description provided for @dialogJoinGroupTitle.
  ///
  /// In zh, this message translates to:
  /// **'加入已有同步组'**
  String get dialogJoinGroupTitle;

  /// No description provided for @dialogCreateGroupTitle.
  ///
  /// In zh, this message translates to:
  /// **'新建同步组'**
  String get dialogCreateGroupTitle;

  /// No description provided for @dialogJoinGroupDesc.
  ///
  /// In zh, this message translates to:
  /// **'输入另一台设备显示的 8 位组 ID，并指定本机存放文件的同步根目录。'**
  String get dialogJoinGroupDesc;

  /// No description provided for @dialogCreateGroupDesc.
  ///
  /// In zh, this message translates to:
  /// **'新建组将生成 8 位组 ID；同组其他设备输入该 ID 并建立双向信任即可同步。'**
  String get dialogCreateGroupDesc;

  /// No description provided for @fieldGroupIdLabel.
  ///
  /// In zh, this message translates to:
  /// **'8 位同步组 ID'**
  String get fieldGroupIdLabel;

  /// No description provided for @fieldGroupIdHint.
  ///
  /// In zh, this message translates to:
  /// **'例如 abcd1234'**
  String get fieldGroupIdHint;

  /// No description provided for @fieldGroupNameLabel.
  ///
  /// In zh, this message translates to:
  /// **'同步组名称'**
  String get fieldGroupNameLabel;

  /// No description provided for @fieldGroupNameHint.
  ///
  /// In zh, this message translates to:
  /// **'例如 课程设计资料'**
  String get fieldGroupNameHint;

  /// No description provided for @fieldGroupRootLabel.
  ///
  /// In zh, this message translates to:
  /// **'本地同步根目录路径'**
  String get fieldGroupRootLabel;

  /// No description provided for @fieldGroupRootHint.
  ///
  /// In zh, this message translates to:
  /// **'例如 D:\\Sync\\Project'**
  String get fieldGroupRootHint;

  /// No description provided for @actionJoinGroupSubmit.
  ///
  /// In zh, this message translates to:
  /// **'加入同步组'**
  String get actionJoinGroupSubmit;

  /// No description provided for @actionCreateGroupSubmit.
  ///
  /// In zh, this message translates to:
  /// **'创建同步组'**
  String get actionCreateGroupSubmit;

  /// No description provided for @labelSyncRoot.
  ///
  /// In zh, this message translates to:
  /// **'同步根目录'**
  String get labelSyncRoot;

  /// No description provided for @actionSyncNow.
  ///
  /// In zh, this message translates to:
  /// **'立即同步'**
  String get actionSyncNow;

  /// No description provided for @telemetryRunState.
  ///
  /// In zh, this message translates to:
  /// **'运行状态'**
  String get telemetryRunState;

  /// No description provided for @telemetryListening.
  ///
  /// In zh, this message translates to:
  /// **'正在监听'**
  String get telemetryListening;

  /// No description provided for @telemetryDisabled.
  ///
  /// In zh, this message translates to:
  /// **'已停用'**
  String get telemetryDisabled;

  /// No description provided for @telemetrySyncPort.
  ///
  /// In zh, this message translates to:
  /// **'同步端口'**
  String get telemetrySyncPort;

  /// No description provided for @telemetryNotListening.
  ///
  /// In zh, this message translates to:
  /// **'未监听'**
  String get telemetryNotListening;

  /// No description provided for @telemetryOpenConflicts.
  ///
  /// In zh, this message translates to:
  /// **'未处理冲突'**
  String get telemetryOpenConflicts;

  /// No description provided for @telemetryConflictsCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 项'**
  String telemetryConflictsCount(int count);

  /// No description provided for @telemetryKnownDevices.
  ///
  /// In zh, this message translates to:
  /// **'局域网已知设备'**
  String get telemetryKnownDevices;

  /// No description provided for @telemetryDevicesCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 台'**
  String telemetryDevicesCount(int count);

  /// No description provided for @telemetryLastSync.
  ///
  /// In zh, this message translates to:
  /// **'最近同步计数'**
  String get telemetryLastSync;

  /// No description provided for @telemetryLastSyncValue.
  ///
  /// In zh, this message translates to:
  /// **'拉取 {pulled} / 删除 {deleted} / 冲突 {conflicts} / 待推 {pendingPush}'**
  String telemetryLastSyncValue(
      int pulled, int deleted, int conflicts, int pendingPush);

  /// No description provided for @trustWarningBanner.
  ///
  /// In zh, this message translates to:
  /// **'检测到同组局域网在线设备，但当前尚未信任任何设备。请在下方成对信任列表中核对设备 ID 后开启信任。'**
  String get trustWarningBanner;

  /// No description provided for @lastErrorBanner.
  ///
  /// In zh, this message translates to:
  /// **'最近同步错误：{error}'**
  String lastErrorBanner(String error);

  /// No description provided for @actionRename.
  ///
  /// In zh, this message translates to:
  /// **'重命名'**
  String get actionRename;

  /// No description provided for @actionChangeRoot.
  ///
  /// In zh, this message translates to:
  /// **'更换目录'**
  String get actionChangeRoot;

  /// No description provided for @actionDisableGroup.
  ///
  /// In zh, this message translates to:
  /// **'停用同步组'**
  String get actionDisableGroup;

  /// No description provided for @actionEnableGroup.
  ///
  /// In zh, this message translates to:
  /// **'启用同步组'**
  String get actionEnableGroup;

  /// No description provided for @actionDeleteGroup.
  ///
  /// In zh, this message translates to:
  /// **'移除同步组'**
  String get actionDeleteGroup;

  /// No description provided for @dialogRenameTitle.
  ///
  /// In zh, this message translates to:
  /// **'重命名同步组'**
  String get dialogRenameTitle;

  /// No description provided for @actionSaveName.
  ///
  /// In zh, this message translates to:
  /// **'保存名称'**
  String get actionSaveName;

  /// No description provided for @dialogChangeRootTitle.
  ///
  /// In zh, this message translates to:
  /// **'更换同步根目录'**
  String get dialogChangeRootTitle;

  /// No description provided for @fieldNewRootLabel.
  ///
  /// In zh, this message translates to:
  /// **'新同步目录路径'**
  String get fieldNewRootLabel;

  /// No description provided for @actionConfirmChange.
  ///
  /// In zh, this message translates to:
  /// **'确认更换'**
  String get actionConfirmChange;

  /// No description provided for @dialogDeleteGroupTitle.
  ///
  /// In zh, this message translates to:
  /// **'确认移除同步组'**
  String get dialogDeleteGroupTitle;

  /// No description provided for @dialogDeleteGroupContent.
  ///
  /// In zh, this message translates to:
  /// **'将移除同步组“{name}”的配置、历史元数据与设备信任记录，磁盘上的同步目录文件会被保留。'**
  String dialogDeleteGroupContent(String name);

  /// No description provided for @actionConfirmDelete.
  ///
  /// In zh, this message translates to:
  /// **'确认移除'**
  String get actionConfirmDelete;

  /// No description provided for @sectionPeerTrustTitle.
  ///
  /// In zh, this message translates to:
  /// **'局域网设备与成对信任'**
  String get sectionPeerTrustTitle;

  /// No description provided for @sectionPeerTrustSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'两端各自确认信任后才允许交换清单与文件'**
  String get sectionPeerTrustSubtitle;

  /// No description provided for @peersEmptyTitle.
  ///
  /// In zh, this message translates to:
  /// **'暂未发现同组局域网设备'**
  String get peersEmptyTitle;

  /// No description provided for @peersEmptyEnabledHint.
  ///
  /// In zh, this message translates to:
  /// **'请确认另一台设备已加入相同的 8 位同步组 ID，且位于同一局域网并允许 UDP 组播发现。'**
  String get peersEmptyEnabledHint;

  /// No description provided for @peersEmptyDisabledHint.
  ///
  /// In zh, this message translates to:
  /// **'当前同步组已停用，启用后将恢复局域网设备发现。'**
  String get peersEmptyDisabledHint;

  /// No description provided for @colDeviceIdentity.
  ///
  /// In zh, this message translates to:
  /// **'设备与标识'**
  String get colDeviceIdentity;

  /// No description provided for @colPresence.
  ///
  /// In zh, this message translates to:
  /// **'在线状态'**
  String get colPresence;

  /// No description provided for @colLocalTrust.
  ///
  /// In zh, this message translates to:
  /// **'本机信任对方'**
  String get colLocalTrust;

  /// No description provided for @colRemoteTrustAndLink.
  ///
  /// In zh, this message translates to:
  /// **'对方信任与链路状态'**
  String get colRemoteTrustAndLink;

  /// No description provided for @presenceOnline.
  ///
  /// In zh, this message translates to:
  /// **'在线'**
  String get presenceOnline;

  /// No description provided for @presenceOffline.
  ///
  /// In zh, this message translates to:
  /// **'离线'**
  String get presenceOffline;

  /// No description provided for @presenceUnchecked.
  ///
  /// In zh, this message translates to:
  /// **'未检测'**
  String get presenceUnchecked;

  /// No description provided for @presenceDisabled.
  ///
  /// In zh, this message translates to:
  /// **'未检测（组已停用）'**
  String get presenceDisabled;

  /// No description provided for @trustTrusted.
  ///
  /// In zh, this message translates to:
  /// **'已信任'**
  String get trustTrusted;

  /// No description provided for @trustUntrusted.
  ///
  /// In zh, this message translates to:
  /// **'未信任'**
  String get trustUntrusted;

  /// No description provided for @localTrustLabel.
  ///
  /// In zh, this message translates to:
  /// **'本机：{status}'**
  String localTrustLabel(String status);

  /// No description provided for @remoteTrustLabel.
  ///
  /// In zh, this message translates to:
  /// **'对方：{status}'**
  String remoteTrustLabel(String status);

  /// No description provided for @remoteTrusted.
  ///
  /// In zh, this message translates to:
  /// **'已信任本机'**
  String get remoteTrusted;

  /// No description provided for @remoteUntrusted.
  ///
  /// In zh, this message translates to:
  /// **'未信任本机'**
  String get remoteUntrusted;

  /// No description provided for @remoteUnknown.
  ///
  /// In zh, this message translates to:
  /// **'未知'**
  String get remoteUnknown;

  /// No description provided for @trustSummaryMutual.
  ///
  /// In zh, this message translates to:
  /// **'双方均已确认信任'**
  String get trustSummaryMutual;

  /// No description provided for @trustSummaryLocalOnly.
  ///
  /// In zh, this message translates to:
  /// **'本机已信任，等待对方确认'**
  String get trustSummaryLocalOnly;

  /// No description provided for @trustSummaryLocalUnknownRemote.
  ///
  /// In zh, this message translates to:
  /// **'本机已信任，对方信任状态未知'**
  String get trustSummaryLocalUnknownRemote;

  /// No description provided for @trustSummaryRemoteOnly.
  ///
  /// In zh, this message translates to:
  /// **'对方已信任本机，本机尚未开启信任'**
  String get trustSummaryRemoteOnly;

  /// No description provided for @trustSummaryNeither.
  ///
  /// In zh, this message translates to:
  /// **'本机未信任该设备，不会同步文件'**
  String get trustSummaryNeither;

  /// No description provided for @conflictsSelectGroupHint.
  ///
  /// In zh, this message translates to:
  /// **'请先选择或创建一个同步组以查看冲突记录。'**
  String get conflictsSelectGroupHint;

  /// No description provided for @conflictsEmptyTitle.
  ///
  /// In zh, this message translates to:
  /// **'当前同步组没有未处理的冲突'**
  String get conflictsEmptyTitle;

  /// No description provided for @conflictsEmptyDesc.
  ///
  /// In zh, this message translates to:
  /// **'当两台设备同时修改同一文件时，系统会自动保留冲突副本并在此列出，供你决定保留哪一版。'**
  String get conflictsEmptyDesc;

  /// No description provided for @conflictBadgeOpen.
  ///
  /// In zh, this message translates to:
  /// **'待处理冲突'**
  String get conflictBadgeOpen;

  /// No description provided for @conflictDetectedAt.
  ///
  /// In zh, this message translates to:
  /// **'发现时间：{time}'**
  String conflictDetectedAt(String time);

  /// No description provided for @conflictLocalCopy.
  ///
  /// In zh, this message translates to:
  /// **'本地冲突副本：{path}'**
  String conflictLocalCopy(String path);

  /// No description provided for @actionKeepLocal.
  ///
  /// In zh, this message translates to:
  /// **'保留本地'**
  String get actionKeepLocal;

  /// No description provided for @actionKeepRemote.
  ///
  /// In zh, this message translates to:
  /// **'保留远端'**
  String get actionKeepRemote;

  /// No description provided for @actionKeepBoth.
  ///
  /// In zh, this message translates to:
  /// **'保留两份'**
  String get actionKeepBoth;

  /// No description provided for @historySelectGroupHint.
  ///
  /// In zh, this message translates to:
  /// **'请先选择或创建一个同步组以查看文件版本历史。'**
  String get historySelectGroupHint;

  /// No description provided for @historyEmptyTitle.
  ///
  /// In zh, this message translates to:
  /// **'暂无已索引的文件版本'**
  String get historyEmptyTitle;

  /// No description provided for @historyEmptyDesc.
  ///
  /// In zh, this message translates to:
  /// **'回到「概览与设备」点击“立即同步”扫描本地根目录后，文件快照会自动记录到 CAS 版本库。'**
  String get historyEmptyDesc;

  /// No description provided for @historyTrackedFiles.
  ///
  /// In zh, this message translates to:
  /// **'已追踪文件 ({count})'**
  String historyTrackedFiles(int count);

  /// No description provided for @historySnapshotsHeader.
  ///
  /// In zh, this message translates to:
  /// **'CAS 历史快照：{path}'**
  String historySnapshotsHeader(String path);

  /// No description provided for @historySheetTitle.
  ///
  /// In zh, this message translates to:
  /// **'历史版本：{path}'**
  String historySheetTitle(String path);

  /// No description provided for @historyNoSnapshots.
  ///
  /// In zh, this message translates to:
  /// **'该文件尚无历史快照。'**
  String get historyNoSnapshots;

  /// No description provided for @historyCurrentVersion.
  ///
  /// In zh, this message translates to:
  /// **'当前版本'**
  String get historyCurrentVersion;

  /// No description provided for @historyRecordedAt.
  ///
  /// In zh, this message translates to:
  /// **'记录时间：{time}'**
  String historyRecordedAt(String time);

  /// No description provided for @actionRestoreVersion.
  ///
  /// In zh, this message translates to:
  /// **'恢复此版本'**
  String get actionRestoreVersion;

  /// No description provided for @rulesSelectGroupHint.
  ///
  /// In zh, this message translates to:
  /// **'请先选择或创建一个同步组以配置同步规则。'**
  String get rulesSelectGroupHint;

  /// No description provided for @rulesHeader.
  ///
  /// In zh, this message translates to:
  /// **'自动触发规则 ({count})'**
  String rulesHeader(int count);

  /// No description provided for @rulesSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'支持目录文件变更防抖触发，或按周与固定时间定时同步。'**
  String get rulesSubtitle;

  /// No description provided for @actionAddRule.
  ///
  /// In zh, this message translates to:
  /// **'添加规则'**
  String get actionAddRule;

  /// No description provided for @rulesEmptyHint.
  ///
  /// In zh, this message translates to:
  /// **'尚未配置自动触发规则，可点击右上角“添加规则”启用目录监听或定时闹钟。'**
  String get rulesEmptyHint;

  /// No description provided for @ruleDirectoryDesc.
  ///
  /// In zh, this message translates to:
  /// **'目录内容变化时自动同步'**
  String get ruleDirectoryDesc;

  /// No description provided for @ruleDirectoryKind.
  ///
  /// In zh, this message translates to:
  /// **'目录变更触发'**
  String get ruleDirectoryKind;

  /// No description provided for @ruleAlarmKind.
  ///
  /// In zh, this message translates to:
  /// **'定时闹钟触发'**
  String get ruleAlarmKind;

  /// No description provided for @ruleAlarmDesc.
  ///
  /// In zh, this message translates to:
  /// **'每周 {days} {time} ({zone})'**
  String ruleAlarmDesc(String days, String time, String zone);

  /// No description provided for @tooltipDeleteRule.
  ///
  /// In zh, this message translates to:
  /// **'删除规则'**
  String get tooltipDeleteRule;

  /// No description provided for @dialogAddRuleTitle.
  ///
  /// In zh, this message translates to:
  /// **'新增同步触发规则'**
  String get dialogAddRuleTitle;

  /// No description provided for @ruleSegmentDirectory.
  ///
  /// In zh, this message translates to:
  /// **'目录变更'**
  String get ruleSegmentDirectory;

  /// No description provided for @ruleSegmentAlarm.
  ///
  /// In zh, this message translates to:
  /// **'定时闹钟'**
  String get ruleSegmentAlarm;

  /// No description provided for @fieldAlarmTimeLabel.
  ///
  /// In zh, this message translates to:
  /// **'触发时间 (HH:mm)'**
  String get fieldAlarmTimeLabel;

  /// No description provided for @weekdayMon.
  ///
  /// In zh, this message translates to:
  /// **'周一'**
  String get weekdayMon;

  /// No description provided for @weekdayTue.
  ///
  /// In zh, this message translates to:
  /// **'周二'**
  String get weekdayTue;

  /// No description provided for @weekdayWed.
  ///
  /// In zh, this message translates to:
  /// **'周三'**
  String get weekdayWed;

  /// No description provided for @weekdayThu.
  ///
  /// In zh, this message translates to:
  /// **'周四'**
  String get weekdayThu;

  /// No description provided for @weekdayFri.
  ///
  /// In zh, this message translates to:
  /// **'周五'**
  String get weekdayFri;

  /// No description provided for @weekdaySat.
  ///
  /// In zh, this message translates to:
  /// **'周六'**
  String get weekdaySat;

  /// No description provided for @weekdaySun.
  ///
  /// In zh, this message translates to:
  /// **'周日'**
  String get weekdaySun;

  /// No description provided for @settingsAppearanceTitle.
  ///
  /// In zh, this message translates to:
  /// **'界面语言'**
  String get settingsAppearanceTitle;

  /// No description provided for @settingsLanguageLabel.
  ///
  /// In zh, this message translates to:
  /// **'显示语言'**
  String get settingsLanguageLabel;

  /// No description provided for @settingsLanguageDesc.
  ///
  /// In zh, this message translates to:
  /// **'默认跟随操作系统语言，也可随时切换并立即生效。'**
  String get settingsLanguageDesc;

  /// No description provided for @langSystem.
  ///
  /// In zh, this message translates to:
  /// **'跟随系统'**
  String get langSystem;

  /// No description provided for @langZh.
  ///
  /// In zh, this message translates to:
  /// **'简体中文'**
  String get langZh;

  /// No description provided for @langEn.
  ///
  /// In zh, this message translates to:
  /// **'English'**
  String get langEn;

  /// No description provided for @settingsNodeIdentityTitle.
  ///
  /// In zh, this message translates to:
  /// **'本机节点身份'**
  String get settingsNodeIdentityTitle;

  /// No description provided for @settingsNodeName.
  ///
  /// In zh, this message translates to:
  /// **'节点名称'**
  String get settingsNodeName;

  /// No description provided for @settingsNodeId.
  ///
  /// In zh, this message translates to:
  /// **'Node ID'**
  String get settingsNodeId;

  /// No description provided for @settingsDeviceId.
  ///
  /// In zh, this message translates to:
  /// **'Device ID'**
  String get settingsDeviceId;

  /// No description provided for @settingsSyncPort.
  ///
  /// In zh, this message translates to:
  /// **'局域网同步端口'**
  String get settingsSyncPort;

  /// No description provided for @settingsTlsFingerprint.
  ///
  /// In zh, this message translates to:
  /// **'TLS 证书指纹'**
  String get settingsTlsFingerprint;

  /// No description provided for @tooltipCopyFingerprint.
  ///
  /// In zh, this message translates to:
  /// **'复制证书指纹'**
  String get tooltipCopyFingerprint;

  /// No description provided for @snackbarFingerprintCopied.
  ///
  /// In zh, this message translates to:
  /// **'已复制证书指纹'**
  String get snackbarFingerprintCopied;

  /// No description provided for @settingsStorageTitle.
  ///
  /// In zh, this message translates to:
  /// **'数据存储与 Web 演示端联调'**
  String get settingsStorageTitle;

  /// No description provided for @settingsDataDir.
  ///
  /// In zh, this message translates to:
  /// **'本地数据目录'**
  String get settingsDataDir;

  /// No description provided for @actionOpenDir.
  ///
  /// In zh, this message translates to:
  /// **'打开目录'**
  String get actionOpenDir;

  /// No description provided for @settingsLocalHttp.
  ///
  /// In zh, this message translates to:
  /// **'本地管理 HTTP 服务'**
  String get settingsLocalHttp;

  /// No description provided for @actionCopyAddress.
  ///
  /// In zh, this message translates to:
  /// **'复制地址'**
  String get actionCopyAddress;

  /// No description provided for @snackbarHttpOriginCopied.
  ///
  /// In zh, this message translates to:
  /// **'已复制本地管理服务地址'**
  String get snackbarHttpOriginCopied;

  /// No description provided for @settingsLocalHttpDesc.
  ///
  /// In zh, this message translates to:
  /// **'该地址仅绑定本机回环 127.0.0.1，用于连接标准 Vue 3 课程设计演示端。'**
  String get settingsLocalHttpDesc;

  /// No description provided for @emptyZeroGroupsTitle.
  ///
  /// In zh, this message translates to:
  /// **'尚未配置同步组'**
  String get emptyZeroGroupsTitle;

  /// No description provided for @emptyZeroGroupsDesc.
  ///
  /// In zh, this message translates to:
  /// **'每个同步组绑定本机一个独立根目录，并生成 8 位组 ID。你可以新建一个同步组，或输入另一台设备的组 ID 加入同步。'**
  String get emptyZeroGroupsDesc;

  /// No description provided for @timeUnknown.
  ///
  /// In zh, this message translates to:
  /// **'时间未知'**
  String get timeUnknown;

  /// No description provided for @startupFailedTitle.
  ///
  /// In zh, this message translates to:
  /// **'ItemSync 启动失败'**
  String get startupFailedTitle;

  /// No description provided for @fbPasswordEmpty.
  ///
  /// In zh, this message translates to:
  /// **'密码不能为空'**
  String get fbPasswordEmpty;

  /// No description provided for @fbPasswordRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入本机密码'**
  String get fbPasswordRequired;

  /// No description provided for @fbPasswordWrong.
  ///
  /// In zh, this message translates to:
  /// **'密码错误'**
  String get fbPasswordWrong;

  /// No description provided for @fbPasswordSet.
  ///
  /// In zh, this message translates to:
  /// **'已设置本机密码并解锁'**
  String get fbPasswordSet;

  /// No description provided for @fbGroupCreated.
  ///
  /// In zh, this message translates to:
  /// **'已创建同步组 {id}'**
  String fbGroupCreated(String id);

  /// No description provided for @fbGroupJoined.
  ///
  /// In zh, this message translates to:
  /// **'已加入同步组 {id}'**
  String fbGroupJoined(String id);

  /// No description provided for @fbGroupRenamed.
  ///
  /// In zh, this message translates to:
  /// **'已重命名为 {name}'**
  String fbGroupRenamed(String name);

  /// No description provided for @fbGroupEnabled.
  ///
  /// In zh, this message translates to:
  /// **'已启用同步组'**
  String get fbGroupEnabled;

  /// No description provided for @fbGroupDisabled.
  ///
  /// In zh, this message translates to:
  /// **'已停用同步组'**
  String get fbGroupDisabled;

  /// No description provided for @fbGroupRootChanged.
  ///
  /// In zh, this message translates to:
  /// **'已更新同步根目录'**
  String get fbGroupRootChanged;

  /// No description provided for @fbGroupDeleted.
  ///
  /// In zh, this message translates to:
  /// **'已移除同步组（本地文件已保留）'**
  String get fbGroupDeleted;

  /// No description provided for @fbDeviceTrusted.
  ///
  /// In zh, this message translates to:
  /// **'已信任设备 {id}'**
  String fbDeviceTrusted(String id);

  /// No description provided for @fbDeviceUntrusted.
  ///
  /// In zh, this message translates to:
  /// **'已取消信任设备 {id}'**
  String fbDeviceUntrusted(String id);

  /// No description provided for @fbSyncLocalOnly.
  ///
  /// In zh, this message translates to:
  /// **'已完成本地索引扫描（当前无在线互信设备）'**
  String get fbSyncLocalOnly;

  /// No description provided for @fbSyncCompleted.
  ///
  /// In zh, this message translates to:
  /// **'同步完成：拉取 {pulled} 项，冲突 {conflicts} 项'**
  String fbSyncCompleted(int pulled, int conflicts);

  /// No description provided for @fbSyncAllCompleted.
  ///
  /// In zh, this message translates to:
  /// **'全部同步完成：共执行 {sessions} 次对端会话，拉取 {pulled} 项'**
  String fbSyncAllCompleted(int sessions, int pulled);

  /// No description provided for @fbConflictResolved.
  ///
  /// In zh, this message translates to:
  /// **'冲突已处理'**
  String get fbConflictResolved;

  /// No description provided for @fbVersionRestored.
  ///
  /// In zh, this message translates to:
  /// **'已恢复到所选历史版本'**
  String get fbVersionRestored;

  /// No description provided for @fbRuleAdded.
  ///
  /// In zh, this message translates to:
  /// **'已添加同步规则'**
  String get fbRuleAdded;

  /// No description provided for @fbRuleDeleted.
  ///
  /// In zh, this message translates to:
  /// **'已删除同步规则'**
  String get fbRuleDeleted;

  /// No description provided for @fbDataDirOpened.
  ///
  /// In zh, this message translates to:
  /// **'已打开数据目录'**
  String get fbDataDirOpened;

  /// No description provided for @fbDataDirUnsupported.
  ///
  /// In zh, this message translates to:
  /// **'当前平台不支持直接打开目录'**
  String get fbDataDirUnsupported;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
      'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}
