import 'package:flutter/material.dart';

/// Utilities for rendering and sanitizing HTML-formatted book metadata
/// (such as EPUB `<dc:description>` synopses containing `<b>`, `<i>`, `<br>`, `<p>`).
abstract final class HtmlTextFormatter {
  static final RegExp _tagPattern = RegExp(r'<[^>]+>');
  static final RegExp _encodedTagPattern = RegExp(
    r'&lt;/?(?:b|strong|i|em|cite|u|br|p|div|span|ul|ol|li|h[1-6])\b',
    caseSensitive: false,
  );

  /// Converts an HTML or plain-text synopsis into a styled [TextSpan] tree:
  /// - `<b>`, `<strong>` -> bold (handles nested tags like `<b><b>...</b></b>`)
  /// - `<i>`, `<em>`, `<cite>` -> italic
  /// - `<u>` -> underline
  /// - `<br>`, `<p>`, `<div>`, headings -> clean paragraph/line breaks
  /// - `<li>` -> bullet lines
  /// - All other HTML tags are stripped and HTML entities decoded.
  static TextSpan toRichTextSpan(String raw, {TextStyle? baseStyle}) {
    final normalized = _prepareHtml(raw);
    if (normalized.isEmpty) {
      return TextSpan(text: '', style: baseStyle);
    }

    final spans = <TextSpan>[];
    var boldDepth = 0;
    var italicDepth = 0;
    var underlineDepth = 0;
    var lastEmitted = '';

    void emitText(String text) {
      if (text.isEmpty) return;
      final style = (boldDepth > 0 || italicDepth > 0 || underlineDepth > 0)
          ? TextStyle(
              fontWeight: boldDepth > 0 ? FontWeight.w700 : null,
              fontStyle: italicDepth > 0 ? FontStyle.italic : null,
              decoration: underlineDepth > 0 ? TextDecoration.underline : null,
            )
          : null;
      spans.add(TextSpan(text: text, style: style));
      lastEmitted = text;
    }

    void emitBreak({bool paragraph = false}) {
      if (spans.isEmpty) return;
      if (paragraph) {
        if (lastEmitted.endsWith('\n\n')) return;
        if (lastEmitted.endsWith('\n')) {
          emitText('\n');
        } else {
          emitText('\n\n');
        }
      } else {
        if (lastEmitted.endsWith('\n\n')) return;
        emitText('\n');
      }
    }

    var cursor = 0;
    for (final match in _tagPattern.allMatches(normalized)) {
      if (match.start > cursor) {
        final chunk = _cleanChunk(
          normalized.substring(cursor, match.start),
          trimLeading: spans.isEmpty || lastEmitted.endsWith('\n'),
        );
        emitText(chunk);
      }

      final rawTag = match.group(0)!;
      final tagInner = rawTag.substring(1, rawTag.length - 1).trim();
      final isClosing = tagInner.startsWith('/');
      final tagName = tagInner
          .replaceFirst(RegExp(r'^/'), '')
          .split(RegExp(r'[\s/]'))
          .first
          .toLowerCase();

      switch (tagName) {
        case 'b':
        case 'strong':
          boldDepth = isClosing ? (boldDepth - 1).clamp(0, 99) : boldDepth + 1;
        case 'i':
        case 'em':
        case 'cite':
          italicDepth =
              isClosing ? (italicDepth - 1).clamp(0, 99) : italicDepth + 1;
        case 'u':
          underlineDepth = isClosing
              ? (underlineDepth - 1).clamp(0, 99)
              : underlineDepth + 1;
        case 'br':
          emitBreak(paragraph: true);
        case 'p':
        case 'div':
        case 'blockquote':
        case 'h1':
        case 'h2':
        case 'h3':
        case 'h4':
        case 'h5':
        case 'h6':
          emitBreak(paragraph: true);
        case 'li':
          if (!isClosing) {
            emitBreak(paragraph: false);
            emitText('• ');
          } else {
            emitBreak(paragraph: false);
          }
      }

      cursor = match.end;
    }

    if (cursor < normalized.length) {
      final chunk = _cleanChunk(
        normalized.substring(cursor),
        trimLeading: spans.isEmpty || lastEmitted.endsWith('\n'),
      );
      emitText(chunk);
    }

    // Trim trailing whitespace/newlines from the final span.
    while (spans.isNotEmpty) {
      final last = spans.last;
      final trimmed = (last.text ?? '').trimRight();
      if (trimmed.isEmpty) {
        spans.removeLast();
      } else {
        if (trimmed != last.text) {
          spans[spans.length - 1] = TextSpan(text: trimmed, style: last.style);
        }
        break;
      }
    }

    return TextSpan(style: baseStyle, children: spans);
  }

  /// Strips all HTML tags and decodes HTML entities into clean, readable plain text
  /// with normalized paragraph breaks (ideal for text fields and metadata cleanup).
  static String toPlainText(String raw) {
    final span = toRichTextSpan(raw);
    return span.toPlainText().trim();
  }

  static String _prepareHtml(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return '';
    // Handle double-escaped HTML metadata (e.g. `&lt;b&gt;...&lt;/b&gt;`).
    if (_encodedTagPattern.hasMatch(s)) {
      s = _decodeEntities(s);
    }
    // Strip script/style blocks completely if ever embedded in metadata.
    s = s
        .replaceAll(
          RegExp(r'<script[\s\S]*?</script>', caseSensitive: false),
          '',
        )
        .replaceAll(
          RegExp(r'<style[\s\S]*?</style>', caseSensitive: false),
          '',
        );
    return s;
  }

  static String _cleanChunk(String raw, {required bool trimLeading}) {
    var text = _decodeEntities(raw);
    text = text.replaceAll(RegExp(r'[\r\n\t]+'), ' ');
    text = text.replaceAll(RegExp(r' {2,}'), ' ');
    if (trimLeading) {
      text = text.trimLeft();
    }
    return text;
  }

  static String _decodeEntities(String input) {
    var out = input
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&mdash;', '—')
        .replaceAll('&ndash;', '–')
        .replaceAll('&hellip;', '…')
        .replaceAll('&lsquo;', '‘')
        .replaceAll('&rsquo;', '’')
        .replaceAll('&ldquo;', '“')
        .replaceAll('&rdquo;', '”')
        .replaceAll('&bull;', '•')
        .replaceAll('&copy;', '©')
        .replaceAll('&reg;', '®')
        .replaceAll('&trade;', '™');
    out = out.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
      final code = int.tryParse(m.group(1)!);
      return code != null ? String.fromCharCode(code) : m.group(0)!;
    });
    out = out.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
      final code = int.tryParse(m.group(1)!, radix: 16);
      return code != null ? String.fromCharCode(code) : m.group(0)!;
    });
    return out;
  }
}
