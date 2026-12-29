import 'dart:typed_data';

import 'package:path/path.dart' as p;

enum BookTextDirection { ltr, rtl }

enum DocumentBlockType {
  heading1,
  heading2,
  heading3,
  paragraph,
  blockquote,
  code,
  listItem,
  image,
  divider,
}

class TextRun {
  const TextRun({
    required this.text,
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.monospace = false,
    this.footnoteId,
    this.linkHref,
  });

  final String text;
  final bool bold;
  final bool italic;
  final bool underline;
  final bool monospace;
  final String? footnoteId;
  final String? linkHref;
}

class DocumentBlock {
  const DocumentBlock({
    required this.type,
    this.runs = const [],
    this.imageKey,
    this.caption,
    this.anchorId,
    this.extraAnchorIds = const [],
    this.isContinuation = false,
  });

  final DocumentBlockType type;
  final List<TextRun> runs;
  final String? imageKey;
  final String? caption;
  final String? anchorId;
  final List<String> extraAnchorIds;

  /// True when this block is the continuation of a paragraph/blockquote split
  /// across a page break (so first-line indent is not re-applied on the next page).
  final bool isContinuation;

  String get plainText => runs.map((r) => r.text).join();

  Iterable<String> get allAnchorIds sync* {
    if (anchorId != null && anchorId!.isNotEmpty) yield anchorId!;
    for (final id in extraAnchorIds) {
      if (id.isNotEmpty) yield id;
    }
  }

  bool hasAnchor(String id) {
    final target = id.trim().toLowerCase();
    if (target.isEmpty) return false;
    for (final candidate in allAnchorIds) {
      if (candidate.trim().toLowerCase() == target) return true;
    }
    return false;
  }
}

class TocEntry {
  const TocEntry({
    required this.title,
    required this.chapterIndex,
    this.anchorId,
    this.children = const [],
  });

  final String title;
  final int chapterIndex;
  final String? anchorId;
  final List<TocEntry> children;
}

class DocumentChapter {
  const DocumentChapter({
    required this.index,
    required this.title,
    required this.blocks,
    this.sourceHref,
    this.footnotes = const {},
  });

  final int index;
  final String title;
  final List<DocumentBlock> blocks;
  final String? sourceHref;
  final Map<String, String> footnotes;

  String get plainText =>
      blocks.map((b) => b.plainText).where((t) => t.isNotEmpty).join('\n\n');

  int get wordCount {
    final text = plainText.trim();
    if (text.isEmpty) return 0;
    return text.split(RegExp(r'\s+')).length;
  }
}

class ParsedBookDocument {
  const ParsedBookDocument({
    required this.title,
    required this.chapters,
    this.author = '',
    this.direction = BookTextDirection.ltr,
    this.toc = const [],
    this.images = const {},
    this.globalFootnotes = const {},
  });

  final String title;
  final String author;
  final BookTextDirection direction;
  final List<DocumentChapter> chapters;
  final List<TocEntry> toc;
  final Map<String, Uint8List> images;
  final Map<String, String> globalFootnotes;

  int get totalWordCount =>
      chapters.fold<int>(0, (sum, c) => sum + c.wordCount);

  String? resolveFootnote(int chapterIndex, String id) {
    if (chapterIndex >= 0 && chapterIndex < chapters.length) {
      final local = chapters[chapterIndex].footnotes[id];
      if (local != null) return local;
    }
    return globalFootnotes[id];
  }

  /// Finds the chapter index containing a block with the given [anchorId].
  int? findChapterIndexForAnchor(String anchorId) {
    final target = anchorId.trim();
    if (target.isEmpty) return null;
    for (final ch in chapters) {
      for (final b in ch.blocks) {
        if (b.hasAnchor(target)) return ch.index;
      }
    }
    return null;
  }

