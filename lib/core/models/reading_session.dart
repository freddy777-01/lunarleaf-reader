class ReadingSession {
  const ReadingSession({
    required this.id,
    required this.bookId,
    required this.startedAt,
    required this.endedAt,
    required this.durationSeconds,
    required this.sessionDate,
    this.pagesRead = 0,
    this.wordsRead = 0,
  });

  final String id;
  final String bookId;
  final DateTime startedAt;
  final DateTime endedAt;
  final int durationSeconds;
  final int pagesRead;
  final int wordsRead;

  /// Calendar date in `YYYY-MM-DD` format for fast heatmap and streak queries.
  final String sessionDate;

  static String formatSessionDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'book_id': bookId,
      'started_at': startedAt.millisecondsSinceEpoch,
      'ended_at': endedAt.millisecondsSinceEpoch,
      'duration_seconds': durationSeconds,
      'pages_read': pagesRead,
      'words_read': wordsRead,
      'session_date': sessionDate,
    };
  }

  factory ReadingSession.fromMap(Map<String, Object?> map) {
    return ReadingSession(
      id: map['id']! as String,
      bookId: map['book_id']! as String,
      startedAt: DateTime.fromMillisecondsSinceEpoch(map['started_at']! as int),
      endedAt: DateTime.fromMillisecondsSinceEpoch(map['ended_at']! as int),
      durationSeconds: (map['duration_seconds'] as int?) ?? 0,
      pagesRead: (map['pages_read'] as int?) ?? 0,
      wordsRead: (map['words_read'] as int?) ?? 0,
      sessionDate: map['session_date']! as String,
    );
  }
}

class DailyReadingSummary {
  const DailyReadingSummary({
    required this.sessionDate,
    required this.totalSeconds,
    required this.totalPages,
    required this.totalWords,
    required this.sessionCount,
  });

  final String sessionDate;
  final int totalSeconds;
  final int totalPages;
  final int totalWords;
  final int sessionCount;

  double get wordsPerMinute {
    if (totalSeconds <= 0) return 0;
    return totalWords / (totalSeconds / 60.0);
  }

  factory DailyReadingSummary.fromMap(Map<String, Object?> map) {
    return DailyReadingSummary(
      sessionDate: map['session_date']! as String,
      totalSeconds: (map['total_seconds'] as int?) ?? 0,
      totalPages: (map['total_pages'] as int?) ?? 0,
      totalWords: (map['total_words'] as int?) ?? 0,
      sessionCount: (map['session_count'] as int?) ?? 0,
    );
  }
}
