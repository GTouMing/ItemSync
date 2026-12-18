import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Windows 原生一体化标题栏通道桥接（拖动、最小化、最大化/还原、关闭与最大化状态同步）。
abstract final class DesktopWindowBridge {
  static const MethodChannel _channel = MethodChannel('github.gtouming.itemsync/window');

  static final ValueNotifier<bool> isMaximized = ValueNotifier<bool>(false);
  static bool _initialized = false;

  static bool get isSupported => !kIsWeb && Platform.isWindows;

  static Future<void> initialize() async {
    if (!isSupported || _initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onMaximizedChanged' && call.arguments is bool) {
        isMaximized.value = call.arguments as bool;
      }
    });
    try {
      final zoomed = await _channel.invokeMethod<bool>('isMaximized');
      if (zoomed != null) isMaximized.value = zoomed;
    } on MissingPluginException {
      // 测试环境无原生宿主时静默忽略
    }
  }

  static Future<void> startDrag() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('startDrag');
    } on MissingPluginException {
      // 测试环境静默忽略
    }
  }

  static Future<void> minimize() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('minimize');
    } on MissingPluginException {
      // 测试环境静默忽略
    }
  }

  static Future<void> toggleMaximize() async {
    if (!isSupported) return;
    try {
      final next = await _channel.invokeMethod<bool>('toggleMaximize');
      if (next != null) isMaximized.value = next;
    } on MissingPluginException {
      // 测试环境静默忽略
    }
  }

  static Future<void> close() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('close');
    } on MissingPluginException {
      // 测试环境静默忽略
    }
  }
}