  /// Resolves an internal book hyperlink (e.g. `ch2.xhtml#sec1`, `../Text/ch2.xhtml`,
  /// or `#anchor`) to a target `(chapterIndex, anchorId)`.
  ({int chapterIndex, String? anchorId})? resolveInternalLink(
    String rawHref, {
    int? currentChapterIndex,
  }) {
    final trimmed = rawHref.trim();
    if (trimmed.isEmpty) return null;
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        lower.startsWith('mailto:') ||
        lower.startsWith('tel:') ||
        lower.startsWith('javascript:')) {
      return null;
    }

    final hashIdx = trimmed.indexOf('#');
    final rawPath = hashIdx >= 0 ? trimmed.substring(0, hashIdx) : trimmed;
    final rawAnchor = hashIdx >= 0 ? trimmed.substring(hashIdx + 1) : null;
    final anchor = (rawAnchor != null && rawAnchor.isNotEmpty)
        ? _safeDecodeUri(rawAnchor)
        : null;

    // Pure same-document anchor link (#section2)
    if (rawPath.isEmpty) {
      if (anchor == null) return null;
      if (currentChapterIndex != null &&
          currentChapterIndex >= 0 &&
          currentChapterIndex < chapters.length) {
        for (final b in chapters[currentChapterIndex].blocks) {
          if (b.hasAnchor(anchor)) {
            return (chapterIndex: currentChapterIndex, anchorId: anchor);
          }
        }
      }
      final globalCh = findChapterIndexForAnchor(anchor);
      if (globalCh != null) {
        return (chapterIndex: globalCh, anchorId: anchor);
      }
      if (currentChapterIndex != null &&
          currentChapterIndex >= 0 &&
          currentChapterIndex < chapters.length) {
        return (chapterIndex: currentChapterIndex, anchorId: anchor);
      }
      return null;
    }

    // Resolve path relative to current chapter's sourceHref if available.
    final decodedPath = _safeDecodeUri(rawPath).replaceAll('\\', '/');
    final candidates = <String>{
      _normalizeInternalPath(decodedPath),
      _normalizeInternalPath(rawPath.replaceAll('\\', '/')),
    };

    if (currentChapterIndex != null &&
        currentChapterIndex >= 0 &&
        currentChapterIndex < chapters.length) {
      final baseHref = chapters[currentChapterIndex].sourceHref;
      if (baseHref != null && baseHref.isNotEmpty) {
        final baseDir = p.posix.dirname(baseHref.replaceAll('\\', '/'));
        if (baseDir.isNotEmpty && baseDir != '.') {
          candidates.add(
            _normalizeInternalPath(p.posix.join(baseDir, decodedPath)),
          );
        }
      }
    }

    // 1. Exact normalized sourceHref match
    for (final ch in chapters) {
      final chHref = ch.sourceHref;
      if (chHref == null || chHref.isEmpty) continue;
      final normCh = _normalizeInternalPath(_safeDecodeUri(chHref));
      if (candidates.contains(normCh)) {
        return (chapterIndex: ch.index, anchorId: anchor);
      }
    }

    // 2. Suffix / basename match
    final targetBase = p.posix.basename(decodedPath).toLowerCase();
    if (targetBase.isNotEmpty) {
      for (final ch in chapters) {
        final chHref = ch.sourceHref;
        if (chHref == null || chHref.isEmpty) continue;
        final normCh = _normalizeInternalPath(_safeDecodeUri(chHref));
        if (p.posix.basename(normCh) == targetBase) {
          return (chapterIndex: ch.index, anchorId: anchor);
        }
      }
    }

    // 3. Anchor fallback across all chapters
    if (anchor != null) {
      final globalCh = findChapterIndexForAnchor(anchor);
      if (globalCh != null) {
        return (chapterIndex: globalCh, anchorId: anchor);
      }
    }

    return null;
  }

  static String _normalizeInternalPath(String path) {
    var s = p.posix.normalize(path.replaceAll('\\', '/')).toLowerCase();
    while (s.startsWith('./')) {
      s = s.substring(2);
    }
    while (s.startsWith('/')) {
      s = s.substring(1);
    }
    return s;
  }

  static String _safeDecodeUri(String input) {
    try {
      return Uri.decodeFull(input);
    } catch (_) {
      return input;
    }
  }
}
