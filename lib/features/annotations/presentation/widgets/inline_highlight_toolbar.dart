import 'package:flutter/material.dart';

import '../../../../core/models/highlight.dart';
import 'text_action_sheet.dart';

/// Moon+ Reader style 3-row floating inline highlight toolbar:
/// - Row 1: Style icons (`[T]` Highlight, `[T̲]` Underline, `[Ŧ]` Strike, `[T̰]` Squiggly) + Share/Quote (or Delete when editing)
/// - Row 2: 5 rounded horizontal color capsule swatches (tap to recolor live)
/// - Row 3: Quick text actions (`Copy`, `Highlight`, `Note`, `Dict.`, `More`)
class InlineHighlightToolbar extends StatelessWidget {
  const InlineHighlightToolbar({
    super.key,
    required this.selectedColorValue,
    required this.selectedStyle,
    required this.isEditingExisting,
    required this.onStyleSelected,
    required this.onColorSelected,
    required this.onCopy,
    required this.onHighlight,
    required this.onNote,
    required this.onDictionary,
    required this.onMore,
    required this.onShare,
    this.onDelete,
  });

  final int selectedColorValue;
  final HighlightStyle selectedStyle;
  final bool isEditingExisting;
  final ValueChanged<HighlightStyle> onStyleSelected;
  final ValueChanged<int> onColorSelected;
  final VoidCallback onCopy;
  final VoidCallback onHighlight;
  final VoidCallback onNote;
  final VoidCallback onDictionary;
  final VoidCallback onMore;
  final VoidCallback onShare;
  final VoidCallback? onDelete;

  static const double preferredWidth = 316.0;
  static const double preferredHeight = 152.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = isDark
        ? theme.colorScheme.surfaceContainerHigh
        : const Color(0xFFF3F3F1);
    final dividerColor = theme.colorScheme.outlineVariant.withValues(
      alpha: isDark ? 0.35 : 0.55,
    );
    final activeColor = Color(selectedColorValue);

