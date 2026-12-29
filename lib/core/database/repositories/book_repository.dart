import 'package:sqflite/sqflite.dart';

import '../../models/book.dart';

enum BookSortBy {
  recent,
  addedDate,
  title,
  author,
  progress,
  fileSize,
}

class BookQueryFilter {
  const BookQueryFilter({
    this.searchQuery,
    this.status,
    this.format,
    this.shelfId,
    this.tagId,
    this.favoritesOnly = false,
    this.includeHidden = false,
    this.sortBy = BookSortBy.recent,
    this.ascending = false,
  });

  final String? searchQuery;
  final ReadingStatus? status;
  final BookFormat? format;
  final String? shelfId;
  final String? tagId;
  final bool favoritesOnly;
  final bool includeHidden;
  final BookSortBy sortBy;
  final bool ascending;
}

class BookRepository {
  BookRepository(this._db);

  final Database _db;

  Future<void> upsert(Book book) async {
    await _db.insert(
      'books',
      book.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Book?> findById(String id) async {
    final rows = await _db.query(
      'books',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Book.fromMap(rows.first);
  }

  Future<Book?> findByFilePath(String filePath) async {
    final rows = await _db.query(
      'books',
      where: 'file_path = ?',
      whereArgs: [filePath],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Book.fromMap(rows.first);
  }

  Future<Book?> findByFileHash(String fileHash) async {
    final rows = await _db.query(
      'books',
      where: 'file_hash = ?',
      whereArgs: [fileHash],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Book.fromMap(rows.first);
  }

  Future<Book?> getMostRecentlyRead({bool includeHidden = false}) async {
    final where = includeHidden
        ? 'last_read_at IS NOT NULL'
        : 'last_read_at IS NOT NULL AND is_hidden = 0';
    final rows = await _db.query(
      'books',
      where: where,
      orderBy: 'last_read_at DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Book.fromMap(rows.first);
  }

  Future<List<Book>> query([BookQueryFilter filter = const BookQueryFilter()]) async {
    final joins = <String>[];
    final conditions = <String>[];
    final args = <Object?>[];

    if (!filter.includeHidden) {
      conditions.add('b.is_hidden = 0');
    }
    if (filter.favoritesOnly) {
      conditions.add('b.is_favorite = 1');
    }
    if (filter.status != null) {
      conditions.add('b.reading_status = ?');
      args.add(filter.status!.name);
    }
    if (filter.format != null) {
      conditions.add('b.file_format = ?');
      args.add(filter.format!.name);
    }
    if (filter.shelfId != null) {
      joins.add('INNER JOIN book_shelves bs ON bs.book_id = b.id');
      conditions.add('bs.shelf_id = ?');
      args.add(filter.shelfId);
    }
    if (filter.tagId != null) {
      joins.add('INNER JOIN book_tags bt ON bt.book_id = b.id');
      conditions.add('bt.tag_id = ?');
      args.add(filter.tagId);
    }
    final q = filter.searchQuery?.trim();
    if (q != null && q.isNotEmpty) {
      final like = '%${q.toLowerCase()}%';
      conditions.add(
        '(LOWER(b.title) LIKE ? OR LOWER(b.author) LIKE ? OR '
        'LOWER(COALESCE(b.series, \'\')) LIKE ? OR LOWER(b.file_name) LIKE ?)',
      );
      args.addAll([like, like, like, like]);
    }

    final whereClause = conditions.isEmpty ? '' : 'WHERE ${conditions.join(' AND ')}';
    final direction = filter.ascending ? 'ASC' : 'DESC';
    final orderBy = switch (filter.sortBy) {
      BookSortBy.recent =>
        'COALESCE(b.last_read_at, b.added_at) $direction, b.added_at DESC',
      BookSortBy.addedDate => 'b.added_at $direction',
      BookSortBy.title => 'LOWER(b.title) $direction',
      BookSortBy.author => 'LOWER(b.author) $direction, LOWER(b.title) ASC',
      BookSortBy.progress => 'b.progress $direction, b.updated_at DESC',
      BookSortBy.fileSize => 'b.file_size_bytes $direction',
    };

    final sql = '''
      SELECT DISTINCT b.*
      FROM books b
      ${joins.join(' ')}
      $whereClause
      ORDER BY $orderBy
    ''';

    final rows = await _db.rawQuery(sql, args);
    return rows.map(Book.fromMap).toList();
  }

  Future<void> updateProgress({
    required String bookId,
    required double progress,
    required int currentChapterIndex,
    String? currentChapterTitle,
    int? currentPage,
    int? totalPages,
    String? locatorJson,
    DateTime? readAt,
  }) async {
    final now = readAt ?? DateTime.now();
    final clamped = progress.clamp(0.0, 1.0);
    final status = clamped >= 0.995
        ? ReadingStatus.finished
        : (clamped > 0 ? ReadingStatus.reading : ReadingStatus.unread);

    final updates = <String, Object?>{
      'progress': clamped,
      'current_chapter_index': currentChapterIndex,
      'current_chapter_title': currentChapterTitle,
      'reading_status': status.name,
      'last_read_at': now.millisecondsSinceEpoch,
      'updated_at': now.millisecondsSinceEpoch,
    };
    if (currentPage != null) updates['current_page'] = currentPage;
    if (totalPages != null) updates['total_pages'] = totalPages;
    if (locatorJson != null) updates['locator_json'] = locatorJson;
    if (status == ReadingStatus.finished) {
      updates['finished_at'] = now.millisecondsSinceEpoch;
    }

    await _db.update(
      'books',
      updates,
      where: 'id = ?',
      whereArgs: [bookId],
    );
  }

  Future<void> setFavorite(String bookId, {required bool isFavorite}) async {
    await _db.update(
      'books',
      {
        'is_favorite': isFavorite ? 1 : 0,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [bookId],
    );
  }

  Future<void> markStatusMany(
    List<String> bookIds,
    ReadingStatus status,
  ) async {
    if (bookIds.isEmpty) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final placeholders = List.filled(bookIds.length, '?').join(',');
    final progressValue = switch (status) {
      ReadingStatus.unread => 0.0,
      ReadingStatus.finished => 1.0,
      ReadingStatus.reading => null,
    };
    final finishedAt = status == ReadingStatus.finished ? nowMs : null;

    await _db.transaction((txn) async {
      await txn.rawUpdate(
        '''
        UPDATE books
        SET reading_status = ?,
            progress = COALESCE(?, progress),
            finished_at = ?,
            updated_at = ?
        WHERE id IN ($placeholders)
        ''',
        [status.name, progressValue, finishedAt, nowMs, ...bookIds],
      );
    });
  }

  Future<void> delete(String bookId) async {
    await _db.delete('books', where: 'id = ?', whereArgs: [bookId]);
  }

  Future<void> deleteMany(List<String> bookIds) async {
    if (bookIds.isEmpty) return;
    final placeholders = List.filled(bookIds.length, '?').join(',');
    await _db.delete(
      'books',
      where: 'id IN ($placeholders)',
      whereArgs: bookIds,
    );
  }

  Future<void> setHidden(String bookId, {required bool isHidden}) async {
    await _db.update(
      'books',
      {
        'is_hidden': isHidden ? 1 : 0,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [bookId],
    );
  }

  Future<void> setHiddenMany(
    List<String> bookIds, {
    required bool isHidden,
  }) async {
    if (bookIds.isEmpty) return;
    final placeholders = List.filled(bookIds.length, '?').join(',');
    await _db.rawUpdate(
      '''
      UPDATE books
      SET is_hidden = ?, updated_at = ?
      WHERE id IN ($placeholders)
      ''',
      [
        isHidden ? 1 : 0,
        DateTime.now().millisecondsSinceEpoch,
        ...bookIds,
      ],
    );
  }

  Future<List<Book>> getHiddenBooks() async {
    final rows = await _db.query(
      'books',
      where: 'is_hidden = 1',
      orderBy: 'COALESCE(last_read_at, updated_at) DESC',
    );
    return rows.map(Book.fromMap).toList();
  }

  Future<int> count({bool includeHidden = false}) async {
    final where = includeHidden ? '' : 'WHERE is_hidden = 0';
    final result = await _db.rawQuery('SELECT COUNT(*) AS cnt FROM books $where');
    return Sqflite.firstIntValue(result) ?? 0;
  }
}
