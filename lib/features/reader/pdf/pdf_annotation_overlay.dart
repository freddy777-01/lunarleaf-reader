import 'package:flutter/material.dart';

import 'pdf_pro_models.dart';

/// Renders and captures normalized PDF markup annotations (ink pen, highlighter,
/// underline, strikethrough, rectangle, circle, text box, sticky note, form fields,
/// and eraser) directly over a PDF page at any zoom level.
class PdfPageAnnotationOverlay extends StatefulWidget {
  const PdfPageAnnotationOverlay({
    super.key,
    required this.pageSize,
    required this.annotations,
    required this.activeTool,
    required this.activeColor,
    required this.strokeWidth,
    required this.onChanged,
    required this.onTapNoteOrTextBox,
    required this.onTapFormField,
  });

  final Size pageSize;
  final PdfPageAnnotations annotations;
  final PdfAnnotationTool activeTool;
  final Color activeColor;
  final double strokeWidth;
  final ValueChanged<PdfPageAnnotations> onChanged;
  final void Function(Offset normalizedPos, {PdfNoteAnnotation? existing})
      onTapNoteOrTextBox;
  final void Function(Offset normalizedPos, {PdfFormFieldEntry? existing})
      onTapFormField;

  @override
  State<PdfPageAnnotationOverlay> createState() =>
      _PdfPageAnnotationOverlayState();
}

class _PdfPageAnnotationOverlayState extends State<PdfPageAnnotationOverlay> {
  List<Offset>? _draftStrokePoints;
  Offset? _draftShapeStart;
  Offset? _draftShapeEnd;

  Offset _normalize(Offset local) {
    final w = widget.pageSize.width <= 0 ? 1.0 : widget.pageSize.width;
    final h = widget.pageSize.height <= 0 ? 1.0 : widget.pageSize.height;
    return Offset(
      (local.dx / w).clamp(0.0, 1.0),
      (local.dy / h).clamp(0.0, 1.0),
    );
  }

  bool get _isStrokeTool =>
      widget.activeTool == PdfAnnotationTool.pen ||
      widget.activeTool == PdfAnnotationTool.highlighter;

  bool get _isShapeTool =>
      widget.activeTool == PdfAnnotationTool.rectangle ||
      widget.activeTool == PdfAnnotationTool.circle ||
      widget.activeTool == PdfAnnotationTool.underline ||
      widget.activeTool == PdfAnnotationTool.strikethrough;

  void _handleTapUp(TapUpDetails details) {
    final norm = _normalize(details.localPosition);
    switch (widget.activeTool) {
      case PdfAnnotationTool.eraser:
        widget.onChanged(widget.annotations.eraseNear(norm));
      case PdfAnnotationTool.stickyNote:
      case PdfAnnotationTool.textBox:
        widget.onTapNoteOrTextBox(norm);
      case PdfAnnotationTool.formField:
        widget.onTapFormField(norm);
      default:
        return;
    }
  }

  void _handlePanStart(DragStartDetails details) {
    final norm = _normalize(details.localPosition);
    if (_isStrokeTool) {
      setState(() => _draftStrokePoints = [norm]);
    } else if (_isShapeTool) {
      setState(() {
        _draftShapeStart = norm;
        _draftShapeEnd = norm;
      });
    } else if (widget.activeTool == PdfAnnotationTool.eraser) {
      widget.onChanged(widget.annotations.eraseNear(norm));
    }
  }

  void _handlePanUpdate(DragUpdateDetails details) {
    final norm = _normalize(details.localPosition);
    if (_isStrokeTool && _draftStrokePoints != null) {
      setState(() => _draftStrokePoints = [..._draftStrokePoints!, norm]);
    } else if (_isShapeTool && _draftShapeStart != null) {
      setState(() => _draftShapeEnd = norm);
    } else if (widget.activeTool == PdfAnnotationTool.eraser) {
      widget.onChanged(widget.annotations.eraseNear(norm));
    }
  }

