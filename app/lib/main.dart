import 'dart:io';

import 'package:flutter/material.dart';
import 'package:itemsync_core/itemsync_core.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'platform/android_platform_bridge.dart';
import 'state/app_controller.dart';
import 'ui/home_shell.dart';
import 'ui/lock_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final supportDir = await getApplicationSupportDirectory();
  final dataDir = Directory(p.join(supportDir.path, 'itemsync_v2'));
  final node = await ItemSyncNode.open(dataDir: dataDir);
  await node.start();

  final backend = LocalManagementBackend(node: node);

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

  final controller = AppController(
    backend: backend,
    managementHttpOrigin: managementOrigin,
  );

  runApp(ItemSyncApp(controller: controller));
}

final class ItemSyncApp extends StatelessWidget {
  final AppController controller;

  const ItemSyncApp({super.key, required this.controller});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'ItemSync',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1D4ED8)),
          useMaterial3: true,
        ),
        home: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => controller.unlocked
              ? HomeShell(controller: controller)
              : LockScreen(controller: controller),
        ),
      );
}
