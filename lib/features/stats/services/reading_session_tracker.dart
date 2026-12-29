import '../../../core/database/database.dart';
import '../../../core/models/reading_session.dart';

/// Tracks active reading time, pages turned, words read, and live WPM with
/// automatic idle-gap exclusion so unattended screens do not inflate stats.
class ReadingSessionTracker {
  ReadingSessionTracker({
    required this.bookId,
    this.idleThreshold = const Duration(minutes: 2),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    final now = _clock();
    _startedAt = now;
    _lastActivityAt = now;
  }

  final String bookId;
  final Duration idleThreshold;
  final DateTime Function() _clock;

  late DateTime _startedAt;
  late DateTime _lastActivityAt;
  int _accumulatedSeconds = 0;
  int _pagesRead = 0;
  int _wordsRead = 0;

  int get pagesRead => _pagesRead;
  int get wordsRead => _wordsRead;

  /// Records any user reading interaction (tap, scroll, TTS tick, auto-scroll tick).
  void recordActivity() {
    final now = _clock();
    final elapsed = now.difference(_lastActivityAt);
    if (elapsed > Duration.zero && elapsed <= idleThreshold) {
      _accumulatedSeconds += elapsed.inSeconds;
    }
    _lastActivityAt = now;
  }

  /// Records a page turn along with an optional word count read on that page.
  void recordPageTurn({int wordsOnPage = 240}) {
    recordActivity();
    _pagesRead += 1;
    if (wordsOnPage > 0) {
      _wordsRead += wordsOnPage;
    }
  }

  int get activeDurationSeconds {
    final now = _clock();
    final tail = now.difference(_lastActivityAt);
    final tailSecs =
        (tail > Duration.zero && tail <= idleThreshold) ? tail.inSeconds : 0;
    return _accumulatedSeconds + tailSecs;
  }

  double get liveWordsPerMinute {
    final secs = activeDurationSeconds;
    if (secs < 5 || _wordsRead <= 0) return 0.0;
    return _wordsRead / (secs / 60.0);
  }

  /// Persists the accumulated session to SQLite if meaningful (> 3s or >= 1 page)
  /// and resets counters so periodic flushes never double-count.
  Future<ReadingSession?> flushToDatabase(AppDatabase? db) async {
    recordActivity();
    final secs = _accumulatedSeconds;
    if (db == null || !db.isOpen || (secs < 3 && _pagesRead == 0)) return null;

    final now = _clock();
    final session = ReadingSession(
      id: 'rs_${now.microsecondsSinceEpoch}',
      bookId: bookId,
      startedAt: _startedAt,
      endedAt: now,
      durationSeconds: secs > 0 ? secs : 5,
      pagesRead: _pagesRead,
      wordsRead: _wordsRead,
      sessionDate: ReadingSession.formatSessionDate(now),
    );

    await db.stats.recordSession(session);

    // Reset slice counters for subsequent periodic flushes.
    _startedAt = now;
    _lastActivityAt = now;
    _accumulatedSeconds = 0;
    _pagesRead = 0;
    _wordsRead = 0;

    return session;
  }
}
