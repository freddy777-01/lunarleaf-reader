enum StatsChartPeriod {
  daily('7 Days'),
  weekly('4 Weeks'),
  monthly('6 Months');

  const StatsChartPeriod(this.label);
  final String label;
}

/// Persisted daily reading goal and reminder schedule.
class ReadingGoalConfig {
  const ReadingGoalConfig({
    this.dailyGoalMinutes = 30,
    this.dailyGoalPages = 25,
    this.reminderEnabled = false,
    this.reminderHour = 20,
    this.reminderMinute = 30,
  });

  static const String storageKey = 'reading_goal_config_v1';

  final int dailyGoalMinutes;
  final int dailyGoalPages;
  final bool reminderEnabled;
  final int reminderHour;
  final int reminderMinute;

  String get formattedReminderTime =>
      '${reminderHour.toString().padLeft(2, '0')}:${reminderMinute.toString().padLeft(2, '0')}';

  ReadingGoalConfig copyWith({
    int? dailyGoalMinutes,
    int? dailyGoalPages,
    bool? reminderEnabled,
    int? reminderHour,
    int? reminderMinute,
  }) =>
      ReadingGoalConfig(
        dailyGoalMinutes: dailyGoalMinutes ?? this.dailyGoalMinutes,
        dailyGoalPages: dailyGoalPages ?? this.dailyGoalPages,
        reminderEnabled: reminderEnabled ?? this.reminderEnabled,
        reminderHour: reminderHour ?? this.reminderHour,
        reminderMinute: reminderMinute ?? this.reminderMinute,
      );

  Map<String, Object?> toJson() => {
        'dailyGoalMinutes': dailyGoalMinutes,
        'dailyGoalPages': dailyGoalPages,
        'reminderEnabled': reminderEnabled,
        'reminderHour': reminderHour,
        'reminderMinute': reminderMinute,
      };

  factory ReadingGoalConfig.fromJson(Map<String, Object?> json) =>
      ReadingGoalConfig(
        dailyGoalMinutes: (json['dailyGoalMinutes'] as int?) ?? 30,
        dailyGoalPages: (json['dailyGoalPages'] as int?) ?? 25,
        reminderEnabled: (json['reminderEnabled'] as bool?) ?? false,
        reminderHour: (json['reminderHour'] as int?) ?? 20,
        reminderMinute: (json['reminderMinute'] as int?) ?? 30,
      );
}
