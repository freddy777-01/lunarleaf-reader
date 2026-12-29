enum HighlightStyle {
  highlight,
  underline,
  strikethrough,
  squiggly;

  static HighlightStyle fromName(String? value) {
    return HighlightStyle.values.firstWhere(
      (s) => s.name == value,
      orElse: () => HighlightStyle.highlight,
    );
  }
}

class Highlight {
  const Highlight({
    required this.id,
    required this.bookId,
    required this.selectedText,
    required this.colorValue,
    required this.createdAt,
    required this.updatedAt,
    this.chapterIndex = 0,
    this.chapterTitle,
    this.pageNumber = 0,
    this.note,
    this.style = HighlightStyle.highlight,
    this.startOffset = 0,
    this.endOffset = 0,
    this.locatorJson,
  });

  final String id;
  final String bookId;
  final int chapterIndex;
  final String? chapterTitle;
  final int pageNumber;
  final String selectedText;
  final String? note;
  final int colorValue;
  final HighlightStyle style;
  final int startOffset;
  final int endOffset;
  final String? locatorJson;
  final DateTime createdAt;
  final DateTime updatedAt;

  Highlight copyWith({
    String? id,
    String? bookId,
    int? chapterIndex,
    String? chapterTitle,
    int? pageNumber,
    String? selectedText,
    String? note,
    int? colorValue,
    HighlightStyle? style,
    int? startOffset,
    int? endOffset,
    String? locatorJson,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Highlight(
      id: id ?? this.id,
      bookId: bookId ?? this.bookId,
      chapterIndex: chapterIndex ?? this.chapterIndex,
      chapterTitle: chapterTitle ?? this.chapterTitle,
      pageNumber: pageNumber ?? this.pageNumber,
      selectedText: selectedText ?? this.selectedText,
      note: note ?? this.note,
      colorValue: colorValue ?? this.colorValue,
      style: style ?? this.style,
      startOffset: startOffset ?? this.startOffset,
      endOffset: endOffset ?? this.endOffset,
      locatorJson: locatorJson ?? this.locatorJson,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'book_id': bookId,
      'chapter_index': chapterIndex,
      'chapter_title': chapterTitle,
      'page_number': pageNumber,
      'selected_text': selectedText,
      'note': note,
      'color_value': colorValue,
      'style': style.name,
      'start_offset': startOffset,
      'end_offset': endOffset,
      'locator_json': locatorJson,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
    };
  }

  factory Highlight.fromMap(Map<String, Object?> map) {
    return Highlight(
      id: map['id']! as String,
      bookId: map['book_id']! as String,
      chapterIndex: (map['chapter_index'] as int?) ?? 0,
      chapterTitle: map['chapter_title'] as String?,
      pageNumber: (map['page_number'] as int?) ?? 0,
      selectedText: map['selected_text']! as String,
      note: map['note'] as String?,
      colorValue: map['color_value']! as int,
      style: HighlightStyle.fromName(map['style'] as String?),
      startOffset: (map['start_offset'] as int?) ?? 0,
      endOffset: (map['end_offset'] as int?) ?? 0,
      locatorJson: map['locator_json'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at']! as int),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at']! as int),
    );
  }
}
