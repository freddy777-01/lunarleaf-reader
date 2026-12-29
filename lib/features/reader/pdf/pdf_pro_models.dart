import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Color filter modes for comfortable day, sepia, eye-care, and night PDF reading.
enum PdfColorMode {
  original('original', 'Original'),
  sepia('sepia', 'Sepia'),
  eyeCareGreen('green', 'Eye-Care Green'),
  darkInvert('dark', 'Dark Invert'),
  amoledDark('amoled', 'AMOLED Dark');

  const PdfColorMode(this.id, this.label);
  final String id;
  final String label;

  static PdfColorMode fromId(String? id) => PdfColorMode.values.firstWhere(
        (m) => m.id == id,
        orElse: () => PdfColorMode.original,
      );

  ColorFilter? get colorFilter => switch (this) {
        PdfColorMode.original => null,
        PdfColorMode.sepia => const ColorFilter.matrix(<double>[
            0.96, 0.0, 0.0, 0, 0,
            0.0, 0.91, 0.0, 0, 0,
            0.0, 0.0, 0.80, 0, 0,
            0, 0, 0, 1, 0,
          ]),
        PdfColorMode.eyeCareGreen => const ColorFilter.matrix(<double>[
            0.80, 0.0, 0.0, 0, 0,
            0.0, 0.92, 0.0, 0, 0,
            0.0, 0.0, 0.81, 0, 0,
            0, 0, 0, 1, 0,
          ]),
        // Warm matte charcoal (#1F1E1C) background with soft parchment-gray (#D0CBC1) ink
        PdfColorMode.darkInvert => const ColorFilter.matrix(<double>[
            -0.694, 0, 0, 0, 208,
            0, -0.678, 0, 0, 203,
            0, 0, -0.647, 0, 193,
            0, 0, 0, 1, 0,
          ]),
        // True OLED black (#000000) background with gentle warm-gray (#C2BDB3) ink
        PdfColorMode.amoledDark => const ColorFilter.matrix(<double>[
            -0.76, 0, 0, 0, 194,
            0, -0.74, 0, 0, 189,
            0, 0, -0.70, 0, 179,
            0, 0, 0, 1, 0,
          ]),
      };
}

/// Fractional margin cropping (`0.0` to `0.35`) supporting uniform and Odd/Even pages.
class PdfMarginCrop {
  const PdfMarginCrop({
    this.left = 0.0,
    this.right = 0.0,
    this.top = 0.0,
    this.bottom = 0.0,
    this.oddEvenSeparate = false,
    this.evenLeft = 0.0,
    this.evenRight = 0.0,
    this.evenTop = 0.0,
    this.evenBottom = 0.0,
  });

  final double left;
  final double right;
  final double top;
  final double bottom;
  final bool oddEvenSeparate;
  final double evenLeft;
  final double evenRight;
  final double evenTop;
  final double evenBottom;

  bool get isActive =>
      left > 0.005 ||
      right > 0.005 ||
      top > 0.005 ||
      bottom > 0.005 ||
      (oddEvenSeparate &&
          (evenLeft > 0.005 ||
              evenRight > 0.005 ||
              evenTop > 0.005 ||
              evenBottom > 0.005));

  ({double left, double right, double top, double bottom}) forPage(
    int pageNumber,
  ) {
    if (oddEvenSeparate && pageNumber.isEven) {
      return (
        left: evenLeft,
        right: evenRight,
        top: evenTop,
        bottom: evenBottom,
      );
    }
    return (left: left, right: right, top: top, bottom: bottom);
  }

  /// Computes a smart whitespace auto-crop from detected content bounds on a page,
  /// leaving a comfortable [safetyPadding] margin around text.
  static PdfMarginCrop fromContentBounds({
    required Rect contentBounds,
    required Size pageSize,
    double safetyPadding = 0.025,
  }) {
    if (pageSize.width <= 0 || pageSize.height <= 0 || contentBounds.isEmpty) {
      return const PdfMarginCrop();
    }
    final rawLeft = (contentBounds.left / pageSize.width) - safetyPadding;
    final rawRight =
        ((pageSize.width - contentBounds.right) / pageSize.width) -
            safetyPadding;
    final rawTop = (contentBounds.top / pageSize.height) - safetyPadding;
    final rawBottom =
        ((pageSize.height - contentBounds.bottom) / pageSize.height) -
            safetyPadding;

    return PdfMarginCrop(
      left: rawLeft.clamp(0.0, 0.30),
      right: rawRight.clamp(0.0, 0.30),
      top: rawTop.clamp(0.0, 0.30),
      bottom: rawBottom.clamp(0.0, 0.30),
    );
  }

