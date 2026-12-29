import 'package:sqflite/sqflite.dart';

import '../../models/shelf.dart';

class ShelfRepository {
  ShelfRepository(this._db);

  final Database _db;

  /// Inserts a new shelf or updates an existing shelf in place by [Shelf.id].
  ///
  /// Uses `UPDATE` before `INSERT` instead of `INSERT OR REPLACE` so updating
  /// or renaming a shelf never triggers `ON DELETE CASCADE` on `book_shelves`.
  Future<void> upsertShelf(Shelf shelf) async {
    final map = shelf.toMap();
    final updated = await _db.update(
      'shelves',
      map,
      where: 'id = ?',
      whereArgs: [shelf.id],
    );
    if (updated == 0) {
      await _db.insert(
        'shelves',
        map,
        conflictAlgorithm: ConflictAlgorithm.abort,
      );
    }
  }

  Future<Shelf?> findShelfByNameIgnoreCase(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    final rows = await _db.query(
      'shelves',
      where: 'LOWER(name) = LOWER(?)',
      whereArgs: [trimmed],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Shelf.fromMap(rows.first);
  }

  Future<List<Shelf>> getAllShelves({bool includePrivate = false}) async {
    final rows = await _db.query(
      'shelves',
      where: includePrivate ? null : 'is_private = 0',
      orderBy: 'sort_order ASC, LOWER(name) ASC',
    );
    return rows.map(Shelf.fromMap).toList();
  }

  Future<void> deleteShelf(String shelfId) async {
    await _db.delete('shelves', where: 'id = ?', whereArgs: [shelfId]);
  }

  Future<void> addBookToShelf({
    required String bookId,
    required String shelfId,
    DateTime? addedAt,
  }) async {
    await _db.insert(
      'book_shelves',
      {
        'book_id': bookId,
        'shelf_id': shelfId,
        'added_at': (addedAt ?? DateTime.now()).millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> removeBookFromShelf({
    required String bookId,
    required String shelfId,
  }) async {
    await _db.delete(
      'book_shelves',
      where: 'book_id = ? AND shelf_id = ?',
      whereArgs: [bookId, shelfId],
    );
  }

  Future<List<Shelf>> getShelvesForBook(String bookId) async {
    final rows = await _db.rawQuery(
      '''
      SELECT s.*
      FROM shelves s
      INNER JOIN book_shelves bs ON bs.shelf_id = s.id
      WHERE bs.book_id = ?
      ORDER BY s.sort_order ASC, LOWER(s.name) ASC
      ''',
      [bookId],
    );
    return rows.map(Shelf.fromMap).toList();
  }

  Future<Map<String, int>> getShelfBookCounts() async {
    final rows = await _db.rawQuery(
      '''
      SELECT shelf_id, COUNT(*) AS cnt
      FROM book_shelves
      GROUP BY shelf_id
      ''',
    );
    return {
      for (final row in rows)
        row['shelf_id']! as String: (row['cnt'] as int?) ?? 0,
    };
  }

  Future<void> upsertTag(BookTag tag) async {
    final map = tag.toMap();
    final updated = await _db.update(
      'tags',
      map,
      where: 'id = ?',
      whereArgs: [tag.id],
    );
    if (updated == 0) {
      await _db.insert(
        'tags',
        map,
        conflictAlgorithm: ConflictAlgorithm.abort,
      );
    }
  }

  Future<List<BookTag>> getAllTags() async {
    final rows = await _db.query('tags', orderBy: 'LOWER(name) ASC');
    return rows.map(BookTag.fromMap).toList();
  }

  Future<void> deleteTag(String tagId) async {
    await _db.delete('tags', where: 'id = ?', whereArgs: [tagId]);
  }

  Future<void> addTagToBook({
    required String bookId,
    required String tagId,
  }) async {
    await _db.insert(
      'book_tags',
      {'book_id': bookId, 'tag_id': tagId},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> removeTagFromBook({
    required String bookId,
    required String tagId,
  }) async {
    await _db.delete(
      'book_tags',
      where: 'book_id = ? AND tag_id = ?',
      whereArgs: [bookId, tagId],
    );
  }

  Future<List<BookTag>> getTagsForBook(String bookId) async {
    final rows = await _db.rawQuery(
      '''
      SELECT t.*
      FROM tags t
      INNER JOIN book_tags bt ON bt.tag_id = t.id
      WHERE bt.book_id = ?
      ORDER BY LOWER(t.name) ASC
      ''',
      [bookId],
    );
    return rows.map(BookTag.fromMap).toList();
  }
}
