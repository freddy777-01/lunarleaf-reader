import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:mobile_book_reader/core/database/database.dart';
import 'package:mobile_book_reader/core/models/models.dart';

void main() {
  sqfliteFfiInit();

  late AppDatabase db;

  setUp(() async {
    db = await AppDatabase.openInMemory(factory: databaseFactoryFfi);
  });

  tearDown(() async {
    await db.close();
  });

  Book makeBook({
    required String id,
    required String title,
    String author = 'Author',
    String? series,
    BookFormat format = BookFormat.epub,
    int fileSizeBytes = 1024,
    String? fileHash,
    bool isFavorite = false,
    bool isHidden = false,
    DateTime? addedAt,
  }) {
    final now = addedAt ?? DateTime(2026, 12, 26, 9, 0);
    return Book(
      id: id,
      title: title,
      author: author,
      series: series,
      filePath: '/books/$id.${format.name}',
      fileName: '$id.${format.name}',
      fileFormat: format,
      fileSizeBytes: fileSizeBytes,
      fileHash: fileHash,
      isFavorite: isFavorite,
      isHidden: isHidden,
      addedAt: now,
      updatedAt: now,
    );
  }

  test('seeds built-in Moon+ reader theme presets on database creation', () async {
    final themes = await db.settings.getReaderThemes();
    expect(themes.length, 7);
    expect(themes.map((t) => t.name), containsAll([
      'Day',
      'Sepia',
      'Warm Paper',
      'Eye-Care Green',
      'Night',
      'Warm Night',
      'AMOLED Black',
    ]));

    // Built-in presets cannot be deleted by deleteReaderTheme.
    await db.settings.deleteReaderTheme('theme_night');
    final night = await db.settings.getReaderThemeById('theme_night');
    expect(night, isNotNull);
    expect(night!.isBuiltIn, isTrue);
  });

  test('BookRepository supports CRUD, search, filtering, sorting, progress, and batch ops', () async {
    final b1 = makeBook(
      id: 'b1',
      title: 'Dune',
      author: 'Frank Herbert',
      series: 'Dune Chronicles',
      format: BookFormat.epub,
      fileSizeBytes: 5000,
      fileHash: 'hash_dune',
      addedAt: DateTime(2026, 12, 20),
    );
    final b2 = makeBook(
      id: 'b2',
      title: 'Clean Architecture',
      author: 'Robert C. Martin',
      format: BookFormat.pdf,
      fileSizeBytes: 12000,
      isFavorite: true,
      addedAt: DateTime(2026, 12, 22),
    );
    final b3 = makeBook(
      id: 'b3',
      title: 'Secret Diary',
      author: 'Private',
      format: BookFormat.txt,
      isHidden: true,
      addedAt: DateTime(2026, 12, 24),
    );

    await db.books.upsert(b1);
    await db.books.upsert(b2);
    await db.books.upsert(b3);

    expect(await db.books.count(), 2);
    expect(await db.books.count(includeHidden: true), 3);
    expect((await db.books.findByFileHash('hash_dune'))?.title, 'Dune');

    // Update reading progress and verify status transitions.
    await db.books.updateProgress(
      bookId: 'b1',
      progress: 0.42,
      currentChapterIndex: 5,
      currentChapterTitle: 'Chapter 5',
      currentPage: 120,
      totalPages: 286,
      locatorJson: '{"chapter":5,"offset":1024}',
      readAt: DateTime(2026, 12, 26, 8, 30),
    );

    final updatedB1 = await db.books.findById('b1');
    expect(updatedB1!.readingStatus, ReadingStatus.reading);
    expect(updatedB1.progress, closeTo(0.42, 0.001));
    expect((await db.books.getMostRecentlyRead())?.id, 'b1');

    // Search & filter tests.
    final searchRes = await db.books.query(
      const BookQueryFilter(searchQuery: 'herbert'),
    );
    expect(searchRes.map((b) => b.id), ['b1']);

    final favRes = await db.books.query(
      const BookQueryFilter(favoritesOnly: true),
    );
    expect(favRes.map((b) => b.id), ['b2']);

    final byTitleAsc = await db.books.query(
      const BookQueryFilter(sortBy: BookSortBy.title, ascending: true),
    );
    expect(byTitleAsc.map((b) => b.id), ['b2', 'b1']);

    // Batch status update & batch delete.
    await db.books.markStatusMany(['b1', 'b2'], ReadingStatus.finished);
    final finishedBooks = await db.books.query(
      const BookQueryFilter(status: ReadingStatus.finished),
    );
    expect(finishedBooks.length, 2);

    await db.books.deleteMany(['b1', 'b2']);
    expect(await db.books.count(), 0);
  });

  test('ShelfRepository manages shelves, tags, and many-to-many joins with cascade delete', () async {
    final now = DateTime(2026, 12, 26);
    await db.books.upsert(makeBook(id: 'b1', title: 'Neuromancer'));
    await db.books.upsert(makeBook(id: 'b2', title: 'Snow Crash'));

    await db.shelves.upsertShelf(Shelf(id: 's1', name: 'Sci-Fi', createdAt: now));
    await db.shelves.upsertShelf(Shelf(id: 's2', name: 'Favorites', createdAt: now));
    await db.shelves.upsertTag(const BookTag(id: 't1', name: 'cyberpunk'));

    await db.shelves.addBookToShelf(bookId: 'b1', shelfId: 's1');
    await db.shelves.addBookToShelf(bookId: 'b2', shelfId: 's1');
    await db.shelves.addBookToShelf(bookId: 'b1', shelfId: 's2');
    await db.shelves.addTagToBook(bookId: 'b1', tagId: 't1');

    final counts = await db.shelves.getShelfBookCounts();
    expect(counts['s1'], 2);
    expect(counts['s2'], 1);

    final sciFiBooks = await db.books.query(const BookQueryFilter(shelfId: 's1'));
    expect(sciFiBooks.length, 2);

    final taggedBooks = await db.books.query(const BookQueryFilter(tagId: 't1'));
    expect(taggedBooks.map((b) => b.id), ['b1']);

    // Deleting a book cascades its shelf & tag memberships.
    await db.books.delete('b1');
    final countsAfter = await db.shelves.getShelfBookCounts();
    expect(countsAfter['s1'], 1);
    expect(countsAfter['s2'], isNull);
    expect(await db.shelves.getTagsForBook('b1'), isEmpty);
  });

  test('AnnotationRepository stores bookmarks and highlights and cascades on book delete', () async {
    final now = DateTime(2026, 12, 26, 10, 0);
    await db.books.upsert(makeBook(id: 'b1', title: 'The Hobbit'));

    await db.annotations.upsertBookmark(
      Bookmark(
        id: 'bm1',
        bookId: 'b1',
        title: 'Riddles in the Dark',
        chapterIndex: 5,
        pageNumber: 77,
        progress: 0.31,
        snippet: 'Deep down here by the dark water...',
        createdAt: now,
      ),
    );
    await db.annotations.upsertHighlight(
      Highlight(
        id: 'hl1',
        bookId: 'b1',
        chapterIndex: 1,
        selectedText: 'In a hole in the ground there lived a hobbit.',
        note: 'Classic opening sentence',
        colorValue: 0xFFFDE047,
        style: HighlightStyle.highlight,
        startOffset: 0,
        endOffset: 45,
        createdAt: now,
        updatedAt: now,
      ),
    );

    expect((await db.annotations.getBookmarksForBook('b1')).length, 1);
    expect((await db.annotations.getHighlightsForBook('b1', chapterIndex: 1)).length, 1);

    final searchHighlights = await db.annotations.getAllHighlights(searchQuery: 'opening');
    expect(searchHighlights.map((h) => h.id), ['hl1']);

    await db.books.delete('b1');
    expect(await db.annotations.getAllBookmarks(), isEmpty);
    expect(await db.annotations.getAllHighlights(), isEmpty);
  });

  test('ReadingStatsRepository logs sessions, updates book totals, and computes streaks', () async {
    await db.books.upsert(makeBook(id: 'b1', title: 'Foundation'));

    final sessions = [
      ReadingSession(
        id: 'rs1',
        bookId: 'b1',
        startedAt: DateTime(2026, 12, 23, 20, 0),
        endedAt: DateTime(2026, 12, 23, 20, 20),
        durationSeconds: 1200,
        pagesRead: 18,
        wordsRead: 4500,
        sessionDate: '2026-12-23',
      ),
      ReadingSession(
        id: 'rs2',
        bookId: 'b1',
        startedAt: DateTime(2026, 12, 24, 21, 0),
        endedAt: DateTime(2026, 12, 24, 21, 30),
        durationSeconds: 1800,
        pagesRead: 25,
        wordsRead: 6000,
        sessionDate: '2026-12-24',
      ),
      ReadingSession(
        id: 'rs3',
        bookId: 'b1',
        startedAt: DateTime(2026, 12, 25, 22, 0),
        endedAt: DateTime(2026, 12, 25, 22, 15),
        durationSeconds: 900,
        pagesRead: 12,
        wordsRead: 3000,
        sessionDate: '2026-12-25',
      ),
    ];

    for (final s in sessions) {
      await db.stats.recordSession(s);
    }

    final book = await db.books.findById('b1');
    expect(book!.totalReadingSeconds, 3900);

    final totals = await db.stats.getOverallTotals();
    expect(totals.totalSeconds, 3900);
    expect(totals.totalPages, 55);
    expect(totals.totalWords, 13500);

    final summaries = await db.stats.getDailySummaries(
      startDate: '2026-12-23',
      endDate: '2026-12-26',
    );
    expect(summaries.length, 3);

    final streaks = await db.stats.calculateStreaks(
      referenceDate: DateTime(2026, 12, 26),
    );
    expect(streaks.currentStreakDays, 3);
    expect(streaks.longestStreakDays, 3);
    expect(streaks.totalReadingDays, 3);
  });

  test('SettingsRepository persists typed key-values and custom reader themes', () async {
    await db.settings.setString('app_theme_mode', 'amoled');
    await db.settings.setInt('daily_goal_minutes', 30);
    await db.settings.setDouble('reader_font_size', 19.5);
    await db.settings.setBool('keep_screen_on', true);
    await db.settings.setJsonMap('tap_zones', {'top_left': 'prev_page'});

    expect(await db.settings.getString('app_theme_mode'), 'amoled');
    expect(await db.settings.getInt('daily_goal_minutes'), 30);
    expect(await db.settings.getDouble('reader_font_size'), 19.5);
    expect(await db.settings.getBool('keep_screen_on'), isTrue);
    expect((await db.settings.getJsonMap('tap_zones'))?['top_left'], 'prev_page');

    final now = DateTime(2026, 12, 26);
    await db.settings.upsertReaderTheme(
      ReaderThemePreset(
        id: 'custom_midnight',
        name: 'Custom Midnight',
        isBuiltIn: false,
        isDark: true,
        backgroundColor: 0xFF0B1020,
        textColor: 0xFFE2E8F0,
        linkColor: 0xFF38BDF8,
        createdAt: now,
        updatedAt: now,
      ),
    );

    expect((await db.settings.getReaderThemeById('custom_midnight'))?.name, 'Custom Midnight');
    await db.settings.deleteReaderTheme('custom_midnight');
    expect(await db.settings.getReaderThemeById('custom_midnight'), isNull);
  });
}