  PdfMarginCrop copyWith({
    double? left,
    double? right,
    double? top,
    double? bottom,
    bool? oddEvenSeparate,
    double? evenLeft,
    double? evenRight,
    double? evenTop,
    double? evenBottom,
  }) {
    return PdfMarginCrop(
      left: left ?? this.left,
      right: right ?? this.right,
      top: top ?? this.top,
      bottom: bottom ?? this.bottom,
      oddEvenSeparate: oddEvenSeparate ?? this.oddEvenSeparate,
      evenLeft: evenLeft ?? this.evenLeft,
      evenRight: evenRight ?? this.evenRight,
      evenTop: evenTop ?? this.evenTop,
      evenBottom: evenBottom ?? this.evenBottom,
    );
  }

  Map<String, Object?> toJson() => {
        'left': left,
        'right': right,
        'top': top,
        'bottom': bottom,
        'oddEvenSeparate': oddEvenSeparate,
        'evenLeft': evenLeft,
        'evenRight': evenRight,
        'evenTop': evenTop,
        'evenBottom': evenBottom,
      };

  factory PdfMarginCrop.fromJson(Map<String, Object?> json) => PdfMarginCrop(
        left: (json['left'] as num?)?.toDouble() ?? 0.0,
        right: (json['right'] as num?)?.toDouble() ?? 0.0,
        top: (json['top'] as num?)?.toDouble() ?? 0.0,
        bottom: (json['bottom'] as num?)?.toDouble() ?? 0.0,
        oddEvenSeparate: (json['oddEvenSeparate'] as bool?) ?? false,
        evenLeft: (json['evenLeft'] as num?)?.toDouble() ?? 0.0,
        evenRight: (json['evenRight'] as num?)?.toDouble() ?? 0.0,
        evenTop: (json['evenTop'] as num?)?.toDouble() ?? 0.0,
        evenBottom: (json['evenBottom'] as num?)?.toDouble() ?? 0.0,
      );
}

enum PdfAnnotationTool {
  none('none', 'Pan / Read', Icons.pan_tool_alt_outlined),
  pen('pen', 'Ink Pen', Icons.draw_outlined),
  highlighter('highlighter', 'Highlighter', Icons.border_color_outlined),
  underline('underline', 'Underline', Icons.format_underlined),
  strikethrough('strikethrough', 'Strike', Icons.strikethrough_s),
  rectangle('rectangle', 'Rectangle', Icons.crop_square_rounded),
  circle('circle', 'Circle', Icons.circle_outlined),
  textBox('text_box', 'Text Box', Icons.text_fields_rounded),
  stickyNote('sticky_note', 'Sticky Note', Icons.sticky_note_2_outlined),
  formField('form_field', 'Form Fill', Icons.edit_note_rounded),
  eraser('eraser', 'Eraser', Icons.auto_fix_normal_outlined);

  const PdfAnnotationTool(this.id, this.label, this.icon);
  final String id;
  final String label;
  final IconData icon;

  static PdfAnnotationTool fromId(String? id) =>
      PdfAnnotationTool.values.firstWhere(
        (t) => t.id == id,
        orElse: () => PdfAnnotationTool.none,
      );
}

class PdfStrokeAnnotation {
  const PdfStrokeAnnotation({
    required this.id,
    required this.tool,
    required this.colorValue,
    required this.strokeWidth,
    required this.points,
  });

  final String id;
  final PdfAnnotationTool tool;
  final int colorValue;
  final double strokeWidth;

  /// Normalized page coordinates (0.0..1.0 on X and Y).
  final List<Offset> points;

  Map<String, Object?> toJson() => {
        'id': id,
        'tool': tool.id,
        'colorValue': colorValue,
        'strokeWidth': strokeWidth,
        'points': [
          for (final pt in points) [pt.dx, pt.dy],
        ],
      };

  factory PdfStrokeAnnotation.fromJson(Map<String, Object?> json) {
    final rawPoints = (json['points'] as List<dynamic>?) ?? const [];
    return PdfStrokeAnnotation(
      id: json['id']! as String,
      tool: PdfAnnotationTool.fromId(json['tool'] as String?),
      colorValue: json['colorValue']! as int,
      strokeWidth: (json['strokeWidth'] as num?)?.toDouble() ?? 3.0,
      points: [
        for (final item in rawPoints)
          if (item is List && item.length >= 2)
            Offset((item[0] as num).toDouble(), (item[1] as num).toDouble()),
      ],
    );
  }
}

class PdfShapeAnnotation {
  const PdfShapeAnnotation({
    required this.id,
    required this.tool,
    required this.colorValue,
    required this.strokeWidth,
    required this.start,
    required this.end,
  });

  final String id;
  final PdfAnnotationTool tool;
  final int colorValue;
  final double strokeWidth;
  final Offset start;
  final Offset end;

  Rect get normalizedRect => Rect.fromPoints(start, end);

