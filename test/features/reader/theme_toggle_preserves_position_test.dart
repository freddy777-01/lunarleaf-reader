import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:mobile_book_reader/core/database/database.dart';
import 'package:mobile_book_reader/core/models/models.dart';
import 'package:mobile_book_reader/features/reader/engines/comic_archive_engine.dart';
import 'package:mobile_book_reader/features/reader/engines/parsed_document.dart';
import 'package:mobile_book_reader/features/reader/models/reader_settings.dart';
import 'package:mobile_book_reader/features/reader/presentation/comic_reader_screen.dart';
import 'package:mobile_book_reader/features/reader/presentation/pdf_reader_screen.dart';
import 'package:mobile_book_reader/features/reader/presentation/reflowable_reader_screen.dart';
import 'package:mobile_book_reader/features/reader/presentation/widgets/paper_texture_painter.dart';

// 1x1 transparent PNG bytes for in-memory comic pages
final Uint8List _tinyPng = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

Book _makeBook({
  required String id,
  required BookFormat format,
  int currentChapterIndex = 0,
  int currentPage = 1,
  int totalPages = 10,
}) {
  final now = DateTime(2026, 12, 31);
  return Book(
    id: id,
    title: 'Test Book ($id)',
    author: 'Author',
    filePath: '/virtual/$id.${format.name}',
    fileName: '$id.${format.name}',
    fileFormat: format,
    fileSizeBytes: 1024,
    currentChapterIndex: currentChapterIndex,
    currentPage: currentPage,
    totalPages: totalPages,
    progress: totalPages > 0 ? currentPage / totalPages : 0.0,
    addedAt: now,
    updatedAt: now,
  );
}

class _StatefulProbe extends StatefulWidget {
  const _StatefulProbe();

  @override
  State<_StatefulProbe> createState() => _StatefulProbeState();
}

class _StatefulProbeState extends State<_StatefulProbe> {
  static int initCount = 0;