  void _handlePanEnd(DragEndDetails details) {
    final now = DateTime.now().microsecondsSinceEpoch;
    if (_isStrokeTool &&
        _draftStrokePoints != null &&
        _draftStrokePoints!.length >= 2) {
      final stroke = PdfStrokeAnnotation(
        id: 'st_$now',
        tool: widget.activeTool,
        colorValue: widget.activeColor.toARGB32(),
        strokeWidth: widget.activeTool == PdfAnnotationTool.highlighter
            ? widget.strokeWidth * 3.8
            : widget.strokeWidth,
        points: _draftStrokePoints!,
      );
      widget.onChanged(
        widget.annotations.copyWith(
          strokes: [...widget.annotations.strokes, stroke],
        ),
      );
    } else if (_isShapeTool &&
        _draftShapeStart != null &&
        _draftShapeEnd != null) {
      final shape = PdfShapeAnnotation(
        id: 'sh_$now',
        tool: widget.activeTool,
        colorValue: widget.activeColor.toARGB32(),
        strokeWidth: widget.strokeWidth,
        start: _draftShapeStart!,
        end: _draftShapeEnd!,
      );
      widget.onChanged(
        widget.annotations.copyWith(
          shapes: [...widget.annotations.shapes, shape],
        ),
      );
    }
    setState(() {
      _draftStrokePoints = null;
      _draftShapeStart = null;
      _draftShapeEnd = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final interactive = widget.activeTool != PdfAnnotationTool.none;

    final canvasStack = Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: CustomPaint(
            painter: _PdfMarkupPainter(
              annotations: widget.annotations,
              draftStrokePoints: _draftStrokePoints,
              draftShapeStart: _draftShapeStart,
              draftShapeEnd: _draftShapeEnd,
              activeTool: widget.activeTool,
              activeColor: widget.activeColor,
              strokeWidth: widget.strokeWidth,
            ),
          ),
        ),
        // Rendered text boxes & sticky notes
        for (final note in widget.annotations.notes)
          Positioned(
            left: (note.position.dx * widget.pageSize.width)
                .clamp(0, (widget.pageSize.width - 36).clamp(0, double.infinity)),
            top: (note.position.dy * widget.pageSize.height)
                .clamp(0, (widget.pageSize.height - 36).clamp(0, double.infinity)),
            child: GestureDetector(
              onTap: () {
                if (widget.activeTool == PdfAnnotationTool.eraser) {
                  widget.onChanged(
                    widget.annotations.copyWith(
                      notes: widget.annotations.notes
                          .where((n) => n.id != note.id)
                          .toList(),
                    ),
                  );
                } else {
                  widget.onTapNoteOrTextBox(note.position, existing: note);
                }
              },
              child: note.isTextBox
                  ? Container(
                      constraints: BoxConstraints(
                        maxWidth: widget.pageSize.width * 0.65,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.90),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: Color(note.colorValue),
                          width: 1.5,
                        ),
                      ),
                      child: Text(
                        note.text,
                        style: TextStyle(
                          color: Color(note.colorValue),
                          fontSize: note.fontSize,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    )
                  : Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: Color(note.colorValue),
                        borderRadius: BorderRadius.circular(7),
                        boxShadow: const [
                          BoxShadow(color: Colors.black26, blurRadius: 4),
                        ],
                      ),
                      child: const Icon(
                        Icons.sticky_note_2_rounded,
                        size: 17,
                        color: Colors.black87,
                      ),
                    ),
            ),
          ),
        // Rendered interactive form field entries
        for (final field in widget.annotations.formFields)
          Positioned(
            left: (field.position.dx * widget.pageSize.width)
                .clamp(0, (widget.pageSize.width - 40).clamp(0, double.infinity)),
            top: (field.position.dy * widget.pageSize.height)
                .clamp(0, (widget.pageSize.height - 28).clamp(0, double.infinity)),
            child: GestureDetector(
              onTap: () {
                if (widget.activeTool == PdfAnnotationTool.eraser) {
                  widget.onChanged(
                    widget.annotations.copyWith(
                      formFields: widget.annotations.formFields
                          .where((f) => f.id != field.id)
                          .toList(),
                    ),
                  );
                } else if (field.isCheckbox) {
                  final toggled = field.copyWith(checked: !field.checked);
                  widget.onChanged(
                    widget.annotations.copyWith(
                      formFields: [
                        for (final f in widget.annotations.formFields)
                          if (f.id == field.id) toggled else f,
                      ],
                    ),
                  );
                } else {
                  widget.onTapFormField(field.position, existing: field);
                }
              },
              child: field.isCheckbox
                  ? Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE0F2FE).withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: const Color(0xFF0284C7)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            field.checked
                                ? Icons.check_box
                                : Icons.check_box_outline_blank,
                            size: 16,
                            color: const Color(0xFF0369A1),
                          ),
                          if (field.label.isNotEmpty) ...[
                            const SizedBox(width: 4),
                            Text(
                              field.label,
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF0C4A6E),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    )
                  : Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE0F2FE).withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: const Color(0xFF0284C7)),
                      ),
                      child: Text(
                        field.value.isEmpty ? field.label : field.value,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF0C4A6E),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
            ),
          ),
      ],
    );

    if (!interactive) return canvasStack;

    return GestureDetector(
      key: const ValueKey('pdf_annotation_gesture_layer'),
      behavior: HitTestBehavior.opaque,
      onTapUp: _handleTapUp,
      onPanStart: _handlePanStart,
      onPanUpdate: _handlePanUpdate,
      onPanEnd: _handlePanEnd,
      child: canvasStack,
    );
  }
}