  Map<String, Object?> toJson() => {
        'id': id,
        'tool': tool.id,
        'colorValue': colorValue,
        'strokeWidth': strokeWidth,
        'sx': start.dx,
        'sy': start.dy,
        'ex': end.dx,
        'ey': end.dy,
      };

  factory PdfShapeAnnotation.fromJson(Map<String, Object?> json) =>
      PdfShapeAnnotation(
        id: json['id']! as String,
        tool: PdfAnnotationTool.fromId(json['tool'] as String?),
        colorValue: json['colorValue']! as int,
        strokeWidth: (json['strokeWidth'] as num?)?.toDouble() ?? 2.5,
        start: Offset(
          (json['sx'] as num).toDouble(),
          (json['sy'] as num).toDouble(),
        ),
        end: Offset(
          (json['ex'] as num).toDouble(),
          (json['ey'] as num).toDouble(),
        ),
      );
}

class PdfNoteAnnotation {
  const PdfNoteAnnotation({
    required this.id,
    required this.position,
    required this.text,
    required this.colorValue,
    this.isTextBox = false,
    this.fontSize = 13.0,
  });

  final String id;
  final Offset position;
  final String text;
  final int colorValue;
  final bool isTextBox;
  final double fontSize;

  PdfNoteAnnotation copyWith({
    Offset? position,
    String? text,
    int? colorValue,
    bool? isTextBox,
    double? fontSize,
  }) =>
      PdfNoteAnnotation(
        id: id,
        position: position ?? this.position,
        text: text ?? this.text,
        colorValue: colorValue ?? this.colorValue,
        isTextBox: isTextBox ?? this.isTextBox,
        fontSize: fontSize ?? this.fontSize,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'x': position.dx,
        'y': position.dy,
        'text': text,
        'colorValue': colorValue,
        'isTextBox': isTextBox,
        'fontSize': fontSize,
      };

  factory PdfNoteAnnotation.fromJson(Map<String, Object?> json) =>
      PdfNoteAnnotation(
        id: json['id']! as String,
        position: Offset(
          (json['x'] as num).toDouble(),
          (json['y'] as num).toDouble(),
        ),
        text: (json['text'] as String?) ?? '',
        colorValue: (json['colorValue'] as int?) ?? 0xFFF59E0B,
        isTextBox: (json['isTextBox'] as bool?) ?? false,
        fontSize: (json['fontSize'] as num?)?.toDouble() ?? 13.0,
      );
}

class PdfFormFieldEntry {
  const PdfFormFieldEntry({
    required this.id,
    required this.position,
    required this.label,
    this.value = '',
    this.isCheckbox = false,
    this.checked = false,
  });

  final String id;
  final Offset position;
  final String label;
  final String value;
  final bool isCheckbox;
  final bool checked;

  PdfFormFieldEntry copyWith({
    String? label,
    String? value,
    bool? isCheckbox,
    bool? checked,
  }) =>
      PdfFormFieldEntry(
        id: id,
        position: position,
        label: label ?? this.label,
        value: value ?? this.value,
        isCheckbox: isCheckbox ?? this.isCheckbox,
        checked: checked ?? this.checked,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'x': position.dx,
        'y': position.dy,
        'label': label,
        'value': value,
        'isCheckbox': isCheckbox,
        'checked': checked,
      };

  factory PdfFormFieldEntry.fromJson(Map<String, Object?> json) =>
      PdfFormFieldEntry(
        id: json['id']! as String,
        position: Offset(
          (json['x'] as num).toDouble(),
          (json['y'] as num).toDouble(),
        ),
        label: (json['label'] as String?) ?? 'Field',
        value: (json['value'] as String?) ?? '',
        isCheckbox: (json['isCheckbox'] as bool?) ?? false,
        checked: (json['checked'] as bool?) ?? false,
      );
}

class PdfPageAnnotations {
  const PdfPageAnnotations({
    this.strokes = const [],
    this.shapes = const [],
    this.notes = const [],
    this.formFields = const [],
  });

  final List<PdfStrokeAnnotation> strokes;
  final List<PdfShapeAnnotation> shapes;
  final List<PdfNoteAnnotation> notes;
  final List<PdfFormFieldEntry> formFields;

  bool get isEmpty =>
      strokes.isEmpty && shapes.isEmpty && notes.isEmpty && formFields.isEmpty;

  int get totalCount =>
      strokes.length + shapes.length + notes.length + formFields.length;

  PdfPageAnnotations copyWith({
    List<PdfStrokeAnnotation>? strokes,
    List<PdfShapeAnnotation>? shapes,
    List<PdfNoteAnnotation>? notes,
    List<PdfFormFieldEntry>? formFields,
  }) =>
      PdfPageAnnotations(
        strokes: strokes ?? this.strokes,
        shapes: shapes ?? this.shapes,
        notes: notes ?? this.notes,
        formFields: formFields ?? this.formFields,
      );

