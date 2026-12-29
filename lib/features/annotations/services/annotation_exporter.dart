import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../../core/models/models.dart';

enum AnnotationExportFormat {
  markdown('md', 'Markdown (.md)'),
  plainText('txt', 'Plain Text (.txt)'),
  html('html', 'HTML (.html)'),
  json('json', 'JSON (.json)');

  const AnnotationExportFormat(this.extension, this.label);
  final String extension;
  final String label;
}

/// Formats bookmarks and highlights into Markdown, Plain Text, HTML, or JSON
/// for sharing or local archival.
abstract final class AnnotationExporter {
  static String export({
    required AnnotationExportFormat format,
    required String title,
    String author = '',
    required List<Highlight> highlights,
    required List<Bookmark> bookmarks,
  }) {
    return switch (format) {
      AnnotationExportFormat.markdown => _toMarkdown(
          title: title,
          author: author,
          highlights: highlights,
          bookmarks: bookmarks,
        ),
      AnnotationExportFormat.plainText => _toPlainText(
          title: title,
          author: author,
          highlights: highlights,
          bookmarks: bookmarks,
        ),
      AnnotationExportFormat.html => _toHtml(
          title: title,
          author: author,
          highlights: highlights,
          bookmarks: bookmarks,
        ),
      AnnotationExportFormat.json => _toJson(
          title: title,
          author: author,
          highlights: highlights,
          bookmarks: bookmarks,
        ),
    };
  }

  static Future<File> writeExportFile({
    required Directory targetDir,
    required String baseFileName,
    required AnnotationExportFormat format,
    required String content,
  }) async {
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }
    final safeName = baseFileName
        .replaceAll(RegExp(r'[^A-Za-z0-9_\- ]'), '')
        .trim()
        .replaceAll(RegExp(r'\s+'), '_');
    final fileName =
        '${safeName.isEmpty ? 'lunarleaf_notes' : safeName}.${format.extension}';
    final file = File(p.join(targetDir.path, fileName));
    return file.writeAsString(content, flush: true);
  }

  static String _toMarkdown({
    required String title,
    required String author,
    required List<Highlight> highlights,
    required List<Bookmark> bookmarks,
  }) {
    final buf = StringBuffer()
      ..writeln('# $title')
      ..writeln(author.isNotEmpty ? '*by $author*\n' : '')
      ..writeln('---')
      ..writeln();

    if (highlights.isNotEmpty) {
      buf.writeln('## Highlights & Notes (${highlights.length})\n');
      for (final h in highlights) {
        final loc = [
          if (h.chapterTitle != null && h.chapterTitle!.isNotEmpty)
            h.chapterTitle!,
          if (h.pageNumber > 0) 'Page ${h.pageNumber}',
        ].join(' · ');
        if (loc.isNotEmpty) buf.writeln('### $loc');
        buf.writeln('> ${h.selectedText.replaceAll('\n', '\n> ')}');
        if (h.note != null && h.note!.trim().isNotEmpty) {
          buf.writeln('\n**Note:** ${h.note!.trim()}');
        }
        buf.writeln();
      }
    }

    if (bookmarks.isNotEmpty) {
      buf.writeln('## Bookmarks (${bookmarks.length})\n');
      for (final b in bookmarks) {
        final pct = (b.progress * 100).round();
        buf.writeln('- **${b.title}** ($pct%)');
        if (b.snippet != null && b.snippet!.trim().isNotEmpty) {
          buf.writeln('  > ${b.snippet!.trim()}');
        }
        if (b.note != null && b.note!.trim().isNotEmpty) {
          buf.writeln('  - Note: ${b.note!.trim()}');
        }
      }
    }

    return buf.toString().trimRight();
  }

  static String _toPlainText({
    required String title,
    required String author,
    required List<Highlight> highlights,
    required List<Bookmark> bookmarks,
  }) {
    final buf = StringBuffer()
      ..writeln(title.toUpperCase())
      ..writeln(author.isNotEmpty ? 'by $author' : '')
      ..writeln('=' * 40)
      ..writeln();

    if (highlights.isNotEmpty) {
      buf.writeln('HIGHLIGHTS (${highlights.length})');
      buf.writeln('-' * 24);
      for (var i = 0; i < highlights.length; i++) {
        final h = highlights[i];
        buf.writeln('${i + 1}. "${h.selectedText}"');
        if (h.chapterTitle != null && h.chapterTitle!.isNotEmpty) {
          buf.writeln('   [${h.chapterTitle}]');
        }
        if (h.note != null && h.note!.trim().isNotEmpty) {
          buf.writeln('   Note: ${h.note!.trim()}');
        }
        buf.writeln();
      }
    }

    if (bookmarks.isNotEmpty) {
      buf.writeln('BOOKMARKS (${bookmarks.length})');
      buf.writeln('-' * 24);
      for (final b in bookmarks) {
        buf.writeln('* ${b.title} (${(b.progress * 100).round()}%)');
        if (b.note != null && b.note!.trim().isNotEmpty) {
          buf.writeln('  Note: ${b.note!.trim()}');
        }
      }
    }

    return buf.toString().trimRight();
  }

  static String _toHtml({
    required String title,
    required String author,
    required List<Highlight> highlights,
    required List<Bookmark> bookmarks,
  }) {
    final buf = StringBuffer()
      ..writeln('<!DOCTYPE html>')
      ..writeln('<html lang="en"><head><meta charset="utf-8">')
      ..writeln('<title>${_esc(title)} — Notes</title>')
      ..writeln(
        '<style>body{font-family:Georgia,serif;max-width:720px;margin:2rem auto;padding:0 1rem;color:#1e293b;line-height:1.6;}'
        'blockquote{margin:0.75rem 0;padding:0.6rem 1rem;border-left:4px solid #f59e0b;background:#fefce8;}'
        '.note{font-family:sans-serif;font-size:0.92rem;color:#475569;}</style>',
      )
      ..writeln('</head><body>')
      ..writeln('<h1>${_esc(title)}</h1>');
    if (author.isNotEmpty) buf.writeln('<p><em>by ${_esc(author)}</em></p>');

    if (highlights.isNotEmpty) {
      buf.writeln('<h2>Highlights &amp; Notes</h2>');
      for (final h in highlights) {
        final hex = (h.colorValue & 0x00FFFFFF).toRadixString(16).padLeft(6, '0');
        buf.writeln(
          '<blockquote style="border-left-color:#$hex;">${_esc(h.selectedText)}</blockquote>',
        );
        if (h.note != null && h.note!.trim().isNotEmpty) {
          buf.writeln('<p class="note"><strong>Note:</strong> ${_esc(h.note!)}</p>');
        }
      }
    }

    if (bookmarks.isNotEmpty) {
      buf.writeln('<h2>Bookmarks</h2><ul>');
      for (final b in bookmarks) {
        buf.writeln(
          '<li><strong>${_esc(b.title)}</strong> (${(b.progress * 100).round()}%)</li>',
        );
      }
      buf.writeln('</ul>');
    }

    buf.writeln('</body></html>');
    return buf.toString();
  }

  static String _toJson({
    required String title,
    required String author,
    required List<Highlight> highlights,
    required List<Bookmark> bookmarks,
  }) {
    final payload = {
      'title': title,
      'author': author,
      'exportedAt': DateTime.now().toIso8601String(),
      'highlights': [for (final h in highlights) h.toMap()],
      'bookmarks': [for (final b in bookmarks) b.toMap()],
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  static String _esc(String input) => input
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');
}
