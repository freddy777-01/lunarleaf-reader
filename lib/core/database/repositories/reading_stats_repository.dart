import 'package:sqflite/sqflite.dart';

import '../../models/reading_session.dart';

class ReadingStreakStats {
  const ReadingStreakStats({
    required this.currentStreakDays,
    required this.longestStreakDays,
    required this.totalReadingDays,
  });

  final int currentStreakDays;
  final int longestStreakDays;
  final int totalReadingDays;
}

class OverallReadingTotals {
  const OverallReadingTotals({
    required this.totalSeconds,
    required this.totalPages,
    required this.totalWords,
    required this.sessionCount,
  });

  final int totalSeconds;
  final int totalPages;
  final int totalWords;
  final int sessionCount;

  double get averageWordsPerMinute {
    if (totalSeconds <= 0) return 0;
    return totalWords / (totalSeconds / 60.0);
  }
}

class ReadingStatsRepository {
  ReadingStatsRepository(this._db);

  final Database _db;

  /// Records a reading session and atomically increments the book's total reading seconds.
  Future<void> recordSession(ReadingSession session) async {
    await _db.transaction((txn) async {
      await txn.insert(
        'reading_sessions',
        session.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.rawUpdate(
        '''
        UPDATE books
        SET total_reading_seconds = total_reading_seconds + ?,
            last_read_at = CASE
              WHEN last_read_at IS NULL OR last_read_at < ? THEN ?
              ELSE last_read_at
            END,
            updated_at = ?
        WHERE id = ?
        ''',
        [
          session.durationSeconds,
          session.endedAt.millisecondsSinceEpoch,
          session.endedAt.millisecondsSinceEpoch,
          DateTime.now().millisecondsSinceEpoch,
          session.bookId,
        ],
      );
    });
  }

  Future<List<ReadingSession>> getSessionsForBook(String bookId) async {
    final rows = await _db.query(
      'reading_sessions',
      where: 'book_id = ?',
      whereArgs: [bookId],
      orderBy: 'started_at DESC',
    );
    return rows.map(ReadingSession.fromMap).toList();
  }

  Future<List<DailyReadingSummary>> getDailySummaries({
    String? startDate,
    String? endDate,
  }) async {
    final conditions = <String>[];
    final args = <Object?>[];
    if (startDate != null) {
      conditions.add('session_date >= ?');
      args.add(startDate);
    }
    if (endDate != null) {
      conditions.add('session_date <= ?');
      args.add(endDate);
    }
    final whereClause = conditions.isEmpty ? '' : 'WHERE ${conditions.join(' AND ')}';

    final rows = await _db.rawQuery(
      '''
      SELECT
        session_date,
        SUM(duration_seconds) AS total_seconds,
        SUM(pages_read) AS total_pages,
        SUM(words_read) AS total_words,
        COUNT(*) AS session_count
      FROM reading_sessions
      $whereClause
      GROUP BY session_date
      ORDER BY session_date ASC
      ''',
      args,
    );
    return rows.map(DailyReadingSummary.fromMap).toList();
  }

  Future<OverallReadingTotals> getOverallTotals() async {
    final rows = await _db.rawQuery(
      '''
      SELECT
        COALESCE(SUM(duration_seconds), 0) AS total_seconds,
        COALESCE(SUM(pages_read), 0) AS total_pages,
        COALESCE(SUM(words_read), 0) AS total_words,
        COUNT(*) AS session_count
      FROM reading_sessions
      ''',
    );
    final row = rows.first;
    return OverallReadingTotals(
      totalSeconds: (row['total_seconds'] as int?) ?? 0,
      totalPages: (row['total_pages'] as int?) ?? 0,
      totalWords: (row['total_words'] as int?) ?? 0,
      sessionCount: (row['session_count'] as int?) ?? 0,
    );
  }

  Future<ReadingStreakStats> calculateStreaks({DateTime? referenceDate}) async {
    final rows = await _db.rawQuery(
      '''
      SELECT DISTINCT session_date
      FROM reading_sessions
      WHERE duration_seconds > 0
      ORDER BY session_date ASC
      ''',
    );
    if (rows.isEmpty) {
      return const ReadingStreakStats(
        currentStreakDays: 0,
        longestStreakDays: 0,
        totalReadingDays: 0,
      );
    }

    final dates = rows
        .map((r) => DateTime.parse(r['session_date']! as String))
        .toList();

    var longest = 1;
    var running = 1;
    for (var i = 1; i < dates.length; i++) {
      final diff = dates[i].difference(dates[i - 1]).inDays;
      if (diff == 1) {
        running += 1;
        if (running > longest) longest = running;
      } else if (diff > 1) {
        running = 1;
      }
    }

    final ref = referenceDate ?? DateTime.now();
    final today = DateTime(ref.year, ref.month, ref.day);
    final lastDate = dates.last;
    final daysSinceLast = today.difference(lastDate).inDays;

    var current = 0;
    if (daysSinceLast <= 1 && daysSinceLast >= 0) {
      current = 1;
      for (var i = dates.length - 1; i > 0; i--) {
        if (dates[i].difference(dates[i - 1]).inDays == 1) {
          current += 1;
        } else {
          break;
        }
      }
    }

    return ReadingStreakStats(
      currentStreakDays: current,
      longestStreakDays: longest,
      totalReadingDays: dates.length,
    );
  }
}
