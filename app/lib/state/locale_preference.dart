import 'dart:io';

import 'package:flutter/material.dart';

/// 应用显示语言偏好：支持跟随系统、简体中文与 English。
enum AppLanguage {
  system,
  zh,
  en;

  Locale? get locale => switch (this) {
        AppLanguage.system => null,
        AppLanguage.zh => const Locale('zh'),
        AppLanguage.en => const Locale('en'),
      };

  static AppLanguage fromKey(String? raw) => switch (raw?.trim().toLowerCase()) {
        'zh' => AppLanguage.zh,
        'en' => AppLanguage.en,
        _ => AppLanguage.system,
      };
}

/// 语言偏好持久化端口（桌面/移动端用本地文件，测试用内存实现）。
abstract interface class LocalePreferenceStore {
  AppLanguage load();
  Future<void> save(AppLanguage language);
}

final class MemoryLocalePreferenceStore implements LocalePreferenceStore {
  AppLanguage _value;

  MemoryLocalePreferenceStore([this._value = AppLanguage.system]);

  @override
  AppLanguage load() => _value;

  @override
  Future<void> save(AppLanguage language) async {
    _value = language;
  }
}

final class FileLocalePreferenceStore implements LocalePreferenceStore {
  final File _file;

  const FileLocalePreferenceStore(this._file);

  @override
  AppLanguage load() {
    try {
      if (!_file.existsSync()) return AppLanguage.system;
      return AppLanguage.fromKey(_file.readAsStringSync());
    } on FileSystemException {
      return AppLanguage.system;
    }
  }

  @override
  Future<void> save(AppLanguage language) async {
    try {
      await _file.parent.create(recursive: true);
      await _file.writeAsString(language.name, flush: true);
    } on FileSystemException {
      // 磁盘暂不可写时保持本次运行生效，不阻塞界面切换
    }
  }
}
