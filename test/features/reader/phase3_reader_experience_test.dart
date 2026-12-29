import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:mobile_book_reader/core/database/database.dart';
import 'package:mobile_book_reader/core/models/models.dart';
import 'package:mobile_book_reader/features/reader/engines/chapter_paginator.dart';
import 'package:mobile_book_reader/features/reader/engines/parsed_document.dart';
import 'package:mobile_book_reader/features/reader/models/reader_settings.dart';
import 'package:mobile_book_reader/features/reader/presentation/reflowable_reader_screen.dart';
import 'package:mobile_book_reader/features/reader/presentation/widgets/continuous_chapter_scroll_view.dart';
import 'package:mobile_book_reader/features/reader/presentation/widgets/page_turn_view.dart';

void main() {
  sqfliteFfiInit();

  test('ReaderSettings serializes and deserializes all typography, layout, eye-care, and mini-bar options', () {
    const original = ReaderSettings(
      scrollMode: ReaderScrollMode.verticalScroll,
      dualPageInLandscape: false,
      pageTurnAnimation: PageTurnAnimation.flip,
      pageTurnSpeed: PageTurnSpeed.fast,
      fontFamily: 'Monospace',
      fontSize: 22.0,
      fontWeightIndex: 5,
      italic: true,
      lineHeight: 1.8,
      paragraphSpacing: 18.0,
      firstLineIndent: 24.0,
      letterSpacing: 0.8,
      wordSpacing: 2.0,
      textAlign: ReaderTextAlignment.left,
      hyphenation: true,
      marginLeft: 30,
      marginRight: 28,
      marginTop: 24,
      marginBottom: 26,
      immersiveFullscreen: true,
      orientationLock: ReaderOrientationLock.portrait,
      blueLightFilter: 0.45,
      paperTexture: PaperTextureType.parchment,
      miniBarPosition: MiniBarPosition.top,
      showClock: false,
    );

    final restored = ReaderSettings.fromJson(original.toJson());
    expect(restored.scrollMode, ReaderScrollMode.verticalScroll);
    expect(restored.dualPageInLandscape, isFalse);
    expect(restored.pageTurnAnimation, PageTurnAnimation.flip);
    expect(restored.pageTurnSpeed, PageTurnSpeed.fast);
    expect(restored.fontFamily, 'Monospace');
    expect(restored.fontSize, 22.0);
    expect(restored.italic, isTrue);
    expect(restored.hyphenation, isTrue);
    expect(restored.marginLeft, 30);
    expect(restored.immersiveFullscreen, isTrue);
    expect(restored.orientationLock, ReaderOrientationLock.portrait);
    expect(restored.blueLightFilter, closeTo(0.45, 0.001));
    expect(restored.paperTexture, PaperTextureType.parchment);
    expect(restored.miniBarPosition, MiniBarPosition.top);
    expect(restored.showClock, isFalse);

    // Soft hyphenation inserts \u00AD into long words.
    expect(
      ChapterPaginator.applySoftHyphenation('extraordinary'),
      contains('\u00AD'),
    );
  });

  testWidgets('ChapterPaginator slices long chapters into exact viewport pages and scales with font size', (
    WidgetTester tester,
  ) async {
    final longParagraph = List.filled(
      40,
      'LunarLeaf Reader renders crisp pages with adjustable typography and margins.',
    ).join(' ');

    final chapter = DocumentChapter(
      index: 0,
      title: 'Chapter 1',
      blocks: [
        const DocumentBlock(
          type: DocumentBlockType.heading1,
          runs: [TextRun(text: 'Chapter 1')],
        ),
        DocumentBlock(
          type: DocumentBlockType.paragraph,
          runs: [TextRun(text: longParagraph)],
        ),
      ],
    );

    final pagesSmallFont = ChapterPaginator.paginate(
      chapter: chapter,
      pageContentSize: const Size(320, 480),
      settings: const ReaderSettings(fontSize: 16),
      textDirection: TextDirection.ltr,
    );
    final pagesLargeFont = ChapterPaginator.paginate(
      chapter: chapter,
      pageContentSize: const Size(320, 480),
      settings: const ReaderSettings(fontSize: 26),
      textDirection: TextDirection.ltr,
    );

    expect(pagesSmallFont.length, greaterThan(1));
    expect(pagesLargeFont.length, greaterThan(pagesSmallFont.length));
  });

  testWidgets('ReflowableReaderScreen supports Dual-Page Landscape, Blue-Light Filter, Day/Night, Go-To, History Back/Forward, and Mini Status Bar', (
    WidgetTester tester,
  ) async {
    final db = await AppDatabase.openInMemory(factory: databaseFactoryFfiNoIsolate);
    addTearDown(db.close);

    final now = DateTime(2026, 12, 26);
    final book = Book(
      id: 'b_phase3',
      title: 'Moonlit Odyssey',
      filePath: '/virtual/odyssey.epub',
      fileName: 'odyssey.epub',
      fileFormat: BookFormat.epub,
      addedAt: now,
      updatedAt: now,
    );
    await db.books.upsert(book);

    final doc = ParsedBookDocument(
      title: 'Moonlit Odyssey',
      chapters: [
        DocumentChapter(
          index: 0,
          title: 'Chapter 1: Departure',
          blocks: [
            const DocumentBlock(
              type: DocumentBlockType.heading1,
              runs: [TextRun(text: 'Chapter 1: Departure')],
            ),
            DocumentBlock(
              type: DocumentBlockType.paragraph,
              runs: [
                TextRun(
                  text: List.filled(25, 'The sails caught the lunar wind across the silent sea.').join(' '),
                ),
              ],
            ),
          ],
        ),
        const DocumentChapter(
          index: 1,
          title: 'Chapter 2: Harbor',
          blocks: [
            DocumentBlock(
              type: DocumentBlockType.heading1,
              runs: [TextRun(text: 'Chapter 2: Harbor')],
            ),
            DocumentBlock(
              type: DocumentBlockType.paragraph,
              runs: [TextRun(text: 'Arrival at the golden harbor.')],
            ),
          ],
        ),
      ],
      toc: const [
        TocEntry(title: 'Chapter 1: Departure', chapterIndex: 0),
        TocEntry(title: 'Chapter 2: Harbor', chapterIndex: 1),
      ],
    );

    // Default test surface is 800x600 (landscape!), so Dual-Page Spread activates automatically.
    await tester.pumpWidget(
      AppDatabaseScope(
        database: db,
        child: MaterialApp(
          home: ReflowableReaderScreen(
            book: book,
            preloadedDocument: doc,
            initialSettings: const ReaderSettings(
              blueLightFilter: 0.35,
              paperTexture: PaperTextureType.parchment,
              dualPageInLandscape: true,
              miniBarPosition: MiniBarPosition.bottom,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('reader_dual_page_spread')), findsOneWidget);
    expect(find.byKey(const ValueKey('blue_light_filter_overlay')), findsOneWidget);
    expect(find.byKey(const ValueKey('reader_mini_status_bar')), findsOneWidget);

    // Toggle Day/Night theme in top bar.
    await tester.tap(find.byKey(const ValueKey('reader_day_night_button')));
    await tester.pumpAndSettle();

    // Jump to Chapter 2 via TOC, then use History Back to return to Chapter 1.
    await tester.tap(find.byKey(const ValueKey('reader_toc_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chapter 2: Harbor'));
    await tester.pumpAndSettle();
    expect(find.text('Arrival at the golden harbor.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('reader_history_back')));
    await tester.pumpAndSettle();
    expect(find.text('Chapter 1: Departure'), findsWidgets);

    // Open Go-to dialog and verify controls render.
    await tester.tap(find.byKey(const ValueKey('reader_goto_button')));
    await tester.pumpAndSettle();
    expect(find.text('Go to Page or Percentage'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('goto_page_confirm')));
    await tester.pumpAndSettle();
  });

  test('ReaderSettings defaults to Book Open page-opening animation', () {
    const settings = ReaderSettings();
    expect(settings.pageTurnAnimation, PageTurnAnimation.bookOpen);
    expect(
      PageTurnAnimation.fromId('book_open'),
      PageTurnAnimation.bookOpen,
    );
  });

  testWidgets('PageTurnView renders Book Open and 3D Curl interactive drags without layout assertions', (
    WidgetTester tester,
  ) async {
    for (final anim in [PageTurnAnimation.bookOpen, PageTurnAnimation.curl]) {
      for (final drag in [-0.35, -0.72, 0.35, 0.72]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: PageTurnView(
                pageKey: const ValueKey('p1'),
                animation: anim,
                speed: PageTurnSpeed.normal,
                forward: drag < 0,
                isRtl: false,
                interactiveDragProgress: drag,
                previewAdjacentChild: const ColoredBox(
                  color: Colors.amber,
                  child: Center(child: Text('Next Page')),
                ),
                child: const ColoredBox(
                  color: Colors.white,
                  child: Center(child: Text('Current Page')),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
      }
    }
  });

  testWidgets('ContinuousChapterScrollView shows elastic circular loader on top/bottom overscroll and transitions chapters', (
    WidgetTester tester,
  ) async {
    final scrollController = ScrollController();
    addTearDown(scrollController.dispose);

    var chapterIndex = 0;
    const chapters = ['Chapter One', 'Chapter Two'];

    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          return MaterialApp(
            home: Scaffold(
              body: ContinuousChapterScrollView(
                controller: scrollController,
                chapterIndex: chapterIndex,
                hasPreviousChapter: chapterIndex > 0,
                hasNextChapter: chapterIndex + 1 < chapters.length,
                previousChapterTitle:
                    chapterIndex > 0 ? chapters[chapterIndex - 1] : null,
                nextChapterTitle: chapterIndex + 1 < chapters.length
                    ? chapters[chapterIndex + 1]
                    : null,
                accentColor: Colors.teal,
                backgroundColor: Colors.white,
                textColor: Colors.black87,
                padding: const EdgeInsets.all(16),
                itemCount: 3,
                itemBuilder: (_, idx) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text('${chapters[chapterIndex]} paragraph $idx'),
                ),
                onPreviousChapter: () async {
                  setState(() => chapterIndex = (chapterIndex - 1).clamp(0, 1));
                },
                onNextChapter: () async {
                  setState(() => chapterIndex = (chapterIndex + 1).clamp(0, 1));
                },
              ),
            ),
          );
        },
      ),
    );
    await tester.pumpAndSettle();

    // 1. Pulling down at the very top page (Chapter One) still shows the top circular loader!
    final topDrag = await tester.startGesture(const Offset(200, 200));
    await topDrag.moveBy(const Offset(0, 110));
    await tester.pump();
    expect(find.byKey(const ValueKey('continuous_top_edge_loader')), findsOneWidget);
    expect(find.text('Start of book'), findsOneWidget);
    await topDrag.up();
    await tester.pumpAndSettle();
    expect(chapterIndex, 0);

    // 2. Pulling up past the bottom edge completes the circular loader and advances to Chapter Two!
    final bottomDrag = await tester.startGesture(const Offset(200, 400));
    await bottomDrag.moveBy(const Offset(0, -140));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('continuous_bottom_edge_loader')),
      findsOneWidget,
    );
    await bottomDrag.up();
    await tester.pumpAndSettle();
    expect(chapterIndex, 1);
    expect(find.text('Chapter Two paragraph 0'), findsOneWidget);

    // Wait past the post-transition cooldown, then pull down from Chapter Two back to Chapter One!
    await tester.pump(const Duration(milliseconds: 350));
    final prevDrag = await tester.startGesture(const Offset(200, 200));
    await prevDrag.moveBy(const Offset(0, 150));
    await tester.pump();
    expect(find.byKey(const ValueKey('continuous_top_edge_loader')), findsOneWidget);
    await prevDrag.up();
    await tester.pumpAndSettle();
    expect(chapterIndex, 0);
  });

  testWidgets(
    'Vertical scroll mode scrolls continuously through full sections, live-updates mini-bar & bookmarks, and transitions sections with circular loader',
    (WidgetTester tester) async {
      final db =
          await AppDatabase.openInMemory(factory: databaseFactoryFfiNoIsolate);
      addTearDown(db.close);

      final now = DateTime(2026, 12, 27);
      final book = Book(
        id: 'b_vscroll_pages',
        title: 'Multi-Section Vertical Book',
        filePath: '/virtual/vscroll.epub',
        fileName: 'vscroll.epub',
        fileFormat: BookFormat.epub,
        addedAt: now,
        updatedAt: now,
      );
      await db.books.upsert(book);

      final doc = ParsedBookDocument(
        title: 'Multi-Section Vertical Book',
        chapters: [
          DocumentChapter(
            index: 0,
            title: 'Introduction',
            blocks: [
              const DocumentBlock(
                type: DocumentBlockType.heading2,
                anchorId: 'sec_one',
                runs: [TextRun(text: 'Section One')],
              ),
              for (var i = 0; i < 12; i++)
                DocumentBlock(
                  type: DocumentBlockType.paragraph,
                  runs: [
                    TextRun(
                      text:
                          'Section One paragraph $i contains full-length book prose so the user scrolls continuously through multiple screens before reaching the next section.',
                    ),
                  ],
                ),
              const DocumentBlock(
                type: DocumentBlockType.heading2,
                anchorId: 'sec_two',
                runs: [TextRun(text: 'Section Two')],
              ),
              const DocumentBlock(
                type: DocumentBlockType.paragraph,
                runs: [
                  TextRun(
                    text: 'Arrived cleanly at the top of Section Two.',
                  ),
                ],
              ),
            ],
          ),
        ],
        toc: const [
          TocEntry(
            title: 'Section One',
            chapterIndex: 0,
            anchorId: 'sec_one',
          ),
          TocEntry(
            title: 'Section Two',
            chapterIndex: 0,
            anchorId: 'sec_two',
          ),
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
                dualPageInLandscape: false,
                fontSize: 20,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Bottom bar immediately catches total pages > 1.
      expect(find.textContaining('P 1/'), findsOneWidget);
      expect(find.text('Ch 1/1 · P 1/1'), findsNothing);

      // Dismiss bars into full view (1 tap).
      await tester.tapAt(const Offset(400, 300));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('reader_mini_status_bar')), findsOneWidget);
      expect(find.text('Section One'), findsWidgets);

      // Scroll continuously down inside Section One — live page count updates!
      final listFinder = find.byKey(const ValueKey('reader_vertical_scroll_view'));
      await tester.timedDrag(
        listFinder,
        const Offset(0, -450),
        const Duration(milliseconds: 300),
      );
      await tester.pumpAndSettle();
      await tester.timedDrag(
        listFinder,
        const Offset(0, -450),
        const Duration(milliseconds: 300),
      );
      await tester.pumpAndSettle();

      // Open bars and verify live page advanced beyond P 1, then bookmark that live page.
      await tester.tapAt(const Offset(400, 300));
      await tester.pumpAndSettle();
      expect(find.textContaining('P 1/'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('reader_bookmark_toggle')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('dog_ear_bookmark_indicator')),
        findsOneWidget,
      );

      // Dismiss bars, scroll cleanly to the bottom of Section One, then pull past bottom -> Section Two!
      await tester.tapAt(const Offset(400, 300));
      await tester.pumpAndSettle();
      final lvController = tester.widget<ListView>(listFinder).controller!;
      for (var i = 0; i < 3; i++) {
        lvController.jumpTo(lvController.position.maxScrollExtent);
        await tester.pumpAndSettle();
      }
      final nextDrag = await tester.startGesture(const Offset(400, 300));
      await nextDrag.moveBy(const Offset(0, -40));
      await tester.pump();
      await nextDrag.moveBy(const Offset(0, -180));
      await tester.pump();
      expect(
        find.byKey(const ValueKey('continuous_bottom_edge_loader')),
        findsOneWidget,
      );
      expect(find.textContaining('Section Two'), findsOneWidget);
      await nextDrag.up();
      await tester.pumpAndSettle();

      // Now cleanly at the top of Section Two, and Section One's dog-ear bookmark is hidden.
      expect(find.text('Arrived cleanly at the top of Section Two.'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('dog_ear_bookmark_indicator')),
        findsNothing,
      );
    },
  );

  test(
    'ChapterPaginator splits paragraphs across page breaks instead of leaving mostly-empty pages and marks continuations',
    () {
      // Short quote block followed by a medium paragraph that fits on a fresh page
      // (~60% of viewport) but does not fit whole in the remaining ~75% — it MUST
      // split cleanly onto Page 1 rather than leaving Page 1 mostly blank!
      final quote = const DocumentBlock(
        type: DocumentBlockType.blockquote,
        runs: [
          TextRun(
            text:
                'Many who are self-taught far excel the doctors, masters, and bachelors of the most renowned universities.',
          ),
        ],
      );
      final longPara = DocumentBlock(
        type: DocumentBlockType.paragraph,
        runs: [
          TextRun(
            text: List.filled(
              18,
              'This sentence represents a normal book paragraph that should flow smoothly across a page boundary without leaving giant blank gaps.',
            ).join(' '),
          ),
        ],
      );

      final chapter = DocumentChapter(
        index: 0,
        title: 'Crash Course',
        blocks: [quote, longPara],
      );

      final pages = ChapterPaginator.paginate(
        chapter: chapter,
        pageContentSize: const Size(340, 420),
        settings: const ReaderSettings(fontSize: 18, lineHeight: 1.5),
        textDirection: TextDirection.ltr,
      );

      expect(pages.length, greaterThanOrEqualTo(2));
      // Page 1 must contain BOTH the quote AND the beginning of the paragraph!
      expect(pages.first.blocks.length, greaterThanOrEqualTo(2));
      expect(pages.first.blocks.first.type, DocumentBlockType.blockquote);
      expect(pages.first.blocks[1].type, DocumentBlockType.paragraph);
      expect(pages.first.blocks[1].isContinuation, isFalse);
      // Page 2 starts with the continuation slice (not re-indented).
      expect(pages[1].blocks.first.isContinuation, isTrue);
    },
  );

  testWidgets(
    'Word-weighted book progress does not inflate early chapters after short front-matter',
    (WidgetTester tester) async {
      final db =
          await AppDatabase.openInMemory(factory: databaseFactoryFfiNoIsolate);
      addTearDown(db.close);

      final now = DateTime(2026, 12, 27);
      final book = Book(
        id: 'b_progress_weight',
        title: 'Weighted Progress Book',
        filePath: '/virtual/weighted.epub',
        fileName: 'weighted.epub',
        fileFormat: BookFormat.epub,
        currentChapterIndex: 9,
        addedAt: now,
        updatedAt: now,
      );
      await db.books.upsert(book);

      // 9 tiny front-matter chapters (5 words each) + 10 large chapters (1000 words each).
      final chapters = <DocumentChapter>[
        for (var i = 0; i < 9; i++)
          DocumentChapter(
            index: i,
            title: 'Front Matter ${i + 1}',
            blocks: const [
              DocumentBlock(
                type: DocumentBlockType.paragraph,
                runs: [TextRun(text: 'Short front matter page text.')],
              ),
            ],
          ),
        for (var i = 0; i < 10; i++)
          DocumentChapter(
            index: 9 + i,
            title: 'Main Chapter ${i + 1}',
            blocks: [
              for (var p = 0; p < 25; p++)
                DocumentBlock(
                  type: DocumentBlockType.paragraph,
                  runs: [
                    TextRun(
                      text: List.filled(
                        6,
                        'Substantial body chapter prose filling real pages across the book.',
                      ).join(' '),
                    ),
                  ],
                ),
            ],
          ),
      ];

      final doc = ParsedBookDocument(
        title: 'Weighted Progress Book',
        chapters: chapters,
        toc: [
          for (final ch in chapters)
            TocEntry(title: ch.title, chapterIndex: ch.index),
        ],
      );

      await tester.pumpWidget(
        AppDatabaseScope(
          database: db,
          child: MaterialApp(
            home: ReflowableReaderScreen(
              book: book,
              preloadedDocument: doc,
              initialSettings: const ReaderSettings(dualPageInLandscape: false),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // At Ch 10/19, Page 1 of the first real body chapter, progress should be ~1-4%
      // (NOT ~47% from equal-chapter weighting!).
      expect(find.textContaining('47%'), findsNothing);
      expect(find.textContaining('50%'), findsNothing);
      expect(find.textContaining('%'), findsWidgets);
      final pctTexts = tester
          .widgetList<Text>(find.textContaining('%'))
          .map((t) => t.data ?? '')
          .where((s) => RegExp(r'^\d+(\.\d)?%$').hasMatch(s.trim()))
          .toList();
      expect(pctTexts, isNotEmpty);
      final numericPct = double.parse(pctTexts.first.replaceAll('%', ''));
      expect(numericPct, lessThan(8.0));
    },
  );

  test(
    'ChapterPaginator starts anchored TOC sub-sections at the very top of a fresh page',
    () {
      final chapter = DocumentChapter(
        index: 0,
        title: 'Introduction',
        blocks: const [
          DocumentBlock(
            type: DocumentBlockType.heading2,
            anchorId: 'sec_personal_mba',
            runs: [TextRun(text: 'My "Personal" MBA')],
          ),
          DocumentBlock(
            type: DocumentBlockType.paragraph,
            runs: [
              TextRun(
                text:
                    'Short ending paragraph of the previous section that leaves plenty of space on the screen.',
              ),
            ],
          ),
          DocumentBlock(
            type: DocumentBlockType.heading2,
            anchorId: 'sec_crash_course',
            runs: [TextRun(text: 'A Self-Directed Crash Course in Business')],
          ),
          DocumentBlock(
            type: DocumentBlockType.paragraph,
            runs: [
              TextRun(
                text:
                    'Many who are self-taught far excel the doctors, masters, and bachelors of the most renowned universities.',
              ),
            ],
          ),
        ],
      );

      final pages = ChapterPaginator.paginate(
        chapter: chapter,
        pageContentSize: const Size(360, 620),
        settings: const ReaderSettings(fontSize: 18, lineHeight: 1.5),
        textDirection: TextDirection.ltr,
        sectionBreakAnchors: const {'sec_personal_mba', 'sec_crash_course'},
      );

      expect(pages.length, 2);
      // Section 1 is on Page 1.
      expect(pages[0].blocks.first.plainText, 'My "Personal" MBA');
      // Section 2 starts cleanly as block 0 (top of screen!) on Page 2.
      expect(
        pages[1].blocks.first.plainText,
        'A Self-Directed Crash Course in Business',
      );
    },
  );

  testWidgets(
    'Long-pressing an inline book image opens fullscreen zoomable ReaderImageViewerScreen with rotate, invert & close',
    (WidgetTester tester) async {
      final db =
          await AppDatabase.openInMemory(factory: databaseFactoryFfiNoIsolate);
      addTearDown(db.close);

      // Valid minimal 1x1 PNG.
      final tinyPng = Uint8List.fromList(const [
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

      final now = DateTime(2026, 12, 29);
      final book = Book(
        id: 'b_img_zoom',
        title: 'Illustrated Book',
        filePath: '/virtual/illustrated.epub',
        fileName: 'illustrated.epub',
        fileFormat: BookFormat.epub,
        addedAt: now,
        updatedAt: now,
      );
      await db.books.upsert(book);

      final doc = ParsedBookDocument(
        title: 'Illustrated Book',
        images: {'fig1': tinyPng},
        chapters: const [
          DocumentChapter(
            index: 0,
            title: 'Chapter 1',
            blocks: [
              DocumentBlock(
                type: DocumentBlockType.paragraph,
                runs: [TextRun(text: 'Look at the cartoon below:')],
              ),
              DocumentBlock(
                type: DocumentBlockType.image,
                imageKey: 'fig1',
                caption: 'Diagram caption text',
              ),
            ],
          ),
        ],
        toc: const [TocEntry(title: 'Chapter 1', chapterIndex: 0)],
      );

      await tester.pumpWidget(
        AppDatabaseScope(
          database: db,
          child: MaterialApp(
            home: ReflowableReaderScreen(
              book: book,
              preloadedDocument: doc,
              initialSettings: const ReaderSettings(dualPageInLandscape: false),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Dismiss top/bottom controls so the inline image is unobstructed.
      await tester.tapAt(const Offset(400, 300));
      await tester.pumpAndSettle();

      // Long-press the inline image -> fullscreen zoomable lightbox opens!
      await tester.longPress(find.byKey(const ValueKey('reader_inline_image_fig1')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('reader_image_viewer_screen')), findsOneWidget);
      expect(find.byKey(const ValueKey('reader_image_interactive_viewer')), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
      expect(find.text('Diagram caption text'), findsOneWidget);

      // Rotate and night-invert toggles work cleanly.
      await tester.tap(find.byKey(const ValueKey('image_viewer_rotate')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('image_viewer_invert')));
      await tester.pump();

      // Close returns cleanly to the book.
      await tester.tap(find.byKey(const ValueKey('reader_image_viewer_close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('reader_image_viewer_screen')), findsNothing);
    },
  );
}
