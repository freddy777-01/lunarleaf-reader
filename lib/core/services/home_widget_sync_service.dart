import 'dart:convert';

import 'package:flutter/services.dart';

import '../../features/stats/models/reading_goal_config.dart';
import '../database/app_database.dart';
import '../database/repositories/book_repository.dart';
import '../models/book.dart';

class HomeWidgetRecentBook {
  const HomeWidgetRecentBook({
    required this.id,
    required this.title,
    required this.author,
    required this.format,
    required this.progressPercent,
  });

  final String id;
  final String title;
  final String author;
  final String format;
  final int progressPercent;

  Map<String, Object?> toJson() => {
        'id': id,
        'title': title,
        'author': author,
        'format': format,
        'progressPercent': progressPercent,
      };
}

class HomeWidgetSnapshot {
  const HomeWidgetSnapshot({
    required this.recentBooks,
    required this.currentStreakDays,
    required this.longestStreakDays,
    required this.todayMinutes,
    required this.dailyGoalMinutes,
    required this.totalBooksFinished,
    required this.updatedAtMillis,
  });

  final List<HomeWidgetRecentBook> recentBooks;
  final int currentStreakDays;
  final int longestStreakDays;
  final int todayMinutes;
  final int dailyGoalMinutes;
  final int totalBooksFinished;
  final int updatedAtMillis;

  double get dailyGoalProgress {
    if (dailyGoalMinutes <= 0) return 0.0;
    return (todayMinutes / dailyGoalMinutes).clamp(0.0, 1.0);
  }

  Map<String, Object?> toJson() => {
        'recentBooks': recentBooks.map((b) => b.toJson()).toList(),
        'currentStreakDays': currentStreakDays,
        'longestStreakDays': longestStreakDays,
        'todayMinutes': todayMinutes,
        'dailyGoalMinutes': dailyGoalMinutes,
        'dailyGoalProgressPercent': (dailyGoalProgress * 100).round(),
        'totalBooksFinished': totalBooksFinished,
        'updatedAtMillis': updatedAtMillis,
      };
}

/// Synchronizes Recent Books (strictly excluding hidden Private Shelf books)
/// and Daily Reading Streak statistics to Android `AppWidgetProvider`s and iOS
/// WidgetKit extensions via `com.lunarleaf/home_widgets`.
class HomeWidgetSyncService {
  static const String channelName = 'com.lunarleaf/home_widgets';
  static const MethodChannel _defaultChannel = MethodChannel(channelName);

  /// Builds a privacy-safe snapshot directly from SQLite.
  static Future<HomeWidgetSnapshot> buildSnapshot(
    AppDatabase db, {
    DateTime? now,
  }) async {
    final currentTime = now ?? DateTime.now();

    // Explicitly exclude hidden books so Private Shelf titles never appear on
    // the device home screen.
    final recent = await db.books.query(
      const BookQueryFilter(
        includeHidden: false,
        sortBy: BookSortBy.recent,
        ascending: false,
      ),
    );
    final topBooks = recent
        .take(3)
        .map(
          (b) => HomeWidgetRecentBook(
            id: b.id,
            title: b.title,
            author: b.author,
            format: b.fileFormat.name.toUpperCase(),
            progressPercent: (b.progress * 100).round().clamp(0, 100),
          ),
        )
        .toList();

    final goalMap = await db.settings.getJsonMap(ReadingGoalConfig.storageKey);
    final goal = goalMap != null
        ? ReadingGoalConfig.fromJson(goalMap)
        : const ReadingGoalConfig();

    final streaks = await db.stats.calculateStreaks(referenceDate: currentTime);
    final todayDate =
        '${currentTime.year.toString().padLeft(4, '0')}-'
        '${currentTime.month.toString().padLeft(2, '0')}-'
        '${currentTime.day.toString().padLeft(2, '0')}';
    final todaySummaries = await db.stats.getDailySummaries(
      startDate: todayDate,
      endDate: todayDate,
    );
    final todaySeconds = todaySummaries.fold<int>(
      0,
      (sum, item) => sum + item.totalSeconds,
    );
    final finishedBooks = await db.books.query(
      const BookQueryFilter(
        status: ReadingStatus.finished,
        includeHidden: false,
      ),
    );

    return HomeWidgetSnapshot(
      recentBooks: topBooks,
      currentStreakDays: streaks.currentStreakDays,
      longestStreakDays: streaks.longestStreakDays,
      todayMinutes: (todaySeconds / 60).round(),
      dailyGoalMinutes: goal.dailyGoalMinutes,
      totalBooksFinished: finishedBooks.length,
      updatedAtMillis: currentTime.millisecondsSinceEpoch,
    );
  }

  /// Pushes the latest snapshot to native Android/iOS home screen widgets.
  static Future<HomeWidgetSnapshot> syncFromDatabase(
    AppDatabase db, {
    MethodChannel? channel,
    DateTime? now,
  }) async {
    final snapshot = await buildSnapshot(db, now: now);
    final ch = channel ?? _defaultChannel;
    try {
      await ch.invokeMethod<void>('updateWidgets', {
        'payloadJson': jsonEncode(snapshot.toJson()),
        ...snapshot.toJson(),
      });
    } on MissingPluginException {
      // Safe no-op in widget tests or unsupported platforms.
    } on PlatformException {
      // Never interrupt reading flow if widget manager is unavailable.
    }
    return snapshot;
  }
}
