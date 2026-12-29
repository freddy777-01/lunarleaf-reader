import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../core/models/highlight.dart';

/// Pure helpers for PDF long-press word selection, multi-line text range
/// matching, bounding-rect merging, and highlight painting on PDF pages.
abstract final class PdfTextHighlightHelper {
  static final RegExp _wordCharPattern = RegExp(
    r"[\p{L}\p{N}'\-]",
    unicode: true,
  );

  /// Finds the word in [pageText] located under [localTapPos] (Flutter top-down
  /// coordinates relative to the rendered [pageRectSize] of [page]).
  ///
  /// Returns `(text, start, end)` in [pageText.fullText], or `null` if no text
  /// is near the touch point (e.g. blank margin or scanned image page).
  static ({String text, int start, int end})? extractWordAtOffset({
    required PdfPageText pageText,
    required PdfPage page,
    required Size pageRectSize,
    required Offset localTapPos,
  }) {
    final fullText = pageText.fullText;
    if (fullText.trim().isEmpty || pageText.fragments.isEmpty) return null;

    final pdfPoint = localTapPos.toPdfPoint(
      page: page,
      scaledPageSize: pageRectSize,
    );

    int? hitTextIndex;
    double bestDistSq = double.infinity;
    const maxSnapDistPt = 28.0;
    const maxSnapDistSq = maxSnapDistPt * maxSnapDistPt;

    for (final frag in pageText.fragments) {
      if (frag.text.trim().isEmpty) continue;

      // Exact character hit check first when charRects are available.
      if (frag.charRects.isNotEmpty) {
        for (var i = 0; i < frag.charRects.length; i++) {
          final r = frag.charRects[i];
          if (_containsPoint(r, pdfPoint, padding: 2.0)) {
            hitTextIndex = frag.index + i;
            bestDistSq = 0.0;
            break;
          }
          final dSq = _distanceSquaredToRect(r, pdfPoint);
          if (dSq < bestDistSq && dSq <= maxSnapDistSq) {
            bestDistSq = dSq;
            hitTextIndex = frag.index + i;
          }
        }
        if (bestDistSq == 0.0) {
          break; // Exact hit found.
        }
      } else {
        if (_containsPoint(frag.bounds, pdfPoint, padding: 3.0)) {
          hitTextIndex = frag.index + (frag.length ~/ 2);
          bestDistSq = 0.0;
          break;
        }
        final dSq = _distanceSquaredToRect(frag.bounds, pdfPoint);
        if (dSq < bestDistSq && dSq <= maxSnapDistSq) {
          bestDistSq = dSq;
          hitTextIndex = frag.index + (frag.length ~/ 2);
        }
      }
    }

    if (hitTextIndex == null) return null;
    return expandToWordAt(fullText, hitTextIndex);
  }

  /// Resolves the nearest text offset in [pageText.fullText] to [localPos]
  /// (with generous search radius for smooth handle dragging across lines).
  static ({int wordStart, int wordEnd})? nearestWordRangeAtOffset({
    required PdfPageText pageText,
    required PdfPage page,
    required Size pageRectSize,
    required Offset localPos,
  }) {
    final fullText = pageText.fullText;
    if (fullText.trim().isEmpty || pageText.fragments.isEmpty) return null;

    final pdfPoint = localPos.toPdfPoint(
      page: page,
      scaledPageSize: pageRectSize,
    );

    int? hitTextIndex;
    double bestDistSq = double.infinity;

    for (final frag in pageText.fragments) {
      if (frag.text.trim().isEmpty) continue;
      if (frag.charRects.isNotEmpty) {
        for (var i = 0; i < frag.charRects.length; i++) {
          final r = frag.charRects[i];
          if (_containsPoint(r, pdfPoint, padding: 1.5)) {
            hitTextIndex = frag.index + i;
            bestDistSq = 0;
            break;
          }
          final dSq = _distanceSquaredToRect(r, pdfPoint);
          if (dSq < bestDistSq) {
            bestDistSq = dSq;
            hitTextIndex = frag.index + i;
          }
        }
        if (bestDistSq == 0) break;
      } else {
        final dSq = _distanceSquaredToRect(frag.bounds, pdfPoint);
        if (dSq < bestDistSq) {
          bestDistSq = dSq;
          hitTextIndex = frag.index + (frag.length ~/ 2);
        }
      }
    }

    if (hitTextIndex == null) return null;
    final word = expandToWordAt(fullText, hitTextIndex);
    if (word == null) return null;
    return (wordStart: word.start, wordEnd: word.end);
  }

