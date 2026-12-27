import 'dart:io';

import 'package:flutter/material.dart';
import 'package:itemsync_core/itemsync_core.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'l10n/generated/app_localizations.dart';
import 'platform/android_platform_bridge.dart';
import 'platform/desktop_window_bridge.dart';
import 'state/app_controller.dart';
import 'state/locale_preference.dart';
import 'ui/design_tokens.dart';
import 'ui/home_shell.dart';
import 'ui/lock_screen.dart';

Future<Directory> _resolveDataDir() async {
  final override = Platform.environment['ITEMSYNC_DATA_DIR']?.trim();
  if (override != null && override.isNotEmpty) {
    final dir = Directory(override);
    await dir.create(recursive: true);
    return dir;
  }

  final candidates = <Future<Directory> Function()>[
    () async {
      final support = await getApplicationSupportDirectory();
      return Directory(p.join(support.path, 'itemsync_v2'));
    },
    if (Platform.isWindows && (Platform.environment['LOCALAPPDATA']?.isNotEmpty ?? false))
      () async => Directory(p.join(Platform.environment['LOCALAPPDATA']!, 'ItemSync', 'itemsync_v2')),
    () async => Directory(p.join(Directory.current.path, '.itemsync_data')),
  ];

  Object? lastError;
  for (final candidate in candidates) {
    try {
      final dir = await candidate();
      await dir.create(recursive: true);
      return dir;
    } on FileSystemException catch (err) {
      lastError = err;
    }
  }
  throw lastError ?? const FileSystemException('Unable to create ItemSync data directory');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await DesktopWindowBridge.initialize();

  try {
    final dataDir = await _resolveDataDir();
    final node = await ItemSyncNode.open(dataDir: dataDir);
    await node.start();

    final Future<String?> Function({String? initialDirectory})? directoryPicker =
        DesktopWindowBridge.isSupported
            ? DesktopWindowBridge.pickDirectory
            : (AndroidPlatformBridge.isSupported ? AndroidPlatformBridge.pickDirectory : null);

    final backend = LocalManagementBackend(
      node: node,
      onPickDirectory: directoryPicker == null ? null : () => directoryPicker(),
    );

    // 桌面端启动本地回环 HTTP 管理服务，供标准 Vue 3 课程设计演示端直连联调
    ManagementHttpServer? httpServer;
    Uri? managementOrigin;
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      final webDist = Directory(p.join(Directory.current.path, '..', 'web', 'dist'));
      httpServer = ManagementHttpServer(
        backend: backend,
        staticAssetsDir: await webDist.exists() ? webDist : null,
      );
      managementOrigin = await httpServer.start();
    }

    if (Platform.isAndroid) {
      await AndroidPlatformBridge.startForegroundSync();
    }

    final localeStore = FileLocalePreferenceStore(File(p.join(dataDir.path, 'locale.txt')));
    final controller = AppController(
      backend: backend,
      managementHttpOrigin: managementOrigin,
      localeStore: localeStore,
      directoryPicker: directoryPicker,
    );

    runApp(ItemSyncApp(controller: controller));
  } catch (err, stack) {
    debugPrint('ItemSync startup failed: $err\n$stack');
    runApp(_StartupErrorApp(error: err.toString()));
  }
}

final class ItemSyncApp extends StatelessWidget {
  final AppController controller;

  const ItemSyncApp({super.key, required this.controller});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) => MaterialApp(
          onGenerateTitle: (ctx) => AppLocalizations.of(ctx)?.appTitle ?? 'ItemSync',
          debugShowCheckedModeBanner: false,
          theme: buildItemSyncTheme(),
          locale: controller.locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: controller.unlocked
              ? HomeShell(controller: controller)
              : LockScreen(controller: controller),
        ),
      );
}

final class _StartupErrorApp extends StatelessWidget {
  final String error;

  const _StartupErrorApp({required this.error});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'ItemSync',
        debugShowCheckedModeBanner: false,
        theme: buildItemSyncTheme(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (ctx) {
            final l10n = AppLocalizations.of(ctx);
            return Scaffold(
              body: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Card(
                    margin: const EdgeInsets.all(24),
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n?.startupFailedTitle ?? 'ItemSync Failed to Start',
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 12),
                          SelectableText(error),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
}
