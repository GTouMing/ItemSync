import 'dart:convert';

import '../domain/models.dart';

/// 精简后的两类同步规则：目录变更与定时闹钟。
sealed class TriggerConfig {
  const TriggerConfig();
  TriggerType get triggerType;
  Map<String, Object?> toJson();

  String encode() => jsonEncode(toJson());

  static TriggerConfig decode(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('trigger config must be a json object');
    }
    final type = decoded['type'];
    return switch (type) {
      'directory' => const DirectoryTriggerConfig(),
      'alarm' => AlarmTriggerConfig.fromJson(decoded),
      _ => throw FormatException('unsupported trigger type: $type'),
    };
  }
}

final class DirectoryTriggerConfig extends TriggerConfig {
  const DirectoryTriggerConfig();

  @override
  TriggerType get triggerType => TriggerType.condition;

  @override
  Map<String, Object?> toJson() => {'type': 'directory'};

  @override
  bool operator ==(Object other) => other is DirectoryTriggerConfig;

  @override
  int get hashCode => runtimeType.hashCode;
}

final class AlarmTriggerConfig extends TriggerConfig {
  static const Set<String> validDays = {
    'MONDAY',
    'TUESDAY',
    'WEDNESDAY',
    'THURSDAY',
    'FRIDAY',
    'SATURDAY',
    'SUNDAY',
  };
  static final RegExp _timePattern = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');

  final Set<String> days;
  final String time;
  final String zone;

  AlarmTriggerConfig({
    required Set<String> days,
    required this.time,
    required this.zone,
  }) : days = Set.unmodifiable(days.map((d) => d.toUpperCase())) {
    if (this.days.isEmpty || !this.days.every(validDays.contains)) {
      throw ArgumentError('invalid alarm days: $days');
    }
    if (!_timePattern.hasMatch(time)) {
      throw ArgumentError('invalid alarm time (expected HH:mm): $time');
    }
    if (zone.trim().isEmpty) {
      throw ArgumentError('alarm zone must not be blank');
    }
  }

  factory AlarmTriggerConfig.fromJson(Map<String, dynamic> map) {
    final rawDays = map['days'];
    if (rawDays is! List || rawDays.isEmpty || rawDays.any((e) => e is! String)) {
      throw const FormatException('alarm trigger requires non-empty string days array');
    }
    final time = map['time'];
    final zone = map['zone'];
    if (time is! String || zone is! String) {
      throw const FormatException('alarm trigger requires time and zone strings');
    }
    return AlarmTriggerConfig(
      days: rawDays.cast<String>().toSet(),
      time: time,
      zone: zone,
    );
  }

  @override
  TriggerType get triggerType => TriggerType.alarm;

  @override
  Map<String, Object?> toJson() => {
        'type': 'alarm',
        'days': days.toList()..sort(),
        'time': time,
        'zone': zone,
      };

  @override
  bool operator ==(Object other) =>
      other is AlarmTriggerConfig &&
      other.time == time &&
      other.zone == zone &&
      other.days.length == days.length &&
      other.days.containsAll(days);

  @override
  int get hashCode => Object.hash(time, zone, Object.hashAllUnordered(days));
}