  /// Expands [offset] within [fullText] to the surrounding word boundaries.
  static ({String text, int start, int end})? expandToWordAt(
    String fullText,
    int offset,
  ) {
    if (fullText.isEmpty) return null;
    var start = offset.clamp(0, fullText.length);
    var end = start;

    if (start > 0 &&
        (start == fullText.length ||
            !_wordCharPattern.hasMatch(fullText[start]))) {
      start--;
      end = start;
    }

    while (start > 0 && _wordCharPattern.hasMatch(fullText[start - 1])) {
      start--;
    }
    while (end < fullText.length && _wordCharPattern.hasMatch(fullText[end])) {
      end++;
    }

    var word = fullText.substring(start, end).trim();
    if (word.isEmpty) {
      // Fallback: pick nearest non-whitespace token around offset.
      final rightMatch = RegExp(r'\S+').firstMatch(fullText.substring(start));
      if (rightMatch != null) {
        start = start + rightMatch.start;
        end = start + rightMatch.group(0)!.length;
        word = rightMatch.group(0)!;
      } else {
        return null;
      }
    }
    return (text: word, start: start, end: end);
  }

  /// Locates [selectedText] inside [fullText], tolerating PDF line breaks and
  /// whitespace differences, and returns `(start, end)` offsets.
  static ({int start, int end})? findTextRange(
    String fullText,
    String selectedText, {
    int? hintStart,
    int? hintEnd,
  }) {
    final query = selectedText.trim();
    if (fullText.isEmpty || query.isEmpty) return null;

    String normWs(String s) =>
        s.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();

    if (hintStart != null &&
        hintEnd != null &&
        hintStart >= 0 &&
        hintEnd > hintStart &&
        hintEnd <= fullText.length) {
      final candidate = fullText.substring(hintStart, hintEnd);
      if (normWs(candidate) == normWs(query)) {
        return (start: hintStart, end: hintEnd);
      }
    }

    final exactIdx = fullText.indexOf(query);
    if (exactIdx >= 0) {
      return (start: exactIdx, end: exactIdx + query.length);
    }

    final lowerIdx = fullText.toLowerCase().indexOf(query.toLowerCase());
    if (lowerIdx >= 0) {
      return (start: lowerIdx, end: lowerIdx + query.length);
    }

    // Whitespace-tolerant regex match across PDF line wraps (\r\n, \n, spaces).
    final words = query.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return null;
    final pattern = words.map(RegExp.escape).join(r'\s+');
    final match = RegExp(pattern, caseSensitive: false).firstMatch(fullText);
    if (match != null && match.end > match.start) {
      return (start: match.start, end: match.end);
    }
    return null;
  }

  /// Resolves clean per-line [PdfRect]s for a saved [Highlight] on [pageText].
  static List<PdfRect> resolveHighlightRects(
    PdfPageText pageText,
    Highlight highlight,
  ) {
    final range = findTextRange(
      pageText.fullText,
      highlight.selectedText,
      hintStart: highlight.startOffset > 0 ? highlight.startOffset : null,
      hintEnd: highlight.endOffset > highlight.startOffset
          ? highlight.endOffset
          : null,
    );
    if (range == null) return const [];

    final withFrags = PdfTextRangeWithFragments.fromTextRange(
      pageText,
      range.start,
      range.end,
    );
    if (withFrags == null) return const [];

    final rawRects = withFrags
        .enumerateRectsForRange()
        .where((r) => r.isNotEmpty)
        .toList();
    return mergeLineRects(rawRects);
  }

  /// Merges adjacent character/fragment [PdfRect]s on the same visual line into
  /// smooth continuous line rectangles.
  static List<PdfRect> mergeLineRects(List<PdfRect> rects) {
    if (rects.length <= 1) return rects;
    final merged = <PdfRect>[];
    for (final r in rects) {
      if (merged.isEmpty) {
        merged.add(r);
        continue;
      }
      final prev = merged.last;
      final prevH = (prev.top - prev.bottom).abs();
      final rH = (r.top - r.bottom).abs();
      final tol = math.max(prevH, rH) * 0.45 + 2.0;
      final sameLine =
          (prev.top - r.top).abs() <= tol &&
          (prev.bottom - r.bottom).abs() <= tol;
      if (sameLine) {
        merged[merged.length - 1] = PdfRect(
          math.min(prev.left, r.left),
          math.max(prev.top, r.top),
          math.max(prev.right, r.right),
          math.min(prev.bottom, r.bottom),
        );
      } else {
        merged.add(r);
      }
    }
    return merged;
  }

