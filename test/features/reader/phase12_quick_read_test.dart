import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:mobile_book_reader/core/database/database.dart';
import 'package:mobile_book_reader/core/services/external_file_open_service.dart';
import 'package:mobile_book_reader/core/theme/theme.dart';
import 'package:mobile_book_reader/features/files/presentation/my_files_screen.dart';
import 'package:mobile_book_reader/features/home/presentation/home_shell_screen.dart';
import 'package:mobile_book_reader/features/library/presentation/library_controller.dart';
import 'package:mobile_book_reader/features/privacy/services/privacy_lock_controller.dart';
import 'package:mobile_book_reader/features/reader/engines/parsed_document.dart';
import 'package:mobile_book_reader/features/reader/presentation/reflowable_reader_screen.dart';
import 'package:mobile_book_reader/features/reader/services/quick_read_service.dart';

void main() {
  sqfliteFfiInit();

  Future<AppDatabase> openTestDb() => AppDatabase.openInMemory(
        factory: databaseFactoryFfiNoIsolate,
      );

  test(
    'QuickReadService preference defaults to false and promoteToShelf imports file with current progress',
    () async {
      final db = await openTestDb();
      addTearDown(db.close);

      expect(await QuickReadService.getAutoImportExternal(db), isFalse);
      await QuickReadService.setAutoImportExternal(db, true);
      expect(await QuickReadService.getAutoImportExternal(db), isTrue);

      final tempDir = await Directory.systemTemp.createTemp('lunarleaf_qr_u_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final txtFile = File('${tempDir.path}/Quick_Notes.txt');
      await txtFile.writeAsString('Chapter 1\n\nQuick Read test body.');

      final ephemeral = QuickReadService.buildEphemeralBook(txtFile.path);
      expect(ephemeral.title, 'Quick Notes');
      expect(await db.books.count(includeHidden: true), 0);

      final promoted = await QuickReadService.promoteToShelf(
        db: db,
        ephemeralBook: ephemeral,
        coversDirectoryProvider: () async => Directory('${tempDir.path}/covers'),
        progress: 0.45,
        currentChapterIndex: 1,
        currentChapterTitle: 'Chapter 1',
        currentPage: 5,
        totalPages: 10,
      );

      expect(promoted, isNotNull);
      expect(await db.books.count(includeHidden: true), 1);
      expect(promoted!.progress, closeTo(0.45, 0.001));
      expect(promoted.currentPage, 5);
    },
  );

  Future<void> pumpRealIo(WidgetTester tester, {int rounds = 8}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 35)),
      );
    }
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets(
    'ReflowableReaderScreen Quick Read skips Shelf/Stats persistence and promotes cleanly on Add to Shelf',
    (tester) async {
      final db = await openTestDb();
      addTearDown(db.close);

      final tempDir = await tester.runAsync(
        () => Directory.systemTemp.createTemp('lunarleaf_qr_w_'),
      );
      addTearDown(() async {
        await tester.runAsync(() async {
          if (await tempDir!.exists()) await tempDir.delete(recursive: true);
        });
      });
      final txtFile = File('${tempDir!.path}/Quick_Notes.txt');
      await tester.runAsync(
        () => txtFile.writeAsString(
          'Chapter 1\n\nThis is a quick document opened without cluttering the bookshelf.',
        ),
      );

      final ephemeral = QuickReadService.buildEphemeralBook(txtFile.path);
      const doc = ParsedBookDocument(
        title: 'Quick Notes',
        chapters: [
          DocumentChapter(
            index: 0,
            title: 'Chapter 1',
            blocks: [
              DocumentBlock(
                type: DocumentBlockType.paragraph,
                runs: [
                  TextRun(
                    text:
                        'This is a quick document opened without cluttering the bookshelf.',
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
          child: MaterialApp(
            home: ReflowableReaderScreen(
              book: ephemeral,
              preloadedDocument: doc,
              isQuickRead: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Quick Read · Not on Shelf'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('quick_read_add_to_shelf_button')),
        findsOneWidget,
      );
      expect(await db.books.count(includeHidden: true), 0);
      expect(
        (await db.rawDatabase.query('reading_sessions')).isEmpty,
        isTrue,
      );

      // Tapping "Add to Shelf" promotes the document into SQLite in-place.
      await tester.tap(
        find.byKey(const ValueKey('quick_read_add_to_shelf_button')),
      );
      await pumpRealIo(tester);

      expect(await db.books.count(includeHidden: true), 1);
      expect(
        find.byKey(const ValueKey('quick_read_add_to_shelf_button')),
        findsNothing,
      );
      expect(find.text('Quick Read · Not on Shelf'), findsNothing);
    },
  );

  testWidgets(
    'OS Open-With uses Quick Read by default and respects the Settings auto-add toggle',
    (tester) async {
      final db = await openTestDb();
      addTearDown(db.close);

      final tempDir = await tester.runAsync(
        () => Directory.systemTemp.createTemp('lunarleaf_qr_ow_'),
      );
      addTearDown(() async {
        await tester.runAsync(() async {
          if (await tempDir!.exists()) await tempDir.delete(recursive: true);
        });
      });
      final fileA = File('${tempDir!.path}/Receipt_A.txt');
      final fileB = File('${tempDir.path}/Novel_B.txt');
      await tester.runAsync(() async {
        await fileA.writeAsString('One-off document A');
        await fileB.writeAsString('Novel B intended for Shelf');
      });

      final externalService = ExternalFileOpenService();
      addTearDown(externalService.dispose);
      final themeCtrl = ThemeController(settingsRepository: db.settings);
      final privacyCtrl = PrivacyLockController(settingsRepository: db.settings);
      addTearDown(themeCtrl.dispose);
      addTearDown(privacyCtrl.dispose);

      await tester.pumpWidget(
        AppDatabaseScope(
          database: db,
          child: ThemeControllerScope(
            controller: themeCtrl,
            child: PrivacyLockScope(
              controller: privacyCtrl,
              child: MaterialApp(
                home: HomeShellScreen(externalFileService: externalService),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default OFF -> OS Open-With launches Quick Read without adding to Shelf.
      externalService.emitForTesting(OpenBookFileRequest(fileA.path));
      await pumpRealIo(tester, rounds: 10);

      expect(find.byType(ReflowableReaderScreen), findsOneWidget);
      expect(
        find.byKey(const ValueKey('quick_read_add_to_shelf_button')),
        findsOneWidget,
      );
      expect(await db.books.count(includeHidden: true), 0);

      // Go back to HomeShell.
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();

      // Enable "Auto-add external files to Shelf" in Settings.
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();

      final toggle = find.byKey(
        const ValueKey('settings_auto_import_external_switch'),
      );
      await tester.scrollUntilVisible(
        toggle,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(await QuickReadService.getAutoImportExternal(db), isTrue);

      // Now OS Open-With auto-imports fileB into the Shelf.
      externalService.emitForTesting(OpenBookFileRequest(fileB.path));
      await pumpRealIo(tester, rounds: 12);

      expect(find.byType(ReflowableReaderScreen), findsOneWidget);
      expect(
        find.byKey(const ValueKey('quick_read_add_to_shelf_button')),
        findsNothing,
      );
      expect(await db.books.count(includeHidden: true), 1);
    },
  );

  testWidgets(
    'Tapping an unimported file in My Files opens it directly in Quick Read without importing',
    (tester) async {
      final db = await openTestDb();
      addTearDown(db.close);

      final tempDir = await tester.runAsync(
        () => Directory.systemTemp.createTemp('lunarleaf_qr_mf_'),
      );
      addTearDown(() async {
        await tester.runAsync(() async {
          if (await tempDir!.exists()) await tempDir.delete(recursive: true);
        });
      });
      final memoFile = File('${tempDir!.path}/Meeting_Memo.txt');
      await tester.runAsync(
        () => memoFile.writeAsString('Agenda item 1: ship Quick Read mode.'),
      );

      final libCtrl = LibraryController(db);
      await libCtrl.initialize();

      await tester.pumpWidget(
        AppDatabaseScope(
          database: db,
          child: MaterialApp(
            home: Scaffold(
              body: MyFilesScreen(
                libraryController: libCtrl,
                initialDirectory: tempDir,
              ),
            ),
          ),
        ),
      );
      await pumpRealIo(tester);

      expect(find.text('Meeting_Memo.txt'), findsOneWidget);
      expect(find.textContaining('Tap for Quick Read'), findsOneWidget);

      await tester.tap(find.text('Meeting_Memo.txt'));
      await pumpRealIo(tester, rounds: 10);

      expect(find.byType(ReflowableReaderScreen), findsOneWidget);
      expect(
        find.byKey(const ValueKey('quick_read_add_to_shelf_button')),
        findsOneWidget,
      );
      expect(await db.books.count(includeHidden: true), 0);
    },
  );
}
