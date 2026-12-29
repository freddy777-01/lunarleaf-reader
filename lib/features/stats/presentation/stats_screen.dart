import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/database/database.dart';
import '../../../core/models/models.dart';
import '../../library/presentation/widgets/book_cover_widget.dart';
import '../models/reading_goal_config.dart';

/// Reading Statistics, Goals & Insights Dashboard for LunarLeaf Reader.
class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key});

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  bool _loading = true;
  StatsChartPeriod _period = StatsChartPeriod.daily;
  ReadingGoalConfig _goal = const ReadingGoalConfig();

  OverallReadingTotals _totals = const OverallReadingTotals(
    totalSeconds: 0,
    totalPages: 0,
    totalWords: 0,
    sessionCount: 0,
  );
  ReadingStreakStats _streaks = const ReadingStreakStats(
    currentStreakDays: 0,
    longestStreakDays: 0,
    totalReadingDays: 0,
  );
  Map<String, DailyReadingSummary> _summariesByDate = const {};
  List<Book> _allBooks = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadStats());
  }

  Future<void> _loadStats() async {
    final db = AppDatabaseScope.maybeOf(context);
    if (db == null) {
      setState(() => _loading = false);
      return;
    }

    final savedGoal = await db.settings.getJsonMap(ReadingGoalConfig.storageKey);
    final goal = savedGoal != null
        ? ReadingGoalConfig.fromJson(savedGoal)
        : const ReadingGoalConfig();

    final totals = await db.stats.getOverallTotals();
    final streaks = await db.stats.calculateStreaks();
    final summaries = await db.stats.getDailySummaries();
    final books = await db.books.query(const BookQueryFilter());

    if (!mounted) return;
    setState(() {
      _goal = goal;
      _totals = totals;
      _streaks = streaks;
      _summariesByDate = {for (final s in summaries) s.sessionDate: s};
      _allBooks = books;
      _loading = false;
    });
  }

  Future<void> _saveGoal(ReadingGoalConfig next) async {
    setState(() => _goal = next);
    final db = AppDatabaseScope.maybeOf(context);
    await db?.settings.setJsonMap(ReadingGoalConfig.storageKey, next.toJson());
  }

  Future<void> _showGoalEditorDialog() async {
    final updated = await showDialog<ReadingGoalConfig>(
      context: context,
      builder: (_) => _ReadingGoalDialog(initial: _goal),
    );
    if (updated != null) {
      await _saveGoal(updated);
    }
  }

  List<({String label, int minutes, bool highlight})> _buildChartBars() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    switch (_period) {
      case StatsChartPeriod.daily:
        const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
        return [
          for (var i = 6; i >= 0; i--)
            () {
              final d = today.subtract(Duration(days: i));
              final key = ReadingSession.formatSessionDate(d);
              final secs = _summariesByDate[key]?.totalSeconds ?? 0;
              return (
                label: weekdays[d.weekday - 1],
                minutes: (secs / 60).round(),
                highlight: i == 0,
              );
            }(),
        ];
      case StatsChartPeriod.weekly:
        return [
          for (var w = 3; w >= 0; w--)
            () {
              var secs = 0;
              for (var d = 0; d < 7; d++) {
                final date = today.subtract(Duration(days: w * 7 + d));
                secs += _summariesByDate[ReadingSession.formatSessionDate(date)]
                        ?.totalSeconds ??
                    0;
              }
              return (
                label: w == 0 ? 'This Wk' : '${w}w ago',
                minutes: (secs / 60).round(),
                highlight: w == 0,
              );
            }(),
        ];
      case StatsChartPeriod.monthly:
        const months = [
          'Jan',
          'Feb',
          'Mar',
          'Apr',
          'May',
          'Jun',
          'Jul',
          'Aug',
          'Sep',
          'Oct',
          'Nov',
          'Dec',
        ];
        return [
          for (var m = 5; m >= 0; m--)
            () {
              final monthDate = DateTime(today.year, today.month - m, 1);
              final prefix =
                  '${monthDate.year.toString().padLeft(4, '0')}-${monthDate.month.toString().padLeft(2, '0')}';
              var secs = 0;
              _summariesByDate.forEach((dateStr, summary) {
                if (dateStr.startsWith(prefix)) secs += summary.totalSeconds;
              });
              return (
                label: months[monthDate.month - 1],
                minutes: (secs / 60).round(),
                highlight: m == 0,
              );
            }(),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final todayKey = ReadingSession.formatSessionDate(DateTime.now());
    final todaySummary = _summariesByDate[todayKey];
    final todayMinutes = ((todaySummary?.totalSeconds ?? 0) / 60).round();
    final todayPages = todaySummary?.totalPages ?? 0;
    final goalProgress = _goal.dailyGoalMinutes > 0
        ? (todayMinutes / _goal.dailyGoalMinutes).clamp(0.0, 1.0)
        : 0.0;
    final finishedCount =
        _allBooks.where((b) => b.readingStatus == ReadingStatus.finished).length;
    final topBooks = _allBooks
        .where((b) => b.totalReadingSeconds > 0)
        .toList()
      ..sort((a, b) => b.totalReadingSeconds.compareTo(a.totalReadingSeconds));

    final bars = _buildChartBars();

    return RefreshIndicator(
      onRefresh: _loadStats,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          // Daily Reading Goal Hero Card
          Card(
            key: const ValueKey('stats_daily_goal_card'),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  SizedBox(
                    width: 78,
                    height: 78,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        SizedBox(
                          width: 78,
                          height: 78,
                          child: CircularProgressIndicator(
                            value: goalProgress,
                            strokeWidth: 8,
                            strokeCap: StrokeCap.round,
                            backgroundColor:
                                theme.colorScheme.surfaceContainerHighest,
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${(goalProgress * 100).round()}%',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              'today',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Daily Reading Goal',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (goalProgress >= 1.0) ...[
                              const SizedBox(width: 6),
                              Icon(
                                Icons.verified_rounded,
                                size: 18,
                                color: theme.colorScheme.primary,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '$todayMinutes / ${_goal.dailyGoalMinutes} min · '
                          '$todayPages / ${_goal.dailyGoalPages} pages',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _goal.reminderEnabled
                              ? 'Daily reminder at ${_goal.formattedReminderTime}'
                              : 'Reminder off · Tap Edit to schedule',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton(
                    key: const ValueKey('edit_reading_goal_button'),
                    onPressed: _showGoalEditorDialog,
                    child: const Text('Edit'),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 14),

          // 4 KPI Cards
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.85,
            children: [
              _StatKpiCard(
                icon: Icons.local_fire_department_rounded,
                label: 'Current Streak',
                value: '${_streaks.currentStreakDays} days',
                subtitle: 'Best: ${_streaks.longestStreakDays} days',
              ),
              _StatKpiCard(
                icon: Icons.schedule_rounded,
                label: 'Total Time',
                value: _formatDuration(_totals.totalSeconds),
                subtitle: '${_totals.sessionCount} sessions',
              ),
              _StatKpiCard(
                icon: Icons.speed_rounded,
                label: 'Reading Speed',
                value: _totals.averageWordsPerMinute > 0
                    ? '${_totals.averageWordsPerMinute.round()} WPM'
                    : '—',
                subtitle: '${_totals.totalPages} pages read',
              ),
              _StatKpiCard(
                icon: Icons.emoji_events_outlined,
                label: 'Books Finished',
                value: '$finishedCount',
                subtitle: 'of ${_allBooks.length} in shelf',
              ),
            ],
          ),

          const SizedBox(height: 16),

          // Daily / Weekly / Monthly Bar Chart Card
          Card(
            key: const ValueKey('stats_bar_chart_card'),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      Text(
                        'Reading Activity',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      SegmentedButton<StatsChartPeriod>(
                        style: const ButtonStyle(
                          visualDensity: VisualDensity.compact,
                        ),
                        segments: [
                          for (final p in StatsChartPeriod.values)
                            ButtonSegment(value: p, label: Text(p.label)),
                        ],
                        selected: {_period},
                        onSelectionChanged: (set) =>
                            setState(() => _period = set.first),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  _ReadingBarChart(bars: bars),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // 12-Week GitHub-Style Calendar Heatmap
          Card(
            key: const ValueKey('stats_heatmap_card'),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Reading Calendar (12 Weeks)',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${_streaks.totalReadingDays} active days',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _ReadingCalendarHeatmap(
                    summariesByDate: _summariesByDate,
                    goalSeconds: _goal.dailyGoalMinutes * 60,
                  ),
                ],
              ),
            ),
          ),

          if (topBooks.isNotEmpty) ...[
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Time by Book',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    for (final book in topBooks.take(5))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          children: [
                            BookCoverWidget(
                              book: book,
                              width: 36,
                              height: 52,
                              borderRadius: 6,
                              showFormatBadge: false,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    book.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    '${_formatDuration(book.totalReadingSeconds)} · '
                                    '${(book.progress * 100).round()}% complete',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _formatDuration(int totalSeconds) {
    if (totalSeconds < 60) return '${totalSeconds}s';
    final mins = totalSeconds ~/ 60;
    if (mins < 60) return '${mins}m';
    final hrs = mins ~/ 60;
    final remMins = mins % 60;
    return remMins == 0 ? '${hrs}h' : '${hrs}h ${remMins}m';
  }
}

class _StatKpiCard extends StatelessWidget {
  const _StatKpiCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.subtitle,
  });

  final IconData icon;
  final String label;
  final String value;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(icon, size: 17, color: theme.colorScheme.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            Text(
              value,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReadingBarChart extends StatelessWidget {
  const _ReadingBarChart({required this.bars});

  final List<({String label, int minutes, bool highlight})> bars;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final maxMinutes = bars.fold<int>(10, (m, b) => math.max(m, b.minutes));

    return SizedBox(
      height: 146,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final bar in bars)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      bar.minutes > 0 ? '${bar.minutes}m' : '',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 10,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Expanded(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: FractionallySizedBox(
                          heightFactor:
                              (bar.minutes / maxMinutes).clamp(0.06, 1.0),
                          widthFactor: 0.62,
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(6),
                              color: bar.highlight
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.primary
                                      .withValues(alpha: bar.minutes > 0 ? 0.45 : 0.12),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      bar.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight:
                            bar.highlight ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ReadingCalendarHeatmap extends StatelessWidget {
  const _ReadingCalendarHeatmap({
    required this.summariesByDate,
    required this.goalSeconds,
  });

  final Map<String, DailyReadingSummary> summariesByDate;
  final int goalSeconds;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = goalSeconds > 0 ? goalSeconds : 1800;

    // 12 columns (weeks) x 7 rows (days) = 84 days ending today
    return LayoutBuilder(
      builder: (context, constraints) {
        const weeks = 12;
        const gap = 4.0;
        final cellSize =
            ((constraints.maxWidth - gap * (weeks - 1)) / weeks).clamp(10.0, 22.0);

        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (var col = 0; col < weeks; col++)
              Column(
                children: [
                  for (var row = 0; row < 7; row++)
                    () {
                      final daysAgo = (weeks - 1 - col) * 7 + (6 - row);
                      final date = today.subtract(Duration(days: daysAgo));
                      final key = ReadingSession.formatSessionDate(date);
                      final secs = summariesByDate[key]?.totalSeconds ?? 0;
                      final ratio = (secs / target).clamp(0.0, 1.0);
                      final color = secs <= 0
                          ? theme.colorScheme.surfaceContainerHighest
                              .withValues(alpha: 0.65)
                          : theme.colorScheme.primary
                              .withValues(alpha: 0.25 + ratio * 0.75);
                      return Padding(
                        padding: EdgeInsets.only(bottom: row < 6 ? gap : 0),
                        child: Tooltip(
                          message: '$key: ${(secs / 60).round()} min',
                          child: Container(
                            width: cellSize,
                            height: cellSize,
                            decoration: BoxDecoration(
                              color: color,
                              borderRadius: BorderRadius.circular(3.5),
                            ),
                          ),
                        ),
                      );
                    }(),
                ],
              ),
          ],
        );
      },
    );
  }
}

class _ReadingGoalDialog extends StatefulWidget {
  const _ReadingGoalDialog({required this.initial});
  final ReadingGoalConfig initial;

  @override
  State<_ReadingGoalDialog> createState() => _ReadingGoalDialogState();
}

class _ReadingGoalDialogState extends State<_ReadingGoalDialog> {
  late int _minutes;
  late int _pages;
  late bool _reminderEnabled;
  late int _hour;
  late int _minute;

  @override
  void initState() {
    super.initState();
    _minutes = widget.initial.dailyGoalMinutes;
    _pages = widget.initial.dailyGoalPages;
    _reminderEnabled = widget.initial.reminderEnabled;
    _hour = widget.initial.reminderHour;
    _minute = widget.initial.reminderMinute;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Daily Reading Goal'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Daily Time Goal: $_minutes min'),
          Slider(
            value: _minutes.toDouble().clamp(10, 120),
            min: 10,
            max: 120,
            divisions: 22,
            onChanged: (v) => setState(() => _minutes = v.round()),
          ),
          Text('Daily Pages Goal: $_pages pages'),
          Slider(
            value: _pages.toDouble().clamp(5, 100),
            min: 5,
            max: 100,
            divisions: 19,
            onChanged: (v) => setState(() => _pages = v.round()),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Daily Reminder'),
            subtitle: Text(
              '${_hour.toString().padLeft(2, '0')}:${_minute.toString().padLeft(2, '0')}',
            ),
            value: _reminderEnabled,
            onChanged: (v) => setState(() => _reminderEnabled = v),
          ),
          if (_reminderEnabled)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () async {
                  final picked = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay(hour: _hour, minute: _minute),
                  );
                  if (picked != null && mounted) {
                    setState(() {
                      _hour = picked.hour;
                      _minute = picked.minute;
                    });
                  }
                },
                icon: const Icon(Icons.notifications_active_outlined, size: 18),
                label: Text(
                  'Change Reminder Time (${_hour.toString().padLeft(2, '0')}:${_minute.toString().padLeft(2, '0')})',
                ),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('save_reading_goal_button'),
          onPressed: () => Navigator.of(context).pop(
            ReadingGoalConfig(
              dailyGoalMinutes: _minutes,
              dailyGoalPages: _pages,
              reminderEnabled: _reminderEnabled,
              reminderHour: _hour,
              reminderMinute: _minute,
            ),
          ),
          child: const Text('Save Goal'),
        ),
      ],
    );
  }
}