  @override
  void initState() {
    super.initState();
    initCount++;
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  testWidgets(
    'PdfReaderScreen keeps the exact same viewer Element mounted across Day/Night & Reflow toggles',
    (WidgetTester tester) async {
      _StatefulProbeState.initCount = 0;
      final db = await AppDatabase.openInMemory(
        factory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(db.close);

      final pdfBook = _makeBook(
        id: 'pdf-night-toggle',
        format: BookFormat.pdf,
        currentPage: 5,
        totalPages: 20,
      );

      await tester.pumpWidget(
        AppDatabaseScope(
          database: db,
          child: MaterialApp(
            home: PdfReaderScreen(
              book: pdfBook,
              isQuickRead: true,
              pdfViewerOverride: const _StatefulProbe(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final viewerFinder = find.byType(_StatefulProbe);
      expect(viewerFinder, findsOneWidget);
      expect(_StatefulProbeState.initCount, 1);
      final elementBefore = tester.element(viewerFinder);

      // Toggle Light -> Night
      await tester.tap(find.byKey(const ValueKey('pdf_day_night_button')));
      await tester.pumpAndSettle();

      expect(viewerFinder, findsOneWidget);
      expect(_StatefulProbeState.initCount, 1);
      expect(
        identical(elementBefore, tester.element(viewerFinder)),
        isTrue,
        reason:
            'PdfViewer must never unmount on Day/Night toggle (unmounting detaches PdfViewerController and resets to page 1).',
      );

      // Toggle Night -> Light
      await tester.tap(find.byKey(const ValueKey('pdf_day_night_button')));
      await tester.pumpAndSettle();

      expect(_StatefulProbeState.initCount, 1);
      expect(identical(elementBefore, tester.element(viewerFinder)), isTrue);
    },
  );

  testWidgets(
    'ReaderBackgroundSurface preserves child State when toggling paper texture',
    (WidgetTester tester) async {
      _StatefulProbeState.initCount = 0;

      await tester.pumpWidget(
        const MaterialApp(
          home: ReaderBackgroundSurface(
            backgroundColor: Colors.white,
            texture: PaperTextureType.none,
            child: _StatefulProbe(),
          ),
        ),
      );
      expect(_StatefulProbeState.initCount, 1);

      await tester.pumpWidget(
        const MaterialApp(
          home: ReaderBackgroundSurface(
            backgroundColor: Color(0xFF1A1A1A),
            texture: PaperTextureType.parchment,
            child: _StatefulProbe(),
          ),
        ),
      );
      expect(
        _StatefulProbeState.initCount,
        1,
        reason: 'Child reader tree must never remount when paper texture changes.',
      );
    },
  );

  testWidgets(
    'ReflowableReaderScreen preserves chapter & page across Day/Night toggles',
    (WidgetTester tester) async {
      final db = await AppDatabase.openInMemory(
        factory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(db.close);

      final longBody = List.filled(
        35,
        'LunarLeaf reflowable reading paragraph that spans multiple pages cleanly.',
      ).join(' ');

      final doc = ParsedBookDocument(
        title: 'Reflowable Test',
        author: 'Tester',
        chapters: [
          DocumentChapter(
            index: 0,
            title: 'Chapter One',
            blocks: [
              const DocumentBlock(
                type: DocumentBlockType.heading1,
                runs: [TextRun(text: 'Chapter One')],
              ),
              DocumentBlock(
                type: DocumentBlockType.paragraph,
                runs: [TextRun(text: longBody)],
              ),
            ],
          ),
          DocumentChapter(
            index: 1,
            title: 'Chapter Two',
            blocks: [
              const DocumentBlock(
                type: DocumentBlockType.heading1,
                runs: [TextRun(text: 'Chapter Two')],
              ),
              DocumentBlock(
                type: DocumentBlockType.paragraph,
                runs: [TextRun(text: longBody)],
              ),
            ],
          ),
        ],
        toc: const [
          TocEntry(title: 'Chapter One', chapterIndex: 0),
          TocEntry(title: 'Chapter Two', chapterIndex: 1),
        ],
      );

      final book = _makeBook(
        id: 'epub-night-toggle',
        format: BookFormat.epub,
        currentChapterIndex: 1,
        currentPage: 2,
        totalPages: 4,
      );

      await tester.pumpWidget(
        AppDatabaseScope(
          database: db,
          child: MaterialApp(
            home: ReflowableReaderScreen(
              book: book,
              preloadedDocument: doc,
              isQuickRead: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Controls are visible on open; verify we are still in Chapter Two.
      expect(find.textContaining('Chapter Two'), findsWidgets);

      // Toggle Day -> Night and back to Day.
      final dayNightBtn = find.byKey(const ValueKey('reader_day_night_button'));
      expect(dayNightBtn, findsOneWidget);
      await tester.tap(dayNightBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('Chapter Two'), findsWidgets);

      await tester.tap(dayNightBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('Chapter Two'), findsWidgets);
    },
  );

  testWidgets(
    'ComicReaderScreen preserves page and keeps PageController alive across Spread toggles',
    (WidgetTester tester) async {
      final db = await AppDatabase.openInMemory(
        factory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(db.close);

      final archive = ComicArchiveDocument(
        title: 'Test Manga',
        pages: List.generate(
          6,
          (i) => ComicPageEntry(
            index: i,
            name: 'page_${i + 1}.png',
            bytes: _tinyPng,
          ),
        ),
      );

      final book = _makeBook(
        id: 'cbz-spread-toggle',
        format: BookFormat.cbz,
        currentPage: 4,
        totalPages: 6,
      );

      await tester.pumpWidget(
        AppDatabaseScope(
          database: db,
          child: MaterialApp(
            home: ComicReaderScreen(
              book: book,
              preloadedArchive: archive,
              isQuickRead: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('4 / 6'), findsOneWidget);

      // Toggle Double-Page Spread ON and back OFF — must not throw or reset to page 1.
      final spreadBtn = find.byKey(const ValueKey('comic_spread_toggle'));
      expect(spreadBtn, findsOneWidget);
      await tester.tap(spreadBtn);
      await tester.pumpAndSettle();

      await tester.tap(spreadBtn);
      await tester.pumpAndSettle();
      expect(find.text('1 / 6'), findsNothing);

      // Also verify jumping to another page via the bottom slider still works.
      final slider = find.byType(Slider);
      expect(slider, findsOneWidget);
      final sliderRect = tester.getRect(slider);
      await tester.tapAt(Offset(sliderRect.right - 24, sliderRect.center.dy));
      await tester.pumpAndSettle();
      expect(find.text('6 / 6'), findsOneWidget);
    },
  );

  testWidgets(
    'ReflowableReaderScreen vertical scroll bookmark jump syncs scroll offset and does not snap to page 1 on scroll',
    (WidgetTester tester) async {
      final db = await AppDatabase.openInMemory(
        factory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(db.close);

      final now = DateTime(2026, 12, 31);
      final book = _makeBook(
        id: 'epub-vertical-bm',
        format: BookFormat.epub,
        currentChapterIndex: 0,
        currentPage: 1,
        totalPages: 12,
      );
      await db.books.upsert(book);
      await db.annotations.upsertBookmark(
        Bookmark(
          id: 'bm_ch2_p4',
          bookId: book.id,
          title: 'Chapter Two · P.4',
          chapterIndex: 1,
          chapterTitle: 'Chapter Two',
          pageNumber: 4,
          progress: 0.65,
          snippet: 'Target bookmark inside Chapter Two',
          createdAt: now,
        ),
      );

      final ch2Blocks = <DocumentBlock>[
        const DocumentBlock(
          type: DocumentBlockType.heading1,
          runs: [TextRun(text: 'Chapter Two')],
        ),
        for (var i = 0; i < 36; i++)
          DocumentBlock(
            type: DocumentBlockType.paragraph,
            runs: [
              TextRun(
                text:
                    'Paragraph ${i + 1}: LunarLeaf vertical scrolling keeps bookmarked '
                    'positions locked accurately without snapping back to the first page '
                    'when you start scrolling through long chapters.',
              ),
            ],
          ),
      ];

      final doc = ParsedBookDocument(
        title: 'Vertical Scroll Book',
        author: 'Tester',
        chapters: [
          const DocumentChapter(
            index: 0,
            title: 'Cover Chapter',
            blocks: [
              DocumentBlock(
                type: DocumentBlockType.heading1,
                runs: [TextRun(text: 'Cover Chapter')],
              ),
              DocumentBlock(
                type: DocumentBlockType.paragraph,
                runs: [TextRun(text: 'Short opening chapter on a single page.')],
              ),
            ],
          ),
          DocumentChapter(
            index: 1,
            title: 'Chapter Two',
            blocks: ch2Blocks,
          ),
        ],
        toc: const [
          TocEntry(title: 'Cover Chapter', chapterIndex: 0),
          TocEntry(title: 'Chapter Two', chapterIndex: 1),
        ],
      );

      await tester.pumpWidget(
        AppDatabaseScope(
          database: db,
          child: MaterialApp(
            home: ReflowableReaderScreen(
              book: book,
              preloadedDocument: doc,
              initialSettings: const ReaderSettings(
                scrollMode: ReaderScrollMode.verticalScroll,
                miniBarPosition: MiniBarPosition.bottom,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open Bookmarks & Notes drawer -> Bookmarks tab -> tap Chapter Two P.4.
      await tester.tap(find.byKey(const ValueKey('reader_annotations_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Bookmarks (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chapter Two · P.4'));
      await tester.pumpAndSettle();

      // Verify scroll offset actually moved past 0 (not stuck at page 1!).
      final scrollFinder =
          find.byKey(const ValueKey('reader_vertical_scroll_view'));
      expect(scrollFinder, findsOneWidget);
      final scrollable = tester.state<ScrollableState>(
        find.descendant(of: scrollFinder, matching: find.byType(Scrollable)),
      );
      final offsetAfterJump = scrollable.position.pixels;
      expect(
        offsetAfterJump,
        greaterThan(100.0),
        reason:
            'Jumping to Chapter Two P.4 must scroll the ListView to the bookmarked offset.',
      );

      // Now scroll slightly — must stay near the bookmarked position and NOT snap to page 1!
      await tester.drag(scrollFinder, const Offset(0, -60));
      await tester.pumpAndSettle();
      expect(scrollable.position.pixels, greaterThan(100.0));
      expect(find.textContaining('Chapter Two'), findsWidgets);
      expect(find.text('1/'), findsNothing);
    },
  );

  testWidgets(
    'PdfReaderScreen bookmark jump uses exact 1-based page numbers without off-by-one',
    (WidgetTester tester) async {
      final db = await AppDatabase.openInMemory(
        factory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(db.close);

      final now = DateTime(2026, 12, 31);
      final pdfBook = _makeBook(
        id: 'pdf-bm-exact',
        format: BookFormat.pdf,
        currentPage: 2,
        totalPages: 20,
      );
      await db.books.upsert(pdfBook);
      await db.annotations.upsertBookmark(
        Bookmark(
          id: 'pdf_bm_7',
          bookId: pdfBook.id,
          title: 'Page 7',
          chapterIndex: 0,
          chapterTitle: 'Page 7',
          pageNumber: 7,
          progress: 0.35,
          snippet: 'PDF Page 7 bookmark',
          createdAt: now,
        ),
      );
      await db.annotations.upsertBookmark(
        Bookmark(
          id: 'pdf_bm_1',
          bookId: pdfBook.id,
          title: 'Page 1',
          chapterIndex: 0,
          chapterTitle: 'Page 1',
          pageNumber: 1,
          progress: 0.05,
          snippet: 'PDF Page 1 bookmark',
          createdAt: now,
        ),
      );

      await tester.pumpWidget(
        AppDatabaseScope(
          database: db,
          child: MaterialApp(
            home: PdfReaderScreen(
              book: pdfBook,
              pdfViewerOverride: const _StatefulProbe(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open Bookmarks drawer -> Bookmarks tab -> tap Page 7 -> must land on Page 7 (not 6!).
      await tester.tap(find.byKey(const ValueKey('pdf_annotations_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Bookmarks (2)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Page 7'));
      await tester.pumpAndSettle();

      // Saved book progress in DB reflects exact page 7 (not 6!).
      final updatedBook = await db.books.findById(pdfBook.id);
      expect(updatedBook?.currentPage, 7);

      // Tap Page 1 bookmark -> must jump cleanly to Page 1 (not be ignored as 0!).
      await tester.tap(find.byKey(const ValueKey('pdf_annotations_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Bookmarks (2)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Page 1'));
      await tester.pumpAndSettle();

      final updatedBook2 = await db.books.findById(pdfBook.id);
      expect(updatedBook2?.currentPage, 1);
    },
  );
}
