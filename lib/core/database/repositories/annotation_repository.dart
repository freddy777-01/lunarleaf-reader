import 'package:sqflite/sqflite.dart';

import '../../models/bookmark.dart';
import '../../models/highlight.dart';

class AnnotationRepository {
  AnnotationRepository(this._db);

  final Database _db;

  Future<void> upsertBookmark(Bookmark bookmark) async {
    await _db.insert(
      'bookmarks',
      bookmark.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Bookmark>> getBookmarksForBook(String bookId) async {
    final rows = await _db.query(
      'bookmarks',
      where: 'book_id = ?',
      whereArgs: [bookId],
      orderBy: 'created_at DESC',
    );
    return rows.map(Bookmark.fromMap).toList();
  }

  Future<List<Bookmark>> getAllBookmarks() async {
    final rows = await _db.query('bookmarks', orderBy: 'created_at DESC');
    return rows.map(Bookmark.fromMap).toList();
  }

  Future<void> deleteBookmark(String bookmarkId) async {
    await _db.delete('bookmarks', where: 'id = ?', whereArgs: [bookmarkId]);
  }

  Future<void> upsertHighlight(Highlight highlight) async {
    await _db.insert(
      'highlights',
      highlight.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Highlight>> getHighlightsForBook(
    String bookId, {
    int? chapterIndex,
  }) async {
    final where = chapterIndex == null
        ? 'book_id = ?'
        : 'book_id = ? AND chapter_index = ?';
    final args = chapterIndex == null ? [bookId] : [bookId, chapterIndex];
    final rows = await _db.query(
      'highlights',
      where: where,
      whereArgs: args,
      orderBy: 'chapter_index ASC, start_offset ASC, created_at DESC',
    );
    return rows.map(Highlight.fromMap).toList();
  }

  Future<List<Highlight>> getAllHighlights({String? searchQuery}) async {
    final q = searchQuery?.trim();
    if (q == null || q.isEmpty) {
      final rows = await _db.query('highlights', orderBy: 'created_at DESC');
      return rows.map(Highlight.fromMap).toList();
    }

    final like = '%${q.toLowerCase()}%';
    final rows = await _db.query(
      'highlights',
      where: 'LOWER(selected_text) LIKE ? OR LOWER(COALESCE(note, \'\')) LIKE ?',
      whereArgs: [like, like],
      orderBy: 'created_at DESC',
    );
    return rows.map(Highlight.fromMap).toList();
  }

  Future<void> deleteHighlight(String highlightId) async {
    await _db.delete('highlights', where: 'id = ?', whereArgs: [highlightId]);
  }
}