  /// Paints a saved [Highlight] (highlight, underline, strikethrough, or squiggly)
  /// directly onto the PDF page canvas, compensating highlight color when Dark
  /// Invert / AMOLED Dark mode is active so chosen colors stay true-to-life.
  static void paintHighlight({
    required ui.Canvas canvas,
    required Rect pageRect,
    required PdfPage page,
    required List<PdfRect> rects,
    required Highlight highlight,
    required bool isDarkColorMode,
  }) {
    if (rects.isEmpty) return;

    final rawColor = Color(highlight.colorValue);
    final paintColor = isDarkColorMode ? _invertColor(rawColor) : rawColor;

    for (final pdfRect in rects) {
      final rect = pdfRect
          .toRect(page: page, scaledPageSize: pageRect.size)
          .translate(pageRect.left, pageRect.top);
      if (rect.isEmpty) continue;

      switch (highlight.style) {
        case HighlightStyle.highlight:
          final padded = rect.inflate(1.2);
          canvas.drawRRect(
            RRect.fromRectAndRadius(padded, const Radius.circular(2.5)),
            Paint()
              ..color = paintColor.withValues(
                alpha: isDarkColorMode ? 0.46 : 0.38,
              ),
          );
        case HighlightStyle.underline:
          final y = rect.bottom + 0.5;
          canvas.drawLine(
            Offset(rect.left, y),
            Offset(rect.right, y),
            Paint()
              ..color = paintColor.withValues(alpha: 0.92)
              ..strokeWidth = 2.0
              ..strokeCap = StrokeCap.round,
          );
        case HighlightStyle.strikethrough:
          final y = rect.center.dy;
          canvas.drawLine(
            Offset(rect.left, y),
            Offset(rect.right, y),
            Paint()
              ..color = paintColor.withValues(alpha: 0.90)
              ..strokeWidth = 1.8
              ..strokeCap = StrokeCap.round,
          );
        case HighlightStyle.squiggly:
          final path = Path();
          final baseY = rect.bottom + 0.5;
          const waveLen = 5.0;
          const amp = 1.4;
          path.moveTo(rect.left, baseY);
          var x = rect.left;
          var up = true;
          while (x < rect.right) {
            final nextX = math.min(x + waveLen / 2, rect.right);
            final midX = (x + nextX) / 2;
            path.quadraticBezierTo(
              midX,
              up ? baseY - amp : baseY + amp,
              nextX,
              baseY,
            );
            x = nextX;
            up = !up;
          }
          canvas.drawPath(
            path,
            Paint()
              ..color = paintColor.withValues(alpha: 0.92)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.6
              ..strokeCap = StrokeCap.round,
          );
      }
    }
  }

  /// Checks if [localTapPos] (relative to [pageRectSize]) hits any of [rects].
  static bool hitTestRects({
    required PdfPage page,
    required Size pageRectSize,
    required Offset localTapPos,
    required List<PdfRect> rects,
  }) {
    for (final pdfRect in rects) {
      final rect = pdfRect
          .toRect(page: page, scaledPageSize: pageRectSize)
          .inflate(4.0);
      if (rect.contains(localTapPos)) return true;
    }
    return false;
  }

  static Color _invertColor(Color c) {
    final r = (c.r * 255.0).round().clamp(0, 255);
    final g = (c.g * 255.0).round().clamp(0, 255);
    final b = (c.b * 255.0).round().clamp(0, 255);
    return Color.fromARGB(255, 255 - r, 255 - g, 255 - b);
  }

  static bool _containsPoint(PdfRect r, PdfPoint p, {double padding = 0.0}) {
    final minX = math.min(r.left, r.right) - padding;
    final maxX = math.max(r.left, r.right) + padding;
    final minY = math.min(r.bottom, r.top) - padding;
    final maxY = math.max(r.bottom, r.top) + padding;
    return p.x >= minX && p.x <= maxX && p.y >= minY && p.y <= maxY;
  }

  static double _distanceSquaredToRect(PdfRect r, PdfPoint p) {
    final minX = math.min(r.left, r.right);
    final maxX = math.max(r.left, r.right);
    final minY = math.min(r.bottom, r.top);
    final maxY = math.max(r.bottom, r.top);
    final dx = p.x < minX
        ? minX - p.x
        : (p.x > maxX ? p.x - maxX : 0.0);
    final dy = p.y < minY
        ? minY - p.y
        : (p.y > maxY ? p.y - maxY : 0.0);
    return dx * dx + dy * dy;
  }
}
