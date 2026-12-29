class Bookmark {
  const Bookmark({
    required this.id,
    required this.bookId,
    required this.title,
    required this.createdAt,
    this.chapterIndex = 0,
    this.chapterTitle,
    this.pageNumber = 0,
    this.progress = 0.0,
    this.locatorJson,
    this.snippet,
    this.note,
  });

  final String id;
  final String bookId;
  final String title;
  final int chapterIndex;
  final String? chapterTitle;
  final int pageNumber;
  final double progress;
  final String? locatorJson;
  final String? snippet;
  final String? note;
  final DateTime createdAt;

  Bookmark copyWith({
    String? id,
    String? bookId,
    String? title,
    int? chapterIndex,
    String? chapterTitle,
    int? pageNumber,
    double? progress,
    String? locatorJson,
    String? snippet,
    String? note,
    DateTime? createdAt,
  }) {
    return Bookmark(
      id: id ?? this.id,
      bookId: bookId ?? this.bookId,
      title: title ?? this.title,
      chapterIndex: chapterIndex ?? this.chapterIndex,
      chapterTitle: chapterTitle ?? this.chapterTitle,
      pageNumber: pageNumber ?? this.pageNumber,
      progress: progress ?? this.progress,
      locatorJson: locatorJson ?? this.locatorJson,
      snippet: snippet ?? this.snippet,
      note: note ?? this.note,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'book_id': bookId,
      'title': title,
      'chapter_index': chapterIndex,
      'chapter_title': chapterTitle,
      'page_number': pageNumber,
      'progress': progress,
      'locator_json': locatorJson,
      'snippet': snippet,
      'note': note,
      'created_at': createdAt.millisecondsSinceEpoch,
    };
  }

  factory Bookmark.fromMap(Map<String, Object?> map) {
    return Bookmark(
      id: map['id']! as String,
      bookId: map['book_id']! as String,
      title: map['title']! as String,
      chapterIndex: (map['chapter_index'] as int?) ?? 0,
      chapterTitle: map['chapter_title'] as String?,
      pageNumber: (map['page_number'] as int?) ?? 0,
      progress: (map['progress'] as num?)?.toDouble() ?? 0.0,
      locatorJson: map['locator_json'] as String?,
      snippet: map['snippet'] as String?,
      note: map['note'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at']! as int),
    );
  }
}
