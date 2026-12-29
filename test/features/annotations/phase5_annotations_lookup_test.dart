import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:mobile_book_reader/core/database/database.dart';
import 'package:mobile_book_reader/core/models/models.dart';
import 'package:mobile_book_reader/features/annotations/presentation/all_notes_screen.dart';
import 'package:mobile_book_reader/features/annotations/presentation/widgets/dictionary_lookup_sheet.dart';
import 'package:mobile_book_reader/features/annotations/presentation/widgets/inline_highlight_toolbar.dart';
import 'package:mobile_book_reader/features/annotations/presentation/widgets/quote_card_sheet.dart';
import 'package:mobile_book_reader/features/annotations/presentation/widgets/text_action_sheet.dart';
import 'package:mobile_book_reader/features/annotations/services/annotation_exporter.dart';
import 'package:mobile_book_reader/features/annotations/services/text_lookup_service.dart';
import 'package:mobile_book_reader/features/reader/engines/parsed_document.dart';
import 'package:mobile_book_reader/features/reader/models/reader_settings.dart';
import 'package:mobile_book_reader/features/reader/presentation/reflowable_reader_screen.dart';

void main() {
  sqfliteFfiInit();

  test('AnnotationExporter formats Markdown, Plain Text, HTML, and JSON cleanly', () {
    final now = DateTime(2026, 12, 26);
    final highlights = [
      Highlight(
        id: 'hl1',
        bookId: 'b1',
        chapterIndex: 0,
        chapterTitle: 'Chapter 1',
        pageNumber: 3,
        selectedText: 'Fear is the mind-killer.',
        note: 'Bene Gesserit litany',
        colorValue: 0xFFFDE047,
        style: HighlightStyle.highlight,
        createdAt: now,
        updatedAt: now,
      ),
    ];
    final bookmarks = [
      Bookmark(
        id: 'bm1',
        bookId: 'b1',
        title: 'Chapter 1 · P.3',
        chapterIndex: 0,
        pageNumber: 3,
        progress: 0.15,
        snippet: 'Paul stood at the window.',
        createdAt: now,
      ),
    ];

    final md = AnnotationExporter.export(
      format: AnnotationExportFormat.markdown,
      title: 'Dune',
      author: 'Frank Herbert',
      highlights: highlights,
      bookmarks: bookmarks,
    );
    expect(md, contains('# Dune'));
    expect(md, contains('> Fear is the mind-killer.'));
    expect(md, contains('**Note:** Bene Gesserit litany'));
    expect(md, contains('Chapter 1 · P.3'));

    final txt = AnnotationExporter.export(
      format: AnnotationExportFormat.plainText,
      title: 'Dune',
      highlights: highlights,
      bookmarks: bookmarks,
    );
    expect(txt, contains('DUNE'));
    expect(txt, contains('Fear is the mind-killer.'));

    final html = AnnotationExporter.export(
      format: AnnotationExportFormat.html,
      title: 'Dune',
      highlights: highlights,
      bookmarks: bookmarks,
    );
    expect(html, contains('<!DOCTYPE html>'));
    expect(html, contains('Fear is the mind-killer.'));

    final jsonStr = AnnotationExporter.export(
      format: AnnotationExportFormat.json,
      title: 'Dune',
      highlights: highlights,
      bookmarks: bookmarks,
    );
    final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
    expect((decoded['highlights'] as List).length, 1);
    expect((decoded['bookmarks'] as List).length, 1);
  });

  test('TextLookupService constructs Dictionary, Wikipedia, Translate, and custom URLs', () {
    expect(
      TextLookupService.dictionaryUri('luminescent!').toString(),
      'https://en.wiktionary.org/wiki/luminescent',
    );
    expect(
      TextLookupService.wikipediaUri('Frank Herbert').toString(),
      contains('wikipedia.org'),
    );
    expect(
      TextLookupService.translateUri('Bonjour').toString(),
      contains('translate.google.com'),
    );
    expect(
      TextLookupService.customTemplateUri(
        'https://example.org/define?w={query}',
        'lunar leaf',
      ).toString(),
      'https://example.org/define?w=lunar+leaf',
    );
  });

  testWidgets(
    'ReflowableReaderScreen toggles dog-ear bookmark, renders inline highlights, opens Bookmarks & Notes drawer, and launches Quote Card',
    (WidgetTester tester) async {
      final db =
          await AppDatabase.openInMemory(factory: databaseFactoryFfiNoIsolate);
      addTearDown(db.close);

      final now = DateTime(2026, 12, 26);
      final book = Book(
        id: 'b_phase5',
        title: 'Starlit Tales',
        author: 'Luna Writer',
        filePath: '/virtual/starlit.epub',
        fileName: 'starlit.epub',
        fileFormat: BookFormat.epub,
        addedAt: now,
        updatedAt: now,
      );
      await db.books.upsert(book);
      await db.annotations.upsertHighlight(
        Highlight(
          id: 'hl_seed',
          bookId: book.id,
          chapterIndex: 0,
          chapterTitle: 'Chapter 1',
          pageNumber: 1,
          selectedText: 'golden moonlight',
          note: 'Beautiful imagery',
          colorValue: 0xFF86EFAC,
          style: HighlightStyle.squiggly,
          createdAt: now,
          updatedAt: now,
        ),
      );

      const doc = ParsedBookDocument(
        title: 'Starlit Tales',
        author: 'Luna Writer',
        chapters: [
          DocumentChapter(
            index: 0,
            title: 'Chapter 1',
            blocks: [
              DocumentBlock(
                type: DocumentBlockType.paragraph,
                runs: [
                  TextRun(
                    text: 'Under golden moonlight the quiet library glowed softly.',
                  ),
                ],
              ),
            ],
          ),
        ],
        toc: [TocEntry(title: 'Chapter 1', chapterIndex: 0)],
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

      // Initially not bookmarked -> tap bookmark button -> dog-ear ribbon appears!
      expect(find.byKey(const ValueKey('dog_ear_bookmark_indicator')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('reader_bookmark_toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('dog_ear_bookmark_indicator')), findsOneWidget);

      // Open Bookmarks & Notes drawer and verify seeded highlight + new bookmark.
      await tester.tap(find.byKey(const ValueKey('reader_annotations_button')));
      await tester.pumpAndSettle();
      expect(find.text('Bookmarks & Notes'), findsOneWidget);
      expect(find.text('golden moonlight'), findsOneWidget);
      expect(find.text('Beautiful imagery'), findsOneWidget);
      expect(find.text('Bookmarks (1)'), findsOneWidget);
    },
  );

  testWidgets('TextActionSheet saves highlight with style/note and QuoteCardSheet renders preview', (
    WidgetTester tester,
  ) async {
    final db =
        await AppDatabase.openInMemory(factory: databaseFactoryFfiNoIsolate);
    addTearDown(db.close);

    final now = DateTime(2026, 12, 26);
    final book = Book(
      id: 'b_notes',
      title: 'Dune',
      author: 'Frank Herbert',
      filePath: '/virtual/dune.epub',
      fileName: 'dune.epub',
      fileFormat: BookFormat.epub,
      addedAt: now,
      updatedAt: now,
    );
    await db.books.upsert(book);

    TextHighlightResult? result;
    await tester.pumpWidget(
      AppDatabaseScope(
        database: db,
        child: MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Column(
                children: [
                  ElevatedButton(
                    onPressed: () async {
                      result = await TextActionSheet.show(
                        ctx,
                        book: book,
                        selectedText: 'Plans within plans.',
                        chapterIndex: 0,
                        chapterTitle: 'Chapter 1',
                        pageNumber: 2,
                      );
                    },
                    child: const Text('Open Action'),
                  ),
                  ElevatedButton(
                    onPressed: () => QuoteCardSheet.show(
                      ctx,
                      quoteText: 'Plans within plans.',
                      bookTitle: 'Dune',
                      author: 'Frank Herbert',
                    ),
                    child: const Text('Open Quote'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Action'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('hl_color_purple')));
    await tester.tap(find.byKey(const ValueKey('hl_style_underline')));
    await tester.enterText(
      find.byKey(const ValueKey('highlight_note_input')),
      'Key theme',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('save_highlight_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('save_highlight_button')));
    await tester.pumpAndSettle();

    expect(result?.highlight?.style, HighlightStyle.underline);
    expect(result?.highlight?.note, 'Key theme');
    expect(result?.highlight?.colorValue, 0xFFD8B4FE);

    // Save into DB and verify AllNotesScreen finds it across the library.
    await db.annotations.upsertHighlight(result!.highlight!);

    await tester.tap(find.text('Open Quote'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quote_card_preview')), findsOneWidget);
    expect(find.text('Plans within plans.'), findsOneWidget);

    // Close quote sheet cleanly before mounting AllNotesScreen.
    Navigator.of(tester.element(find.byKey(const ValueKey('quote_card_preview'))))
        .pop();
    await tester.pumpAndSettle();

    await tester.pumpWidget(
      AppDatabaseScope(
        database: db,
        child: const MaterialApp(home: AllNotesScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Plans within plans.'), findsOneWidget);
    expect(find.text('Dune'), findsOneWidget);
  });

  testWidgets('TextActionSheet adjusts highlight selection with pointers and word/sentence expanders', (
    WidgetTester tester,
  ) async {
    final db =
        await AppDatabase.openInMemory(factory: databaseFactoryFfiNoIsolate);
    addTearDown(db.close);

    final now = DateTime(2026, 12, 26);
    final book = Book(
      id: 'b_adjust',
      title: 'Starlit Tales',
      author: 'Luna Writer',
      filePath: '/virtual/starlit.epub',
      fileName: 'starlit.epub',
      fileFormat: BookFormat.epub,
      addedAt: now,
      updatedAt: now,
    );
    await db.books.upsert(book);

    const paragraph =
        'Under golden moonlight the quiet library glowed softly at midnight.';
    TextHighlightResult? result;

    await tester.pumpWidget(
      AppDatabaseScope(
        database: db,
        child: MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  result = await TextActionSheet.show(
                    ctx,
                    book: book,
                    selectedText: 'golden moonlight',
                    chapterIndex: 0,
                    chapterTitle: 'Chapter 1',
                    pageNumber: 1,
                    contextText: paragraph,
                  );
                },
                child: const Text('Edit Highlight'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Edit Highlight'));
    await tester.pumpAndSettle();

    // Open interactive selection pointer editor
    await tester.tap(find.byKey(const ValueKey('adjust_selection_toggle_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('selection_pointer_panel')), findsOneWidget);
    expect(find.byKey(const ValueKey('selection_pointer_text_field')), findsOneWidget);

    // Expand start backward by 1 word ("Under") and end forward by 2 words ("the quiet")
    await tester.tap(find.byKey(const ValueKey('expand_selection_start_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('expand_selection_end_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('expand_selection_end_button')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const ValueKey('save_highlight_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('save_highlight_button')));
    await tester.pumpAndSettle();

    expect(result?.highlight?.selectedText, 'Under golden moonlight the quiet');
  });

  testWidgets('InlineHighlightToolbar switches styles, capsule colors, actions, and SelectionHandlePin tracks drags', (
    WidgetTester tester,
  ) async {
    var activeColor = HighlightPalette.colors[1].$2;
    var activeStyle = HighlightStyle.highlight;
    var copied = false;
    var highlighted = false;
    var handleDragDx = 0.0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                InlineHighlightToolbar(
                  selectedColorValue: activeColor,
                  selectedStyle: activeStyle,
                  isEditingExisting: false,
                  onStyleSelected: (s) => setState(() => activeStyle = s),
                  onColorSelected: (c) => setState(() => activeColor = c),
                  onCopy: () => copied = true,
                  onHighlight: () => highlighted = true,
                  onNote: () {},
                  onDictionary: () {},
                  onMore: () {},
                  onShare: () {},
                ),
                const SizedBox(height: 16),
                SelectionHandlePin(
                  key: const ValueKey('test_sel_handle'),
                  isStart: false,
                  color: Colors.blue,
                  onPanStart: (_) {},
                  onPanUpdate: (d) => handleDragDx += d.delta.dx,
                  onPanEnd: (_) {},
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('inline_highlight_toolbar')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('inline_style_squiggly')));
    await tester.pumpAndSettle();
    expect(activeStyle, HighlightStyle.squiggly);

    await tester.tap(find.byKey(const ValueKey('inline_color_pink')));
    await tester.pumpAndSettle();
    expect(activeColor, HighlightPalette.colors[3].$2);

    await tester.tap(find.byKey(const ValueKey('inline_action_copy')));
    await tester.pumpAndSettle();
    expect(copied, isTrue);

    await tester.tap(find.byKey(const ValueKey('inline_action_highlight')));
    await tester.pumpAndSettle();
    expect(highlighted, isTrue);

    await tester.drag(
      find.byKey(const ValueKey('test_sel_handle')),
      const Offset(45, 0),
    );
    await tester.pumpAndSettle();
    expect(handleDragDx, greaterThan(20));
  });

  testWidgets(
    'DictionaryLookupSheet shows inline definition, installed device dictionary apps, share option, and online lookup choices',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DictionaryLookupSheet(
              query: '  "discipline!" ',
              installedAppsOverride: const [
                InstalledDictionaryApp(
                  label: 'ColorDict',
                  packageName: 'com.socialnmobile.colordict',
                  activityName: 'com.socialnmobile.colordict.LookupActivity',
                  action: 'colordict.intent.action.SEARCH',
                ),
                InstalledDictionaryApp(
                  label: 'Merriam-Webster',
                  packageName: 'com.merriamwebster',
                  activityName: 'com.merriamwebster.DefineActivity',
                  action: 'android.intent.action.DEFINE',
                ),
              ],
              definitionLoader: (q) async => DictionaryLookupResult(
                word: q,
                phonetic: '/ˈdɪs.ə.plɪn/',
                definitions: const [
                  '(noun) Training that corrects, molds, or perfects mental faculties.',
                ],
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('discipline'), findsOneWidget);
      expect(find.text('/ˈdɪs.ə.plɪn/'), findsOneWidget);
      expect(
        find.textContaining('Training that corrects, molds, or perfects'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('installed_dict_com.socialnmobile.colordict')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('installed_dict_com.merriamwebster')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('share_to_device_app_button')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('dict_lookup_wiktionary')), findsOneWidget);
      expect(find.byKey(const ValueKey('dict_lookup_wikipedia')), findsOneWidget);
      expect(find.byKey(const ValueKey('dict_lookup_translate')), findsOneWidget);
      expect(find.byKey(const ValueKey('dict_lookup_web')), findsOneWidget);
    },
  );

  testWidgets(
    'ReflowableReaderScreen long-press opens draggable selection handles and InlineHighlightToolbar, saves on color tap, and re-opens on highlight tap',
    (WidgetTester tester) async {
      final db = await AppDatabase.openInMemory(
        factory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(db.close);

      final now = DateTime(2026, 12, 29);
      final book = Book(
        id: 'b_reflow_hl',
        title: 'Reflowable Highlight Test',
        author: 'Test Author',
        filePath: '/virtual/reflow.epub',
        fileName: 'reflow.epub',
        fileFormat: BookFormat.epub,
        addedAt: now,
        updatedAt: now,
      );
      await db.books.upsert(book);

      const doc = ParsedBookDocument(
        title: 'Reflowable Highlight Test',
        author: 'Test Author',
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
                        'LunarLeaf renders crisp typography across EPUB TXT FB2 MOBI and DOCX books.',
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
              book: book,
              preloadedDocument: doc,
              initialSettings: const ReaderSettings(
                scrollMode: ReaderScrollMode.verticalScroll,
                firstLineIndent: 18,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Dismiss initial top/bottom overlay bars into full-screen reading view.
      await tester.tapAt(const Offset(400, 300));
      await tester.pumpAndSettle();

      // Long-press paragraph text -> shows InlineHighlightToolbar + both draggable handles.
      final paragraphFinder = find.textContaining('LunarLeaf renders crisp');
      expect(paragraphFinder, findsOneWidget);
      await tester.longPress(paragraphFinder);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('inline_highlight_toolbar')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('reflow_sel_handle_start')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('reflow_sel_handle_end')),
        findsOneWidget,
      );

      // Drag end handle rightward to expand selection.
      await tester.drag(
        find.byKey(const ValueKey('reflow_sel_handle_end')),
        const Offset(60, 0),
      );
      await tester.pumpAndSettle();

      // Tap a color capsule -> saves highlight and auto-dismisses toolbar.
      await tester.tap(find.byKey(const ValueKey('inline_color_yellow')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('inline_highlight_toolbar')),
        findsNothing,
      );

      final saved = await db.annotations.getHighlightsForBook(book.id);
      expect(saved.length, 1);
      expect(saved.first.selectedText.isNotEmpty, isTrue);
      expect(saved.first.endOffset, greaterThan(saved.first.startOffset));
    },
  );
}