class _PdfMarkupPainter extends CustomPainter {
  const _PdfMarkupPainter({
    required this.annotations,
    required this.draftStrokePoints,
    required this.draftShapeStart,
    required this.draftShapeEnd,
    required this.activeTool,
    required this.activeColor,
    required this.strokeWidth,
  });

  final PdfPageAnnotations annotations;
  final List<Offset>? draftStrokePoints;
  final Offset? draftShapeStart;
  final Offset? draftShapeEnd;
  final PdfAnnotationTool activeTool;
  final Color activeColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    for (final st in annotations.strokes) {
      _drawStroke(
        canvas,
        size,
        st.points,
        Color(st.colorValue),
        st.strokeWidth,
        isHighlighter: st.tool == PdfAnnotationTool.highlighter,
      );
    }

    for (final sh in annotations.shapes) {
      _drawShape(
        canvas,
        size,
        sh.tool,
        sh.start,
        sh.end,
        Color(sh.colorValue),
        sh.strokeWidth,
      );
    }

    if (draftStrokePoints != null && draftStrokePoints!.length >= 2) {
      _drawStroke(
        canvas,
        size,
        draftStrokePoints!,
        activeColor,
        activeTool == PdfAnnotationTool.highlighter
            ? strokeWidth * 3.8
            : strokeWidth,
        isHighlighter: activeTool == PdfAnnotationTool.highlighter,
      );
    }

    if (draftShapeStart != null && draftShapeEnd != null) {
      _drawShape(
        canvas,
        size,
        activeTool,
        draftShapeStart!,
        draftShapeEnd!,
        activeColor,
        strokeWidth,
      );
    }
  }

  void _drawStroke(
    Canvas canvas,
    Size size,
    List<Offset> points,
    Color color,
    double width, {
    required bool isHighlighter,
  }) {
    if (points.length < 2) return;
    final path = Path()
      ..moveTo(points.first.dx * size.width, points.first.dy * size.height);
    for (var i = 1; i < points.length; i++) {
      path.lineTo(points[i].dx * size.width, points[i].dy * size.height);
    }
    final paint = Paint()
      ..color = isHighlighter ? color.withValues(alpha: 0.36) : color
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path, paint);
  }

  void _drawShape(
    Canvas canvas,
    Size size,
    PdfAnnotationTool tool,
    Offset start,
    Offset end,
    Color color,
    double width,
  ) {
    final p1 = Offset(start.dx * size.width, start.dy * size.height);
    final p2 = Offset(end.dx * size.width, end.dy * size.height);
    final rect = Rect.fromPoints(p1, p2);
    final paint = Paint()
      ..color = color
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    switch (tool) {
      case PdfAnnotationTool.rectangle:
        canvas.drawRect(rect, paint);
      case PdfAnnotationTool.circle:
        canvas.drawOval(rect, paint);
      case PdfAnnotationTool.underline:
      case PdfAnnotationTool.strikethrough:
        canvas.drawLine(Offset(p1.dx, p1.dy), Offset(p2.dx, p1.dy), paint);
      default:
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _PdfMarkupPainter oldDelegate) => true;
}
