enum BookFormat {
  epub,
  txt,
  pdf,
  cbz,
  cbr,
  fb2,
  html,
  md,
  rtf,
  mobi,
  azw3,
  docx,
  odt,
  unknown;

  static BookFormat fromExtension(String ext) {
    final normalized = ext.toLowerCase().replaceFirst('.', '').trim();
    return BookFormat.values.firstWhere(
      (f) => f.name == normalized,
      orElse: () => BookFormat.unknown,
    );
  }
}

enum ReadingStatus {
  unread,
  reading,
  finished;

  static ReadingStatus fromName(String? value) {
    return ReadingStatus.values.firstWhere(
      (s) => s.name == value,
      orElse: () => ReadingStatus.unread,
    );
  }
}

class Book {
  const Book({
    required this.id,
    required this.title,
    required this.filePath,
    required this.fileName,
    required this.fileFormat,
    required this.addedAt,
    required this.updatedAt,
    this.author = '',
    this.series,
    this.seriesIndex,
    this.description,
    this.publisher,
    this.language,
    this.isbn,
    this.fileSizeBytes = 0,
    this.fileHash,
    this.coverPath,
    this.rating = 0.0,
    this.isFavorite = false,
    this.isHidden = false,
    this.readingStatus = ReadingStatus.unread,
    this.progress = 0.0,
    this.currentChapterIndex = 0,
    this.currentChapterTitle,
    this.currentPage = 0,
    this.totalPages = 0,
    this.locatorJson,
    this.totalReadingSeconds = 0,
    this.lastReadAt,
    this.finishedAt,
  });

  final String id;
  final String title;
  final String author;
  final String? series;
  final double? seriesIndex;
  final String? description;
  final String? publisher;
  final String? language;
  final String? isbn;
  final String filePath;
  final String fileName;
  final BookFormat fileFormat;
  final int fileSizeBytes;
  final String? fileHash;
  final String? coverPath;
  final double rating;
  final bool isFavorite;
  final bool isHidden;
  final ReadingStatus readingStatus;
  final double progress;
  final int currentChapterIndex;
  final String? currentChapterTitle;
  final int currentPage;
  final int totalPages;
  final String? locatorJson;
  final int totalReadingSeconds;
  final DateTime addedAt;
  final DateTime? lastReadAt;
  final DateTime? finishedAt;
  final DateTime updatedAt;

  Book copyWith({
    String? id,
    String? title,
    String? author,
    String? series,
    double? seriesIndex,
    String? description,
    String? publisher,
    String? language,
    String? isbn,
    String? filePath,
    String? fileName,
    BookFormat? fileFormat,
    int? fileSizeBytes,
    String? fileHash,
    String? coverPath,
    double? rating,
    bool? isFavorite,
    bool? isHidden,
    ReadingStatus? readingStatus,
    double? progress,
    int? currentChapterIndex,
    String? currentChapterTitle,
    int? currentPage,
    int? totalPages,
    String? locatorJson,
    int? totalReadingSeconds,
    DateTime? addedAt,
    DateTime? lastReadAt,
    DateTime? finishedAt,
    bool clearFinishedAt = false,
    DateTime? updatedAt,
  }) {
    return Book(
      id: id ?? this.id,
      title: title ?? this.title,
      author: author ?? this.author,
      series: series ?? this.series,
      seriesIndex: seriesIndex ?? this.seriesIndex,
      description: description ?? this.description,
      publisher: publisher ?? this.publisher,
      language: language ?? this.language,
      isbn: isbn ?? this.isbn,
      filePath: filePath ?? this.filePath,
      fileName: fileName ?? this.fileName,
      fileFormat: fileFormat ?? this.fileFormat,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      fileHash: fileHash ?? this.fileHash,
      coverPath: coverPath ?? this.coverPath,
      rating: rating ?? this.rating,
      isFavorite: isFavorite ?? this.isFavorite,
      isHidden: isHidden ?? this.isHidden,
      readingStatus: readingStatus ?? this.readingStatus,
      progress: progress ?? this.progress,
      currentChapterIndex: currentChapterIndex ?? this.currentChapterIndex,
      currentChapterTitle: currentChapterTitle ?? this.currentChapterTitle,
      currentPage: currentPage ?? this.currentPage,
      totalPages: totalPages ?? this.totalPages,
      locatorJson: locatorJson ?? this.locatorJson,
      totalReadingSeconds: totalReadingSeconds ?? this.totalReadingSeconds,
      addedAt: addedAt ?? this.addedAt,
      lastReadAt: lastReadAt ?? this.lastReadAt,
      finishedAt: clearFinishedAt ? null : (finishedAt ?? this.finishedAt),
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'title': title,
      'author': author,
      'series': series,
      'series_index': seriesIndex,
      'description': description,
      'publisher': publisher,
      'language': language,
      'isbn': isbn,
      'file_path': filePath,
      'file_name': fileName,
      'file_format': fileFormat.name,
      'file_size_bytes': fileSizeBytes,
      'file_hash': fileHash,
      'cover_path': coverPath,
      'rating': rating,
      'is_favorite': isFavorite ? 1 : 0,
      'is_hidden': isHidden ? 1 : 0,
      'reading_status': readingStatus.name,
      'progress': progress,
      'current_chapter_index': currentChapterIndex,
      'current_chapter_title': currentChapterTitle,
      'current_page': currentPage,
      'total_pages': totalPages,
      'locator_json': locatorJson,
      'total_reading_seconds': totalReadingSeconds,
      'added_at': addedAt.millisecondsSinceEpoch,
      'last_read_at': lastReadAt?.millisecondsSinceEpoch,
      'finished_at': finishedAt?.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
    };
  }

  factory Book.fromMap(Map<String, Object?> map) {
    return Book(
      id: map['id']! as String,
      title: map['title']! as String,
      author: (map['author'] as String?) ?? '',
      series: map['series'] as String?,
      seriesIndex: (map['series_index'] as num?)?.toDouble(),
      description: map['description'] as String?,
      publisher: map['publisher'] as String?,
      language: map['language'] as String?,
      isbn: map['isbn'] as String?,
      filePath: map['file_path']! as String,
      fileName: map['file_name']! as String,
      fileFormat: BookFormat.fromExtension((map['file_format'] as String?) ?? ''),
      fileSizeBytes: (map['file_size_bytes'] as int?) ?? 0,
      fileHash: map['file_hash'] as String?,
      coverPath: map['cover_path'] as String?,
      rating: (map['rating'] as num?)?.toDouble() ?? 0.0,
      isFavorite: ((map['is_favorite'] as int?) ?? 0) == 1,
      isHidden: ((map['is_hidden'] as int?) ?? 0) == 1,
      readingStatus: ReadingStatus.fromName(map['reading_status'] as String?),
      progress: (map['progress'] as num?)?.toDouble() ?? 0.0,
      currentChapterIndex: (map['current_chapter_index'] as int?) ?? 0,
      currentChapterTitle: map['current_chapter_title'] as String?,
      currentPage: (map['current_page'] as int?) ?? 0,
      totalPages: (map['total_pages'] as int?) ?? 0,
      locatorJson: map['locator_json'] as String?,
      totalReadingSeconds: (map['total_reading_seconds'] as int?) ?? 0,
      addedAt: DateTime.fromMillisecondsSinceEpoch(map['added_at']! as int),
      lastReadAt: map['last_read_at'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(map['last_read_at']! as int),
      finishedAt: map['finished_at'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(map['finished_at']! as int),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at']! as int),
    );
  }
}