  /// Erases the closest stroke, shape, note, or form field near [normalizedTap].
  PdfPageAnnotations eraseNear(Offset normalizedTap, {double radius = 0.045}) {
    final nextNotes = notes
        .where((n) => (n.position - normalizedTap).distance > radius)
        .toList();
    if (nextNotes.length != notes.length) return copyWith(notes: nextNotes);

    final nextForms = formFields
        .where((f) => (f.position - normalizedTap).distance > radius)
        .toList();
    if (nextForms.length != formFields.length) {
      return copyWith(formFields: nextForms);
    }

    final nextShapes = shapes.where((s) {
      final inflated = s.normalizedRect.inflate(radius);
      return !inflated.contains(normalizedTap);
    }).toList();
    if (nextShapes.length != shapes.length) return copyWith(shapes: nextShapes);

    final nextStrokes = strokes.where((st) {
      for (final pt in st.points) {
        if (math.sqrt(
              math.pow(pt.dx - normalizedTap.dx, 2) +
                  math.pow(pt.dy - normalizedTap.dy, 2),
            ) <=
            radius) {
          return false;
        }
      }
      return true;
    }).toList();
    return copyWith(strokes: nextStrokes);
  }

  Map<String, Object?> toJson() => {
        'strokes': [for (final s in strokes) s.toJson()],
        'shapes': [for (final s in shapes) s.toJson()],
        'notes': [for (final n in notes) n.toJson()],
        'formFields': [for (final f in formFields) f.toJson()],
      };

  factory PdfPageAnnotations.fromJson(Map<String, Object?> json) {
    List<T> parseList<T>(
      Object? raw,
      T Function(Map<String, Object?>) parser,
    ) {
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map((m) => parser(m.map((k, v) => MapEntry(k.toString(), v))))
          .toList();
    }

    return PdfPageAnnotations(
      strokes: parseList(json['strokes'], PdfStrokeAnnotation.fromJson),
      shapes: parseList(json['shapes'], PdfShapeAnnotation.fromJson),
      notes: parseList(json['notes'], PdfNoteAnnotation.fromJson),
      formFields: parseList(json['formFields'], PdfFormFieldEntry.fromJson),
    );
  }
}

/// Container for all PDF markup, crop settings, and color mode for one PDF book.
class PdfBookProState {
  const PdfBookProState({
    this.colorMode = PdfColorMode.original,
    this.crop = const PdfMarginCrop(),
    this.pages = const {},
  });

  static String storageKeyForBook(String bookId) => 'pdf_pro_state_$bookId';

  final PdfColorMode colorMode;
  final PdfMarginCrop crop;
  final Map<int, PdfPageAnnotations> pages;

  PdfPageAnnotations annotationsForPage(int pageNumber) =>
      pages[pageNumber] ?? const PdfPageAnnotations();

  PdfBookProState withPageAnnotations(
    int pageNumber,
    PdfPageAnnotations pageAnnotations,
  ) {
    final next = Map<int, PdfPageAnnotations>.from(pages);
    if (pageAnnotations.isEmpty) {
      next.remove(pageNumber);
    } else {
      next[pageNumber] = pageAnnotations;
    }
    return PdfBookProState(
      colorMode: colorMode,
      crop: crop,
      pages: next,
    );
  }

  PdfBookProState copyWith({
    PdfColorMode? colorMode,
    PdfMarginCrop? crop,
    Map<int, PdfPageAnnotations>? pages,
  }) =>
      PdfBookProState(
        colorMode: colorMode ?? this.colorMode,
        crop: crop ?? this.crop,
        pages: pages ?? this.pages,
      );

  Map<String, Object?> toJson() => {
        'colorMode': colorMode.id,
        'crop': crop.toJson(),
        'pages': {
          for (final entry in pages.entries)
            entry.key.toString(): entry.value.toJson(),
        },
      };

  factory PdfBookProState.fromJson(Map<String, Object?> json) {
    final rawCrop = json['crop'];
    final crop = rawCrop is Map
        ? PdfMarginCrop.fromJson(
            rawCrop.map((k, v) => MapEntry(k.toString(), v)),
          )
        : const PdfMarginCrop();

    final parsedPages = <int, PdfPageAnnotations>{};
    final rawPages = json['pages'];
    if (rawPages is Map) {
      rawPages.forEach((k, v) {
        final pageNum = int.tryParse(k.toString());
        if (pageNum != null && v is Map) {
          parsedPages[pageNum] = PdfPageAnnotations.fromJson(
            v.map((rk, rv) => MapEntry(rk.toString(), rv)),
          );
        }
      });
    }

    return PdfBookProState(
      colorMode: PdfColorMode.fromId(json['colorMode'] as String?),
      crop: crop,
      pages: parsedPages,
    );
  }
}