    return Material(
      key: const ValueKey('inline_highlight_toolbar'),
      color: surface,
      elevation: 10,
      shadowColor: Colors.black.withValues(alpha: 0.28),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Container(
        width: preferredWidth,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Row 1: Style icons [T], [T̲], [Ŧ], [T̰], and Share (or Delete)
            SizedBox(
              height: 48,
              child: Row(
                children: [
                  _StyleButton(
                    key: const ValueKey('inline_style_highlight'),
                    tooltip: 'Highlight',
                    selected: selectedStyle == HighlightStyle.highlight,
                    highlightColor: activeColor,
                    onTap: () => onStyleSelected(HighlightStyle.highlight),
                    child: Container(
                      width: 24,
                      height: 24,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selectedStyle == HighlightStyle.highlight
                            ? activeColor.withValues(alpha: 0.85)
                            : theme.colorScheme.onSurface.withValues(
                                alpha: 0.14,
                              ),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        'T',
                        style: TextStyle(
                          fontFamily: 'serif',
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: selectedStyle == HighlightStyle.highlight
                              ? Colors.black87
                              : theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                  _StyleButton(
                    key: const ValueKey('inline_style_underline'),
                    tooltip: 'Underline',
                    selected: selectedStyle == HighlightStyle.underline,
                    highlightColor: activeColor,
                    onTap: () => onStyleSelected(HighlightStyle.underline),
                    child: Text(
                      'T',
                      style: TextStyle(
                        fontFamily: 'serif',
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.underline,
                        decorationThickness: 2.2,
                        decorationColor: selectedStyle == HighlightStyle.underline
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurface,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                  _StyleButton(
                    key: const ValueKey('inline_style_strikethrough'),
                    tooltip: 'Strikethrough',
                    selected: selectedStyle == HighlightStyle.strikethrough,
                    highlightColor: activeColor,
                    onTap: () => onStyleSelected(HighlightStyle.strikethrough),
                    child: Text(
                      'T',
                      style: TextStyle(
                        fontFamily: 'serif',
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.lineThrough,
                        decorationThickness: 2.2,
                        decorationColor:
                            selectedStyle == HighlightStyle.strikethrough
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurface,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                  _StyleButton(
                    key: const ValueKey('inline_style_squiggly'),
                    tooltip: 'Squiggly',
                    selected: selectedStyle == HighlightStyle.squiggly,
                    highlightColor: activeColor,
                    onTap: () => onStyleSelected(HighlightStyle.squiggly),
                    child: Text(
                      'T',
                      style: TextStyle(
                        fontFamily: 'serif',
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.underline,
                        decorationStyle: TextDecorationStyle.wavy,
                        decorationThickness: 2.0,
                        decorationColor: selectedStyle == HighlightStyle.squiggly
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurface,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                  _StyleButton(
                    key: ValueKey(
                      isEditingExisting
                          ? 'inline_delete_button'
                          : 'inline_share_button',
                    ),
                    tooltip: isEditingExisting
                        ? 'Remove highlight'
                        : 'Share / Quote Card',
                    selected: false,
                    highlightColor: activeColor,
                    onTap: isEditingExisting && onDelete != null
                        ? onDelete!
                        : onShare,
                    child: isEditingExisting
                        ? Container(
                            width: 30,
                            height: 30,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: theme.colorScheme.errorContainer
                                  .withValues(alpha: 0.85),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(
                              Icons.delete_outline_rounded,
                              size: 19,
                              color: theme.colorScheme.onErrorContainer,
                            ),
                          )
                        : Icon(
                            Icons.share_outlined,
                            size: 20,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                  ),
                ],
              ),
            ),

            Divider(height: 1, color: dividerColor),

            // Row 2: 5 rounded horizontal color capsule pills (Moon+ Reader style)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final (name, colorVal) in HighlightPalette.colors)
                    _ColorCapsuleSwatch(
                      key: ValueKey('inline_color_${name.toLowerCase()}'),
                      color: Color(colorVal),
                      selected: selectedColorValue == colorVal,
                      tooltip: name,
                      onTap: () => onColorSelected(colorVal),
                    ),
                ],
              ),
            ),

            Divider(height: 1, color: dividerColor),

            // Row 3: Quick Actions — Copy, Highlight, Note, Dict., More
            SizedBox(
              height: 44,
              child: Row(
                children: [
                  _ActionLabelButton(
                    key: const ValueKey('inline_action_copy'),
                    label: 'Copy',
                    onTap: onCopy,
                  ),
                  _ActionLabelButton(
                    key: const ValueKey('inline_action_highlight'),
                    label: isEditingExisting ? 'Save' : 'Highlight',
                    emphasized: true,
                    onTap: onHighlight,
                  ),
                  _ActionLabelButton(
                    key: const ValueKey('inline_action_note'),
                    label: 'Note',
                    onTap: onNote,
                  ),
                  _ActionLabelButton(
                    key: const ValueKey('inline_action_dict'),
                    label: 'Dict.',
                    onTap: onDictionary,
                  ),
                  _ActionLabelButton(
                    key: const ValueKey('inline_action_more'),
                    label: 'More',
                    onTap: onMore,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StyleButton extends StatelessWidget {
  const _StyleButton({
    super.key,
    required this.tooltip,
    required this.selected,
    required this.highlightColor,
    required this.onTap,
    required this.child,
  });

  final String tooltip;
  final bool selected;
  final Color highlightColor;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: double.infinity,
            alignment: Alignment.center,
            color: selected
                ? theme.colorScheme.onSurface.withValues(alpha: 0.08)
                : Colors.transparent,
            child: child,
          ),
        ),
      ),
    );
  }
}

class _ColorCapsuleSwatch extends StatelessWidget {
  const _ColorCapsuleSwatch({
    super.key,
    required this.color,
    required this.selected,
    required this.tooltip,
    required this.onTap,
  });

  final Color color;
  final bool selected;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          width: 48,
          height: 18,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? theme.colorScheme.onSurface
                  : Colors.black.withValues(alpha: 0.14),
              width: selected ? 2.2 : 1.0,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: color.withValues(alpha: 0.55),
                      blurRadius: 6,
                    ),
                  ]
                : null,
          ),
        ),
      ),
    );
  }
}

class _ActionLabelButton extends StatelessWidget {
  const _ActionLabelButton({
    super.key,
    required this.label,
    required this.onTap,
    this.emphasized = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: double.infinity,
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: emphasized ? FontWeight.w700 : FontWeight.w500,
              color: emphasized
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

/// Draggable Moon+ Reader style shield/teardrop selection handle pin rendered
/// directly on the reading page at the start and end of an inline highlight.
class SelectionHandlePin extends StatelessWidget {
  const SelectionHandlePin({
    super.key,
    required this.isStart,
    required this.color,
    required this.onPanStart,
    required this.onPanUpdate,
    required this.onPanEnd,
  });

  final bool isStart;
  final Color color;
  final GestureDragStartCallback onPanStart;
  final GestureDragUpdateCallback onPanUpdate;
  final GestureDragEndCallback onPanEnd;

  static const double hitWidth = 38.0;
  static const double hitHeight = 44.0;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: onPanStart,
      onPanUpdate: onPanUpdate,
      onPanEnd: onPanEnd,
      child: SizedBox(
        width: hitWidth,
        height: hitHeight,
        child: Center(
          child: CustomPaint(
            size: const Size(24, 30),
            painter: _SelectionHandlePainter(color: color),
          ),
        ),
      ),
    );
  }
}

class _SelectionHandlePainter extends CustomPainter {
  const _SelectionHandlePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Moon+ Reader style upward-pointing house/pentagon handle pin.
    final path = Path()
      ..moveTo(w * 0.5, 0)
      ..lineTo(w, h * 0.34)
      ..lineTo(w, h - 3)
      ..quadraticBezierTo(w, h, w - 3, h)
      ..lineTo(3, h)
      ..quadraticBezierTo(0, h, 0, h - 3)
      ..lineTo(0, h * 0.34)
      ..close();

    // Soft drop shadow
    canvas.save();
    canvas.translate(0, 2);
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0),
    );
    canvas.restore();

    // Crisp gradient fill
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(color, Colors.white, 0.25)!,
            color,
            Color.lerp(color, Colors.black, 0.14)!,
          ],
        ).createShader(Offset.zero & size),
    );

    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = Colors.white.withValues(alpha: 0.65),
    );
  }

  @override
  bool shouldRepaint(covariant _SelectionHandlePainter oldDelegate) =>
      oldDelegate.color != color;
}
