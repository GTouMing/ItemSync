import 'dart:io';

import 'package:flutter/services.dart';

/// 极薄原生平台桥接：负责 Android 前台保活服务、Wi-Fi 组播锁与原生目录选择。
abstract final class AndroidPlatformBridge {
  static const MethodChannel _channel = MethodChannel('github.gtouming.itemsync/platform');

  static bool get isSupported => Platform.isAndroid;

  static Future<void> startForegroundSync() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('startForegroundSync');
    } on MissingPluginException {
      // 测试环境或非 Android 宿主静默跳过
    }
  }

  static Future<void> stopForegroundSync() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('stopForegroundSync');
    } on MissingPluginException {
      // 测试环境静默跳过
    }
  }

  /// 打开 Android 原生目录选择器（按需先引导授予所有文件访问权限）。
  /// 用户取消返回 null；权限未授或所选目录非物理路径时抛出 [PlatformException]。
  static Future<String?> pickDirectory({String? initialDirectory}) async {
    if (!Platform.isAndroid) return null;
    try {
      final picked = await _channel.invokeMethod<String>('pickDirectory');
      if (picked == null || picked.trim().isEmpty) return null;
      return picked.trim();
    } on MissingPluginException {
      return null;
    }
  }
}
