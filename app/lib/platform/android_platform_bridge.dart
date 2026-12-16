import 'dart:io';

import 'package:flutter/services.dart';

/// 极薄原生平台桥接：仅负责 Android 前台保活服务与 Wi-Fi 组播锁。
abstract final class AndroidPlatformBridge {
  static const MethodChannel _channel = MethodChannel('github.gtouming.itemsync/platform');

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
}
