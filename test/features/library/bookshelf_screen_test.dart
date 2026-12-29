import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:mobile_book_reader/app/app.dart';
import 'package:mobile_book_reader/core/database/database.dart';
import 'package:mobile_book_reader/core/models/models.dart';
import 'package:mobile_book_reader/core/utils/html_text_formatter.dart';
import 'package:mobile_book_reader/features/files/presentation/my_files_screen.dart';
import 'package:mobile_book_reader/features/library/presentation/library_controller.dart';

void main() {
  sqfliteFfiInit();

  late AppDatabase db;

  setUp(() async {
    db = await AppDatabase.openInMemory(factory: databaseFactoryFfiNoIsolate);
  });

  tearDown(() async {
    await db.close();
  });

  Book makeBook({
    required String id,
    required String title,
    String author = 'Author',
    double progress = 0.0,
    ReadingStatus status = ReadingStatus.unread,
    DateTime? lastReadAt,
  }) {
    final now = DateTime(2026, 12, 26, 9, 0);
    return Book(
      id: id,
      title: title,
      author: author,
      filePath: '/books/$id.epub',
      fileName: '$id.epub',
      fileFormat: BookFormat.epub,
      fileSizeBytes: 2048,
      progress: progress,
      readingStatus: status,
      currentChapterTitle: progress > 0 ? 'Chapter 4' : null,
      lastReadAt: lastReadAt,
      addedAt: now,
      updatedAt: now,
    );
  }

  testWidgets(
    'Bookshelf displays Continue Reading banner, searches, switches layouts, edits metadata, and enters batch select',
    (WidgetTester tester) async {
      await db.books.upsert(
        makeBook(
          id: 'b1',
          title: 'Dune',
          author: 'Frank Herbert',
          progress: 0.45,
          status: ReadingStatus.reading,
          lastReadAt: DateTime(2026, 12, 26, 8, 45),
        ),
      );
      await db.books.upsert(
        makeBook(
          id: 'b2',
          title: 'Foundation',
          author: 'Isaac Asimov',
        ),
      );

      await tester.pumpWidget(MobileBookReaderApp(database: db));
      await tester.pumpAndSettle();

      // Continue Reading banner appears for Dune.
      expect(find.byKey(const ValueKey('continue_reading_banner')), findsOneWidget);
      expect(find.text('Dune'), findsWidgets);
      expect(find.text('Foundation'), findsWidgets);

      // Instant search filters down to Foundation.
      await tester.enterText(
        find.byKey(const ValueKey('library_search_field')),
        'Asimov',
      );
      await tester.pumpAndSettle();
      expect(find.text('Foundation'), findsWidgets);
      expect(find.text('Dune'), findsNothing);

      // Clear search.
      await tester.enterText(
        find.byKey(const ValueKey('library_search_field')),
        '',
      );
      await tester.pumpAndSettle();

      // Switch layout to Studio Shelf and verify Floating Ledge option is present.
      await tester.tap(find.byKey(const ValueKey('library_layout_button')));
      await tester.pumpAndSettle();
      expect(find.text('Studio Shelf'), findsOneWidget);
      expect(find.text('Floating Ledge'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('shelf_style_floating')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('shelf_top_cap_floatingGlow')), findsOneWidget);
      expect(find.byKey(const ValueKey('shelf_row_floatingGlow_0')), findsOneWidget);
      expect(find.byKey(const ValueKey('shelf_bookend_0')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('library_layout_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('shelf_style_wood')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('shelf_top_cap_studioTimber')), findsOneWidget);
      expect(find.byKey(const ValueKey('shelf_row_studioTimber_0')), findsOneWidget);
      expect(find.byKey(const ValueKey('shelf_bookend_0')), findsOneWidget);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -240));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('shelf_bottom_footer_studioTimber')), findsOneWidget);
      expect(find.text('2 books on shelf'), findsOneWidget);
      expect(find.text('Foundation'), findsWidgets);

      // Open Book Details for Foundation and edit its title.
      await tester.tap(find.text('Foundation').first);
      await tester.pumpAndSettle();
      expect(find.text('Book Details'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('open_metadata_editor_button')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('edit_book_title')),
        'Foundation (Edited)',
      );
      await tester.ensureVisible(find.byKey(const ValueKey('save_metadata_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('save_metadata_button')));
      await tester.pumpAndSettle();

      expect(find.text('Foundation (Edited)'), findsWidgets);
      expect((await db.books.findById('b2'))?.title, 'Foundation (Edited)');

      // Return to Shelf and enter batch multi-select via long press.
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.longPress(find.text('Foundation (Edited)').first);
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
    },
  );

  testWidgets('MyFilesScreen lists local e-books in directory', (
    WidgetTester tester,
  ) async {
    final tempDir = Directory.systemTemp.createTempSync('lunarleaf_myfiles_');
    addTearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    File(p.join(tempDir.path, 'Sample_Story.txt'))
        .writeAsStringSync('Once upon a midnight dreary...');
    Directory(p.join(tempDir.path, 'Subfolder')).createSync();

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

    await tester.pumpAndSettle();

    expect(find.text('Subfolder'), findsOneWidget);
    expect(find.text('Sample_Story.txt'), findsOneWidget);
    expect(find.text('Import'), findsOneWidget);
  });

  test('HtmlTextFormatter strips HTML tags and preserves bold/italic spans for synopses', () {
    const raw =
        '<b><b>A game-changing approach</b></b><br>From <i>Permission Marketing</i> to <i>The Dip</i>.&nbsp;&mdash; &lt;b&gt;Seth&lt;/b&gt;';
    final rich = HtmlTextFormatter.toRichTextSpan(raw);
    final plain = HtmlTextFormatter.toPlainText(raw);

    expect(plain.contains('<b>'), isFalse);
    expect(plain.contains('<i>'), isFalse);
    expect(plain.contains('<br>'), isFalse);
    expect(plain, contains('A game-changing approach'));
    expect(plain, contains('Permission Marketing'));
    expect(plain, contains('The Dip'));
    expect(plain, contains('\n\n'));

    final childSpans = rich.children!.whereType<TextSpan>().toList();
    expect(
      childSpans.any(
        (s) =>
            (s.text ?? '').contains('A game-changing approach') &&
            s.style?.fontWeight == FontWeight.w700,
      ),
      isTrue,
    );
    expect(
      childSpans.any(
        (s) =>
            (s.text ?? '').contains('Permission Marketing') &&
            s.style?.fontStyle == FontStyle.italic,
      ),
      isTrue,
    );
  });

  testWidgets(
    'Creating, validating duplicates, adding books, and renaming a custom shelf preserves books without errors',
    (WidgetTester tester) async {
      await db.books.upsert(
        makeBook(
          id: 'b1',
          title: 'This Is Marketing',
          author: 'Seth Godin',
        ),
      );

      await tester.pumpWidget(MobileBookReaderApp(database: db));
      await tester.pumpAndSettle();

      // Scroll the filter ribbon horizontally to "+ Shelf".
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('add_shelf_chip')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      // Open "+ Shelf", verify empty validation works.
      await tester.tap(find.byKey(const ValueKey('add_shelf_chip')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('confirm_shelf_button')));
      await tester.pumpAndSettle();
      expect(find.text('Please enter a shelf name'), findsOneWidget);

      // Create shelf "Psych" and pump frame-by-frame during dialog exit animation.
      await tester.enterText(
        find.byKey(const ValueKey('shelf_name_input')),
        'Psych',
      );
      await tester.tap(find.byKey(const ValueKey('confirm_shelf_button')));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();

      expect(find.text('Psych (0)'), findsOneWidget);
      expect(find.byKey(const ValueKey('library_sort_button')), findsOneWidget);

      // Tap "Psych (0)" to view empty shelf state and use Select All in Add Books modal.
      await tester.tap(find.text('Psych (0)'));
      await tester.pumpAndSettle();
      expect(find.text('"Psych" shelf is empty'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('empty_shelf_add_books_button')));
      await tester.pumpAndSettle();
      expect(find.text('Select All'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('shelf_books_select_all_button')));
      await tester.pumpAndSettle();
      expect(find.text('Clear'), findsOneWidget);
      expect(find.text('1 of 1 selected'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('save_shelf_books_button')));
      await tester.pumpAndSettle();
      expect(find.text('Psych (1)'), findsOneWidget);

      // Attempting to create duplicate "psych" (case-insensitive) shows validation error.
      await tester.drag(find.byType(ListView).first, const Offset(-300, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('add_shelf_chip')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('shelf_name_input')),
        'psych',
      );
      await tester.tap(find.byKey(const ValueKey('confirm_shelf_button')));
      await tester.pumpAndSettle();
      expect(find.text('A shelf named "psych" already exists'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Long-press "Psych (1)" to rename it -> book membership must be preserved!
      await tester.longPress(find.text('Psych (1)'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('shelf_name_input')),
        'Psychology',
      );
      await tester.tap(find.byKey(const ValueKey('confirm_shelf_button')));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();

      expect(find.text('Psychology (1)'), findsOneWidget);

      // Selecting the book inside custom shelf "Psychology" and removing it
      // must default to removing ONLY from that shelf, keeping it in "All".
      await tester.longPress(find.text('This Is Marketing').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('batch_delete_button')));
      await tester.pumpAndSettle();
      expect(find.text('Remove from "Psychology" only'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('batch_remove_confirm_button')));
      await tester.pumpAndSettle();

      expect(find.text('Psychology (0)'), findsOneWidget);
      expect(await db.books.count(), 1);
    },
  );
}
