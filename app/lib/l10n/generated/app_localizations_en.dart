// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'ItemSync';

  @override
  String get brandSubtitleCompact => 'LAN Two-Way Sync';

  @override
  String get brandHeroTitle => 'Serverless LAN Two-Way Sync';

  @override
  String get brandHeroDescription =>
      'Files move directly between your Windows and Android devices with no cloud intermediary, keeping verifiable content-addressed snapshots of every change.';

  @override
  String get brandSpecTrustTitle => 'Pairwise Trust & Pinning';

  @override
  String get brandSpecTrustDetail =>
      'Being in the same group never starts sync until both peers confirm trust';

  @override
  String get brandSpecHistoryTitle => 'File-Level CAS Version History';

  @override
  String get brandSpecHistoryDetail =>
      'Conflicts preserve local copies and any previous snapshot can be restored';

  @override
  String get brandTagline => 'LOCAL-FIRST PEER WORKBENCH';

  @override
  String get lockBadgeSetup => 'Initial Setup';

  @override
  String get lockBadgeLocked => 'Console Locked';

  @override
  String get lockHeadingSetup => 'Set Local Password';

  @override
  String get lockHeadingUnlock => 'Unlock ItemSync';

  @override
  String get lockSubtitleSetup =>
      'Set a local management password for first-time startup';

  @override
  String get lockSubtitleUnlock =>
      'Enter your local password to unlock the sync console';

  @override
  String get lockFieldSetupLabel => 'Local management password';

  @override
  String get lockFieldUnlockLabel => 'Local password';

  @override
  String get lockFieldConfirmLabel => 'Confirm local password';

  @override
  String get lockShowPasswordTooltip => 'Show password';

  @override
  String get lockHidePasswordTooltip => 'Hide password';

  @override
  String get lockSubmitSetup => 'Save Password & Enter';

  @override
  String get lockSubmitUnlock => 'Unlock Console';

  @override
  String get lockSecurityNote =>
      'The local password only protects management UI actions. It does not stop background LAN sync or encrypt files inside your sync folders.';

  @override
  String get lockValidationEmpty => 'Please enter an initial password';

  @override
  String get lockValidationMismatch => 'Passwords do not match';

  @override
  String get tabOverviewDevices => 'Overview';

  @override
  String get tabConflicts => 'Conflicts';

  @override
  String get tabHistory => 'History';

  @override
  String get tabRules => 'Rules';

  @override
  String get tabSettings => 'Settings';

  @override
  String get headerWorkbench => 'Workbench';

  @override
  String get tooltipCopyGroupId => 'Copy group ID';

  @override
  String snackbarGroupIdCopied(String groupId) {
    return 'Copied group ID: $groupId';
  }

  @override
  String get tooltipRefreshStatus => 'Refresh status';

  @override
  String get actionSyncAll => 'Sync All';

  @override
  String get tooltipLockUi => 'Lock UI';

  @override
  String get actionClose => 'Close';

  @override
  String get actionCancel => 'Cancel';

  @override
  String sidebarGroupsTitle(int count) {
    return 'Sync Groups ($count/5)';
  }

  @override
  String get sidebarEmptyHint =>
      'No sync groups yet.\nCreate a new group or join an existing one below.';

  @override
  String get statusRunning => 'Running';

  @override
  String get statusDisabled => 'Disabled';

  @override
  String get actionCreateGroup => 'New Sync Group';

  @override
  String get actionJoinGroup => 'Join Existing Group';

  @override
  String get dialogJoinGroupTitle => 'Join Existing Sync Group';

  @override
  String get dialogCreateGroupTitle => 'New Sync Group';

  @override
  String get dialogJoinGroupDesc =>
      'Enter the 8-character group ID shown on another device and pick a local root directory.';

  @override
  String get dialogCreateGroupDesc =>
      'Creating a group generates an 8-character group ID. Share it with another device and confirm pairwise trust to sync.';

  @override
  String get fieldGroupIdLabel => '8-character Group ID';

  @override
  String get fieldGroupIdHint => 'e.g. abcd1234';

  @override
  String get fieldGroupNameLabel => 'Group Name';

  @override
  String get fieldGroupNameHint => 'e.g. Course Project';

  @override
  String get fieldGroupRootLabel => 'Local Sync Root Path';

  @override
  String get fieldGroupRootHint => 'e.g. D:\\Sync\\Project';

  @override
  String get actionJoinGroupSubmit => 'Join Group';

  @override
  String get actionCreateGroupSubmit => 'Create Group';

  @override
  String get labelSyncRoot => 'Sync Root Directory';

  @override
  String get actionSyncNow => 'Sync Now';

  @override
  String get telemetryRunState => 'Status';

  @override
  String get telemetryListening => 'Listening';

  @override
  String get telemetryDisabled => 'Disabled';

  @override
  String get telemetrySyncPort => 'Sync Port';

  @override
  String get telemetryNotListening => 'Not listening';

  @override
  String get telemetryOpenConflicts => 'Open Conflicts';

  @override
  String telemetryConflictsCount(int count) {
    return '$count';
  }

  @override
  String get telemetryKnownDevices => 'Known LAN Peers';

  @override
  String telemetryDevicesCount(int count) {
    return '$count';
  }

  @override
  String get telemetryLastSync => 'Last Sync Counts';

  @override
  String telemetryLastSyncValue(
      int pulled, int deleted, int conflicts, int pendingPush) {
    return 'Pulled $pulled / Deleted $deleted / Conflicts $conflicts / Pending Push $pendingPush';
  }

  @override
  String get trustWarningBanner =>
      'Online LAN peers were discovered in this group, but none are trusted yet. Verify device IDs below and enable trust to sync.';

  @override
  String lastErrorBanner(String error) {
    return 'Last sync error: $error';
  }

  @override
  String get actionRename => 'Rename';

  @override
  String get actionChangeRoot => 'Change Root';

  @override
  String get actionDisableGroup => 'Disable Group';

  @override
  String get actionEnableGroup => 'Enable Group';

  @override
  String get actionDeleteGroup => 'Remove Group';

  @override
  String get dialogRenameTitle => 'Rename Sync Group';

  @override
  String get actionSaveName => 'Save Name';

  @override
  String get dialogChangeRootTitle => 'Change Sync Root Directory';

  @override
  String get fieldNewRootLabel => 'New Sync Root Path';

  @override
  String get actionConfirmChange => 'Confirm Change';

  @override
  String get dialogDeleteGroupTitle => 'Remove Sync Group';

  @override
  String dialogDeleteGroupContent(String name) {
    return 'This removes configuration, metadata, and device trust records for \"$name\". Files on disk will be kept.';
  }

  @override
  String get actionConfirmDelete => 'Confirm Removal';

  @override
  String get sectionPeerTrustTitle => 'LAN Peers & Pairwise Trust';

  @override
  String get sectionPeerTrustSubtitle =>
      'Both peers must trust each other before exchanging manifests and files';

  @override
  String get peersEmptyTitle => 'No LAN peers discovered in this group';

  @override
  String get peersEmptyEnabledHint =>
      'Make sure the other device joined the same 8-character group ID on the same LAN with UDP multicast allowed.';

  @override
  String get peersEmptyDisabledHint =>
      'This sync group is disabled. Enable it to resume LAN peer discovery.';

  @override
  String get colDeviceIdentity => 'Device & ID';

  @override
  String get colPresence => 'Presence';

  @override
  String get colLocalTrust => 'Local Trust';

  @override
  String get colRemoteTrustAndLink => 'Remote Trust & Link Status';

  @override
  String get presenceOnline => 'Online';

  @override
  String get presenceOffline => 'Offline';

  @override
  String get presenceUnchecked => 'Unchecked';

  @override
  String get presenceDisabled => 'Unchecked (disabled)';

  @override
  String get trustTrusted => 'Trusted';

  @override
  String get trustUntrusted => 'Untrusted';

  @override
  String localTrustLabel(String status) {
    return 'Local: $status';
  }

  @override
  String remoteTrustLabel(String status) {
    return 'Remote: $status';
  }

  @override
  String get remoteTrusted => 'Trusts this device';

  @override
  String get remoteUntrusted => 'Does not trust';

  @override
  String get remoteUnknown => 'Unknown';

  @override
  String get trustSummaryMutual => 'Mutual trust confirmed';

  @override
  String get trustSummaryLocalOnly =>
      'Trusted locally; waiting for peer confirmation';

  @override
  String get trustSummaryLocalUnknownRemote =>
      'Trusted locally; remote trust status unknown';

  @override
  String get trustSummaryRemoteOnly =>
      'Peer trusts this device; local trust is off';

  @override
  String get trustSummaryNeither => 'Not trusted locally; files will not sync';

  @override
  String get conflictsSelectGroupHint =>
      'Select or create a sync group to view conflicts.';

  @override
  String get conflictsEmptyTitle => 'No unresolved conflicts in this group';

  @override
  String get conflictsEmptyDesc =>
      'When two devices edit the same file concurrently, ItemSync keeps a conflict copy and lists it here for you to resolve.';

  @override
  String get conflictBadgeOpen => 'Open Conflict';

  @override
  String conflictDetectedAt(String time) {
    return 'Detected: $time';
  }

  @override
  String conflictLocalCopy(String path) {
    return 'Local conflict copy: $path';
  }

  @override
  String get actionKeepLocal => 'Keep Local';

  @override
  String get actionKeepRemote => 'Keep Remote';

  @override
  String get actionKeepBoth => 'Keep Both';

  @override
  String get historySelectGroupHint =>
      'Select or create a sync group to browse version history.';

  @override
  String get historyEmptyTitle => 'No indexed file versions yet';

  @override
  String get historyEmptyDesc =>
      'Go to Overview and run Sync Now to scan your sync root and populate the CAS version store.';

  @override
  String historyTrackedFiles(int count) {
    return 'Tracked Files ($count)';
  }

  @override
  String historySnapshotsHeader(String path) {
    return 'CAS Snapshots: $path';
  }

  @override
  String historySheetTitle(String path) {
    return 'Version History: $path';
  }

  @override
  String get historyNoSnapshots => 'No snapshots recorded for this file yet.';

  @override
  String get historyCurrentVersion => 'Current';

  @override
  String historyRecordedAt(String time) {
    return 'Recorded: $time';
  }

  @override
  String get actionRestoreVersion => 'Restore Version';

  @override
  String get rulesSelectGroupHint =>
      'Select or create a sync group to manage sync rules.';

  @override
  String rulesHeader(int count) {
    return 'Automatic Sync Rules ($count)';
  }

  @override
  String get rulesSubtitle =>
      'Trigger sync on debounced directory changes or on weekly alarm schedules.';

  @override
  String get actionAddRule => 'Add Rule';

  @override
  String get rulesEmptyHint =>
      'No automatic rules yet. Click Add Rule to enable directory watching or a scheduled alarm.';

  @override
  String get ruleDirectoryDesc => 'Auto-sync when directory contents change';

  @override
  String get ruleDirectoryKind => 'Directory Watch';

  @override
  String get ruleAlarmKind => 'Scheduled Alarm';

  @override
  String ruleAlarmDesc(String days, String time, String zone) {
    return 'Weekly on $days at $time ($zone)';
  }

  @override
  String get tooltipDeleteRule => 'Delete rule';

  @override
  String get dialogAddRuleTitle => 'Add Sync Rule';

  @override
  String get ruleSegmentDirectory => 'Directory Watch';

  @override
  String get ruleSegmentAlarm => 'Alarm Schedule';

  @override
  String get fieldAlarmTimeLabel => 'Trigger Time (HH:mm)';

  @override
  String get weekdayMon => 'Mon';

  @override
  String get weekdayTue => 'Tue';

  @override
  String get weekdayWed => 'Wed';

  @override
  String get weekdayThu => 'Thu';

  @override
  String get weekdayFri => 'Fri';

  @override
  String get weekdaySat => 'Sat';

  @override
  String get weekdaySun => 'Sun';

  @override
  String get settingsAppearanceTitle => 'Display Language';

  @override
  String get settingsLanguageLabel => 'Language';

  @override
  String get settingsLanguageDesc =>
      'Follows your OS locale by default, or switch anytime with immediate effect.';

  @override
  String get langSystem => 'System';

  @override
  String get langZh => '简体中文';

  @override
  String get langEn => 'English';

  @override
  String get settingsNodeIdentityTitle => 'Local Node Identity';

  @override
  String get settingsNodeName => 'Node Name';

  @override
  String get settingsNodeId => 'Node ID';

  @override
  String get settingsDeviceId => 'Device ID';

  @override
  String get settingsSyncPort => 'LAN Sync Port';

  @override
  String get settingsTlsFingerprint => 'TLS Fingerprint';

  @override
  String get tooltipCopyFingerprint => 'Copy fingerprint';

  @override
  String get snackbarFingerprintCopied => 'Copied TLS fingerprint';

  @override
  String get settingsStorageTitle => 'Storage & Web Demo Integration';

  @override
  String get settingsDataDir => 'Local Data Directory';

  @override
  String get actionOpenDir => 'Open Folder';

  @override
  String get settingsLocalHttp => 'Local Management HTTP';

  @override
  String get actionCopyAddress => 'Copy URL';

  @override
  String get snackbarHttpOriginCopied => 'Copied local management server URL';

  @override
  String get settingsLocalHttpDesc =>
      'Bound strictly to loopback 127.0.0.1 for live connection with the Vue 3 course demo UI.';

  @override
  String get emptyZeroGroupsTitle => 'No Sync Groups Configured';

  @override
  String get emptyZeroGroupsDesc =>
      'Each sync group maps to one local root directory and has an 8-character ID. Create a new group or join one from another device.';

  @override
  String get timeUnknown => 'Unknown time';

  @override
  String get startupFailedTitle => 'ItemSync Failed to Start';

  @override
  String get fbPasswordEmpty => 'Password cannot be empty';

  @override
  String get fbPasswordRequired => 'Please enter your local password';

  @override
  String get fbPasswordWrong => 'Incorrect password';

  @override
  String get fbPasswordSet => 'Local password saved and console unlocked';

  @override
  String fbGroupCreated(String id) {
    return 'Created sync group $id';
  }

  @override
  String fbGroupJoined(String id) {
    return 'Joined sync group $id';
  }

  @override
  String fbGroupRenamed(String name) {
    return 'Renamed group to $name';
  }

  @override
  String get fbGroupEnabled => 'Sync group enabled';

  @override
  String get fbGroupDisabled => 'Sync group disabled';

  @override
  String get fbGroupRootChanged => 'Updated sync root directory';

  @override
  String get fbGroupDeleted => 'Removed sync group (local files kept)';

  @override
  String fbDeviceTrusted(String id) {
    return 'Trusted device $id';
  }

  @override
  String fbDeviceUntrusted(String id) {
    return 'Revoked trust for device $id';
  }

  @override
  String get fbSyncLocalOnly =>
      'Local index refreshed (no trusted online peers right now)';

  @override
  String fbSyncCompleted(int pulled, int conflicts) {
    return 'Sync finished: pulled $pulled, conflicts $conflicts';
  }

  @override
  String fbSyncAllCompleted(int sessions, int pulled) {
    return 'Sync all finished: $sessions peer session(s), pulled $pulled';
  }

  @override
  String get fbConflictResolved => 'Conflict resolved';

  @override
  String get fbVersionRestored => 'Restored selected snapshot version';

  @override
  String get fbRuleAdded => 'Sync rule added';

  @override
  String get fbRuleDeleted => 'Sync rule removed';

  @override
  String get fbDataDirOpened => 'Opened data directory';

  @override
  String get fbDataDirUnsupported =>
      'Opening folders is not supported on this platform';
}
