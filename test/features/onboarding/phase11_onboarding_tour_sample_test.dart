import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:mobile_book_reader/app/app.dart';
import 'package:mobile_book_reader/core/database/database.dart';
import 'package:mobile_book_reader/core/models/models.dart';
import 'package:mobile_book_reader/features/onboarding/presentation/app_tour_screen.dart';
import 'package:mobile_book_reader/features/onboarding/services/onboarding_service.dart';
import 'package:mobile_book_reader/features/onboarding/services/starter_sample_book_service.dart';
import 'package:mobile_book_reader/features/reader/engines/epub_engine.dart';
import 'package:mobile_book_reader/features/reader/engines/parsed_document.dart';
import 'package:mobile_book_reader/features/reader/models/reader_settings.dart';
import 'package:mobile_book_reader/features/reader/presentation/reflowable_reader_screen.dart';

void main() {
  sqfliteFfiInit();

  Future<AppDatabase> openTestDb() => AppDatabase.openInMemory(
        factory: databaseFactoryFfiNoIsolate,
      );

  test(
    'StarterSampleBookService builds and seeds a valid 3-chapter EPUB once on first launch',
    () async {
      final db = await openTestDb();
      final tempRoot = await Directory.systemTemp.createTemp('lunarleaf_p11_');
      try {
        final booksDir = Directory('${tempRoot.path}/books');
        final coversDir = Directory('${tempRoot.path}/covers');

        final seeded = await StarterSampleBookService.seedIfFirstLaunch(
          database: db,
          booksDirectoryProvider: () async => booksDir,
          coversDirectoryProvider: () async => coversDir,
        );

        expect(seeded, isNotNull);
        expect(seeded!.fileFormat, BookFormat.epub);
        expect(await File(seeded.filePath).exists(), isTrue);
        expect(seeded.coverPath, isNotNull);
        expect(await File(seeded.coverPath!).exists(), isTrue);
        expect(await OnboardingService(db).hasSeededSampleBook(), isTrue);

        // Parse the generated EPUB with the real EpubEngine.
        final parsed = await EpubEngine.parseFile(seeded.filePath);
        expect(parsed.chapters.length, 3);
        expect(parsed.chapters.first.title, contains('Welcome to LunarLeaf'));
        expect(parsed.toc.length, greaterThanOrEqualTo(3));
        expect(parsed.images.isNotEmpty, isTrue);
        expect(
          parsed.chapters.any((ch) => ch.footnotes.isNotEmpty),
          isTrue,
        );

        // Second launch must not duplicate or re-seed.
        final secondAttempt = await StarterSampleBookService.seedIfFirstLaunch(
          database: db,
          booksDirectoryProvider: () async => booksDir,
          coversDirectoryProvider: () async => coversDir,
        );
        expect(secondAttempt, isNull);
        expect(await db.books.count(includeHidden: true), 1);
      } finally {
        await db.close();
        if (await tempRoot.exists()) {
          await tempRoot.delete(recursive: true);
        }
      }
    },
  );

  testWidgets(
    'First-launch App Tour opens automatically, can be skipped, and can be replayed from Settings',
    (tester) async {
      final db = await openTestDb();
      addTearDown(db.close);

      await tester.pumpWidget(
        MobileBookReaderApp(
          database: db,
          enableFirstLaunchOnboarding: true,
        ),
      );
      await tester.pumpAndSettle();

      // First launch automatically displays the interactive App Tour.
      expect(find.byKey(const ValueKey('app_tour_screen')), findsOneWidget);
      expect(find.text('Skip'), findsOneWidget);

      // Users can skip the tour immediately on step 1.
      await tester.tap(find.byKey(const ValueKey('app_tour_skip_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('app_tour_screen')), findsNothing);
      expect(await OnboardingService(db).hasSeenAppTour(), isTrue);

      // Open Settings tab and verify users can replay the App Tour anytime.
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();

      final replayTile = find.byKey(const ValueKey('settings_replay_tour_tile'));
      await tester.scrollUntilVisible(
        replayTile,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(replayTile, findsOneWidget);

      await tester.tap(replayTile);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('app_tour_screen')), findsOneWidget);
      expect(find.text('Close'), findsOneWidget);

      // Step forward and backward through slides, then close.
      await tester.tap(find.byKey(const ValueKey('app_tour_next_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('app_tour_back_button')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('app_tour_back_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('app_tour_back_button')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('app_tour_skip_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('app_tour_screen')), findsNothing);
      expect(find.byType(AppTourScreen), findsNothing);
    },
  );

  testWidgets(
    'First-open Reader Tap-Zone & Gesture Overlay auto-shows once, dismisses with Got it, and re-opens from Controls',
    (tester) async {
      final db = await openTestDb();
      addTearDown(db.close);

      final now = DateTime(2026, 1, 1);
      final book = Book(
        id: 'p11_book_1',
        title: 'Starter Guide',
        author: 'LunarLeaf Press',
        filePath: '/virtual/starter.epub',
        fileName: 'starter.epub',
        fileFormat: BookFormat.epub,
        addedAt: now,
        updatedAt: now,
      );
      await db.books.upsert(book);

      const doc = ParsedBookDocument(
        title: 'Starter Guide',
        author: 'LunarLeaf Press',
        chapters: [
          DocumentChapter(
            index: 0,
            title: 'Chapter 1',
            blocks: [
              DocumentBlock(
                type: DocumentBlockType.heading1,
                runs: [TextRun(text: 'Chapter 1')],
              ),
              DocumentBlock(
                type: DocumentBlockType.paragraph,
                runs: [
                  TextRun(
                    text:
                        'Welcome to LunarLeaf Reader. Tap the center to toggle controls or slide along the edges to dim.',
                  ),
                ],
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        AppDatabaseScope(
          database: db,
          child: OnboardingScope(
            autoTriggerFirstLaunch: true,
            child: MaterialApp(
              home: ReflowableReaderScreen(
                book: book,
                preloadedDocument: doc,
                initialSettings: const ReaderSettings(
                  scrollMode: ReaderScrollMode.paginated,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap-zone overlay automatically appears on first book open.
      expect(
        find.byKey(const ValueKey('reader_tap_zone_guide_overlay')),
        findsOneWidget,
      );
      expect(find.text('Reader Tap Zones & Gestures'), findsOneWidget);

      // Dismissing with "Got it" hides the overlay and persists seen state.
      await tester.tap(find.byKey(const ValueKey('reader_guide_got_it_button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('reader_tap_zone_guide_overlay')),
        findsNothing,
      );
      expect(await OnboardingService(db).hasSeenReaderGuide(), isTrue);

      // Re-open the overlay anytime from Reader Controls.
      await tester.tap(find.byKey(const ValueKey('reader_controls_button')));
      await tester.pumpAndSettle();

      final reopenBtn = find.byKey(
        const ValueKey('controls_show_gesture_guide_button'),
      );
      expect(reopenBtn, findsOneWidget);
      await tester.tap(reopenBtn);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('reader_tap_zone_guide_overlay')),
        findsOneWidget,
      );

      // Skip button also dismisses cleanly.
      await tester.tap(find.byKey(const ValueKey('reader_guide_skip_button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('reader_tap_zone_guide_overlay')),
        findsNothing,
      );
    },
  );
}
