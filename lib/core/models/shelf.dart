class Shelf {
  const Shelf({
    required this.id,
    required this.name,
    required this.createdAt,
    this.iconName,
    this.colorValue,
    this.isPrivate = false,
    this.sortOrder = 0,
  });

  final String id;
  final String name;
  final String? iconName;
  final int? colorValue;
  final bool isPrivate;
  final int sortOrder;
  final DateTime createdAt;

  Shelf copyWith({
    String? id,
    String? name,
    String? iconName,
    int? colorValue,
    bool? isPrivate,
    int? sortOrder,
    DateTime? createdAt,
  }) {
    return Shelf(
      id: id ?? this.id,
      name: name ?? this.name,
      iconName: iconName ?? this.iconName,
      colorValue: colorValue ?? this.colorValue,
      isPrivate: isPrivate ?? this.isPrivate,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'name': name,
      'icon_name': iconName,
      'color_value': colorValue,
      'is_private': isPrivate ? 1 : 0,
      'sort_order': sortOrder,
      'created_at': createdAt.millisecondsSinceEpoch,
    };
  }

  factory Shelf.fromMap(Map<String, Object?> map) {
    return Shelf(
      id: map['id']! as String,
      name: map['name']! as String,
      iconName: map['icon_name'] as String?,
      colorValue: map['color_value'] as int?,
      isPrivate: ((map['is_private'] as int?) ?? 0) == 1,
      sortOrder: (map['sort_order'] as int?) ?? 0,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at']! as int),
    );
  }
}

class BookTag {
  const BookTag({
    required this.id,
    required this.name,
    this.colorValue,
  });

  final String id;
  final String name;
  final int? colorValue;

  BookTag copyWith({
    String? id,
    String? name,
    int? colorValue,
  }) {
    return BookTag(
      id: id ?? this.id,
      name: name ?? this.name,
      colorValue: colorValue ?? this.colorValue,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'name': name,
      'color_value': colorValue,
    };
  }

  factory BookTag.fromMap(Map<String, Object?> map) {
    return BookTag(
      id: map['id']! as String,
      name: map['name']! as String,
      colorValue: map['color_value'] as int?,
    );
  }
}
