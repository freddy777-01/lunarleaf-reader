class ReaderThemePreset {
  const ReaderThemePreset({
    required this.id,
    required this.name,
    required this.backgroundColor,
    required this.textColor,
    required this.linkColor,
    required this.createdAt,
    required this.updatedAt,
    this.isBuiltIn = false,
    this.isDark = false,
    this.backgroundImagePath,
    this.fontFamily = 'Serif',
    this.fontSize = 18.0,
    this.lineHeight = 1.5,
    this.paragraphSpacing = 12.0,
    this.marginHorizontal = 20.0,
    this.marginVertical = 24.0,
    this.blueLightFilter = 0.0,
  });

  final String id;
  final String name;
  final bool isBuiltIn;
  final bool isDark;
  final int backgroundColor;
  final int textColor;
  final int linkColor;
  final String? backgroundImagePath;
  final String fontFamily;
  final double fontSize;
  final double lineHeight;
  final double paragraphSpacing;
  final double marginHorizontal;
  final double marginVertical;
  final double blueLightFilter;
  final DateTime createdAt;
  final DateTime updatedAt;

  ReaderThemePreset copyWith({
    String? id,
    String? name,
    bool? isBuiltIn,
    bool? isDark,
    int? backgroundColor,
    int? textColor,
    int? linkColor,
    String? backgroundImagePath,
    String? fontFamily,
    double? fontSize,
    double? lineHeight,
    double? paragraphSpacing,
    double? marginHorizontal,
    double? marginVertical,
    double? blueLightFilter,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return ReaderThemePreset(
      id: id ?? this.id,
      name: name ?? this.name,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
      isDark: isDark ?? this.isDark,
      backgroundColor: backgroundColor ?? this.backgroundColor,
      textColor: textColor ?? this.textColor,
      linkColor: linkColor ?? this.linkColor,
      backgroundImagePath: backgroundImagePath ?? this.backgroundImagePath,
      fontFamily: fontFamily ?? this.fontFamily,
      fontSize: fontSize ?? this.fontSize,
      lineHeight: lineHeight ?? this.lineHeight,
      paragraphSpacing: paragraphSpacing ?? this.paragraphSpacing,
      marginHorizontal: marginHorizontal ?? this.marginHorizontal,
      marginVertical: marginVertical ?? this.marginVertical,
      blueLightFilter: blueLightFilter ?? this.blueLightFilter,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'name': name,
      'is_built_in': isBuiltIn ? 1 : 0,
      'is_dark': isDark ? 1 : 0,
      'background_color': backgroundColor,
      'text_color': textColor,
      'link_color': linkColor,
      'background_image_path': backgroundImagePath,
      'font_family': fontFamily,
      'font_size': fontSize,
      'line_height': lineHeight,
      'paragraph_spacing': paragraphSpacing,
      'margin_horizontal': marginHorizontal,
      'margin_vertical': marginVertical,
      'blue_light_filter': blueLightFilter,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
    };
  }

  factory ReaderThemePreset.fromMap(Map<String, Object?> map) {
    return ReaderThemePreset(
      id: map['id']! as String,
      name: map['name']! as String,
      isBuiltIn: ((map['is_built_in'] as int?) ?? 0) == 1,
      isDark: ((map['is_dark'] as int?) ?? 0) == 1,
      backgroundColor: map['background_color']! as int,
      textColor: map['text_color']! as int,
      linkColor: map['link_color']! as int,
      backgroundImagePath: map['background_image_path'] as String?,
      fontFamily: (map['font_family'] as String?) ?? 'Serif',
      fontSize: (map['font_size'] as num?)?.toDouble() ?? 18.0,
      lineHeight: (map['line_height'] as num?)?.toDouble() ?? 1.5,
      paragraphSpacing: (map['paragraph_spacing'] as num?)?.toDouble() ?? 12.0,
      marginHorizontal: (map['margin_horizontal'] as num?)?.toDouble() ?? 20.0,
      marginVertical: (map['margin_vertical'] as num?)?.toDouble() ?? 24.0,
      blueLightFilter: (map['blue_light_filter'] as num?)?.toDouble() ?? 0.0,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at']! as int),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at']! as int),
    );
  }
}
