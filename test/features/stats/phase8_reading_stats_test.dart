import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_book_reader/core/database/database.dart';
import 'package:mobile_book_reader/core/models/models.dart';
import 'package:mobile_book_reader/features/library/presentation/book_detail_screen.dart';
import 'package:mobile_book_reader/features/library/presentation/library_controller.dart';
import 'package:mobile_book_reader/features/stats/models/reading_goal_config.dart';
import 'package:mobile_book_reader/features/stats/presentation/stats_screen.dart';
import 'package:mobile_book_reader/features/stats/services/reading_session_tracker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  group('ReadingGoalConfig', () {
    test('serializes and restores cleanly from JSON', () {
      const config = ReadingGoalConfig(
        dailyGoalMinutes: 45,
        dailyGoalPages: 30,
        reminderEnabled: true,
        reminderHour: 21,
        reminderMinute: 15,
      );
      final restored = ReadingGoalConfig.fromJson(config.toJson());
      expect(restored.dailyGoalMinutes, 45);
      expect(restored.dailyGoalPages, 30);
      expect(restored.reminderEnabled, isTrue);
      expect(restored.formattedReminderTime, '21:15');
    });
  });

  group('ReadingSessionTracker', () {
    test('tracks active reading duration, excludes idle gaps, computes WPM, and persists to SQLite', () async {
      final db = await AppDatabase.openInMemory(factory: databaseFactoryFfi);
      addTearDown(db.close);

      final now = DateTime(2026, 12, 26, 10, 0, 0);
      await db.books.upsert(
        Book(
          id: 'book-track-1',
          title: 'Dune',
          author: 'Frank Herbert',
          filePath: '/tmp/dune.epub',
          fileName: 'dune.epub',
          fileFormat: BookFormat.epub,
          fileSizeBytes: 512000,
          addedAt: now,
          updatedAt: now,
        ),
      );

      var clockNow = now;
      final tracker = ReadingSessionTracker(
        bookId: 'book-track-1',
        idleThreshold: const Duration(minutes: 2),
        clock: () => clockNow,
      );

      // Active 60s -> turn page (250 words)
      clockNow = clockNow.add(const Duration(seconds: 60));
      tracker.recordPageTurn(wordsOnPage: 250);
      expect(tracker.activeDurationSeconds, 60);
      expect(tracker.pagesRead, 1);
      expect(tracker.wordsRead, 250);
      expect(tracker.liveWordsPerMinute, closeTo(250.0, 0.5));

      // Idle 10 minutes -> must NOT be counted
      clockNow = clockNow.add(const Duration(minutes: 10));
      tracker.recordActivity();
      expect(tracker.activeDurationSeconds, 60);

      // Active another 60s -> turn page (250 words)
      clockNow = clockNow.add(const Duration(seconds: 60));
      tracker.recordPageTurn(wordsOnPage: 250);
      expect(tracker.activeDurationSeconds, 120);
      expect(tracker.pagesRead, 2);
      expect(tracker.wordsRead, 500);

      final saved = await tracker.flushToDatabase(db);
      expect(saved, isNotNull);
      expect(saved!.durationSeconds, 120);
      expect(saved.pagesRead, 2);
      expect(saved.wordsRead, 500);

      // Counters reset after flush to avoid double counting
      expect(tracker.pagesRead, 0);
      expect(tracker.wordsRead, 0);

      final updatedBook = await db.books.findById('book-track-1');
      expect(updatedBook!.totalReadingSeconds, 120);
      final sessions = await db.stats.getSessionsForBook('book-track-1');
      expect(sessions, hasLength(1));
    });
  });

  group('Phase 8 Widgets: StatsScreen & Per-Book Statistics', () {
    testWidgets('StatsScreen displays KPIs, switches Daily/Weekly/Monthly chart, renders heatmap, and saves daily goal', (tester) async {
      final db = await AppDatabase.openInMemory(
        factory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(db.close);

      final today = DateTime.now();
      final yesterday = today.subtract(const Duration(days: 1));
      await db.books.upsert(
        Book(
          id: 'book-stats-1',
          title: 'The Left Hand of Darkness',
          author: 'Ursula K. Le Guin',
          filePath: '/tmp/lhod.epub',
          fileName: 'lhod.epub',
          fileFormat: BookFormat.epub,
          fileSizeBytes: 240000,
          readingStatus: ReadingStatus.finished,
          progress: 1.0,
          finishedAt: today,
          addedAt: yesterday,
          updatedAt: today,
        ),
      );

      await db.stats.recordSession(
        ReadingSession(
          id: 'rs-yesterday',
          bookId: 'book-stats-1',
          startedAt: yesterday.subtract(const Duration(minutes: 20)),
          endedAt: yesterday,
          durationSeconds: 1200,
          pagesRead: 18,
          wordsRead: 4500,
          sessionDate: ReadingSession.formatSessionDate(yesterday),
        ),
      );
      await db.stats.recordSession(
        ReadingSession(
          id: 'rs-today',
          bookId: 'book-stats-1',
          startedAt: today.subtract(const Duration(minutes: 15)),
          endedAt: today,
          durationSeconds: 900,
          pagesRead: 12,
          wordsRead: 3600,
          sessionDate: ReadingSession.formatSessionDate(today),
        ),
      );

      await tester.pumpWidget(
        AppDatabaseScope(
          database: db,
          child: const MaterialApp(home: Scaffold(body: StatsScreen())),
        ),
      );
      await tester.pumpAndSettle();

      // Daily Goal card + KPIs
      expect(find.byKey(const ValueKey('stats_daily_goal_card')), findsOneWidget);
      expect(find.text('Daily Reading Goal'), findsOneWidget);
      expect(find.text('2 days'), findsOneWidget); // 2-day streak
      expect(find.text('35m'), findsOneWidget); // 20m + 15m
      expect(find.text('231 WPM'), findsOneWidget); // 8100 words / 35 min
      expect(find.text('1'), findsOneWidget); // 1 finished book

      // Switch chart periods: 4 Weeks -> 6 Months
      await tester.scrollUntilVisible(
        find.text('4 Weeks'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('4 Weeks'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('stats_bar_chart_card')), findsOneWidget);
      await tester.tap(find.text('4 Weeks'));
      await tester.pumpAndSettle();
      expect(find.text('This Wk'), findsOneWidget);

      await tester.tap(find.text('6 Months'));
      await tester.pumpAndSettle();

      // Heatmap card & Time by Book card
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('stats_heatmap_card')),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Reading Calendar (12 Weeks)'), findsOneWidget);
      expect(find.text('2 active days'), findsOneWidget);

      // Scroll back up to edit Daily Goal and persist to SQLite
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('edit_reading_goal_button')),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const ValueKey('edit_reading_goal_button')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Daily Reminder'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('save_reading_goal_button')));
      await tester.pumpAndSettle();

      final storedGoal =
          await db.settings.getJsonMap(ReadingGoalConfig.storageKey);
      expect(storedGoal, isNotNull);
      expect(ReadingGoalConfig.fromJson(storedGoal!).reminderEnabled, isTrue);
    });

    testWidgets('BookDetailScreen shows Per-Book Reading Statistics and dynamic time remaining', (tester) async {
      final db = await AppDatabase.openInMemory(
        factory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(db.close);

      final now = DateTime.now();
      final book = Book(
        id: 'book-detail-stat',
        title: 'Hyperion',
        author: 'Dan Simmons',
        filePath: '/tmp/hyperion.epub',
        fileName: 'hyperion.epub',
        fileFormat: BookFormat.epub,
        fileSizeBytes: 420000,
        readingStatus: ReadingStatus.reading,
        progress: 0.5,
        addedAt: now,
        updatedAt: now,
      );
      await db.books.upsert(book);
      await db.stats.recordSession(
        ReadingSession(
          id: 'rs-hyp-1',
          bookId: book.id,
          startedAt: now.subtract(const Duration(minutes: 30)),
          endedAt: now,
          durationSeconds: 1800,
          pagesRead: 25,
          wordsRead: 6000,
          sessionDate: ReadingSession.formatSessionDate(now),
        ),
      );

      final controller = LibraryController(db);
      await controller.initialize();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        AppDatabaseScope(
          database: db,
          child: MaterialApp(
            home: BookDetailScreen(book: book, controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('book_detail_stats_card')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Reading Statistics'), findsOneWidget);
      expect(find.text('30m'), findsOneWidget); // Time invested
      expect(find.text('200 WPM'), findsOneWidget); // 6000 / 30 min
      expect(find.text('1 (25 pg)'), findsOneWidget); // Sessions & pages
      expect(find.text('~30m'), findsOneWidget); // 50% done in 30m -> ~30m left
    });
  });
}
