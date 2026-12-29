import 'dart:convert';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'html_block_parser.dart';
import 'parsed_document.dart';

/// Shared Moon+ Reader-style Table of Contents detector for reflowable books.
///
/// Extracts navigable [TocEntry] trees from:
/// - In-book HTML Table of Contents pages / `<guide type="toc">` pages
/// - Clickable internal links (`<a href="...">`) inside front-matter chapters
/// - MOBI `filepos="00012345"` byte-offset links
/// - Heading blocks (`h1` / `h2` / `h3`) when explicit TOC metadata is absent
abstract final class TocDetector {
  static final RegExp _tocHeadingPattern = RegExp(
    r'\b(table\s+of\s+contents|contents|toc|chapters?|index|sommaire|inhalt|'
    r'inhaltsverzeichnis|índice|indice|содержание|оглавление)\b|'
    r'目录|目錄|目次|목차|المحتويات|فهرس',
    caseSensitive: false,
  );

  /// Safely percent-decodes a URI path/fragment without throwing on literal `%`.
  static String safeDecodeUri(String input) {
    try {
      return Uri.decodeFull(input);
    } catch (_) {
      return input;
    }
  }

  /// Normalizes an internal archive path to lowercase POSIX without leading `./` or `/`.
  static String normalizePath(String rawPath) {
    var s = p.posix.normalize(safeDecodeUri(rawPath).replaceAll('\\', '/'));
    while (s.startsWith('./')) {
      s = s.substring(2);
    }
    while (s.startsWith('/')) {
      s = s.substring(1);
    }
    return s.toLowerCase();
  }

  /// Resolves a relative href against [baseDir] and splits out any `#anchor`.
  static ({String normalizedPath, String? anchorId}) resolveHref(
    String baseDir,
    String rawHref,
  ) {
    final trimmed = rawHref.trim();
    final hashIdx = trimmed.indexOf('#');
    final filePart = hashIdx >= 0 ? trimmed.substring(0, hashIdx) : trimmed;
    final anchorPart = hashIdx >= 0 ? trimmed.substring(hashIdx + 1) : null;
    final anchor = (anchorPart != null && anchorPart.isNotEmpty)
        ? safeDecodeUri(anchorPart).trim()
        : null;

    if (filePart.isEmpty) {
      return (normalizedPath: '', anchorId: anchor);
    }
    final decodedFile = safeDecodeUri(filePart).replaceAll('\\', '/');
    final joined = (baseDir.isEmpty || baseDir == '.')
        ? decodedFile
        : p.posix.join(baseDir.replaceAll('\\', '/'), decodedFile);
    return (normalizedPath: normalizePath(joined), anchorId: anchor);
  }

  /// Counts total entries in a nested [TocEntry] tree.
  static int countEntries(List<TocEntry> entries) {
    var count = 0;
    for (final e in entries) {
      count += 1 + countEntries(e.children);
    }
    return count;
  }

  /// Parses an HTML Table of Contents page (e.g. from EPUB `<guide type="toc">`)
  /// into [TocEntry] items using the provided [resolveTarget] callback.
  static List<TocEntry> extractFromHtmlTocPage({
    required String html,
    required String baseDir,
    required ({int chapterIndex, String? anchorId})? Function(
      String rawHref,
      String baseDir,
    ) resolveTarget,
  }) {
    final parsed = HtmlBlockParser.parse(html);
    final entries = <TocEntry>[];
    final seenKeys = <String>{};

    for (final block in parsed.blocks) {
      final linkRuns = block.runs
          .where((r) => r.linkHref != null && r.linkHref!.trim().isNotEmpty)
          .toList();
      if (linkRuns.isEmpty) continue;

      // Group consecutive runs that share the exact same href inside a block.
      String? activeHref;
      final labelBuf = StringBuffer();

      void flushLink() {
        final href = activeHref;
        final label = labelBuf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
        activeHref = null;
        labelBuf.clear();
        if (href == null || label.isEmpty) return;
        final lower = href.toLowerCase();
        if (lower.startsWith('http://') ||
            lower.startsWith('https://') ||
            lower.startsWith('mailto:')) {
          return;
        }
        final target = resolveTarget(href, baseDir);
        if (target == null) return;
        final dedupeKey =
            '${target.chapterIndex}#${(target.anchorId ?? '').toLowerCase()}|${label.toLowerCase()}';
        if (seenKeys.add(dedupeKey)) {
          entries.add(
            TocEntry(
              title: label,
              chapterIndex: target.chapterIndex,
              anchorId: target.anchorId,
            ),
          );
        }
      }

      for (final run in block.runs) {
        final href = run.linkHref?.trim();
        if (href == null || href.isEmpty) {
          flushLink();
          continue;
        }
        if (activeHref != null && activeHref != href) {
          flushLink();
        }
        activeHref = href;
        labelBuf.write(run.text);
      }
      flushLink();
    }

    return entries;
  }

  /// Scans parsed [chapters] for an in-book Table of Contents section/page
  /// containing internal links (`<a href="...">`) pointing to chapters/anchors.
  static List<TocEntry> detectFromInBookLinks(ParsedBookDocument doc) {
    if (doc.chapters.isEmpty) return const [];

    // Candidate chapters: any chapter whose title/first heading looks like a TOC,
    // plus the first 8 chapters (front matter where TOCs live).
    final candidateIndices = <int>{};
    for (var i = 0; i < doc.chapters.length; i++) {
      final ch = doc.chapters[i];
      if (i < 8) candidateIndices.add(i);
      if (_tocHeadingPattern.hasMatch(ch.title) ||
          (ch.sourceHref != null && _tocHeadingPattern.hasMatch(ch.sourceHref!))) {
        candidateIndices.add(i);
      } else {
        for (final b in ch.blocks.take(5)) {
          if (_tocHeadingPattern.hasMatch(b.plainText)) {
            candidateIndices.add(i);
            break;
          }
        }
      }
    }

    List<TocEntry> bestEntries = const [];
    var bestScore = 0;

    for (final chIdx in candidateIndices) {
      final ch = doc.chapters[chIdx];
      final looksLikeTocChapter = _tocHeadingPattern.hasMatch(ch.title) ||
          (ch.sourceHref != null && _tocHeadingPattern.hasMatch(ch.sourceHref!)) ||
          ch.blocks.take(6).any((b) => _tocHeadingPattern.hasMatch(b.plainText));

      final extracted = <TocEntry>[];
      final seenTargets = <String>{};
      final distinctDestinations = <String>{};

      for (final block in ch.blocks) {
        String? activeHref;
        final labelBuf = StringBuffer();

        void flushLink() {
          final href = activeHref;
          final label = labelBuf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
          activeHref = null;
          labelBuf.clear();
          if (href == null || label.isEmpty || label.length > 180) return;
          // Skip footnote references like [1], *
          if (RegExp(r'^[\[\(]?\d+[\]\)]?$|^\*+$').hasMatch(label)) return;
          final resolved = doc.resolveInternalLink(
            href,
            currentChapterIndex: chIdx,
          );
          if (resolved == null) return;
          // Ignore self-links pointing to the TOC chapter without an anchor.
          if (resolved.chapterIndex == chIdx && resolved.anchorId == null) {
            return;
          }
          // If pointing inside same chapter, require the anchor to actually exist.
          if (resolved.chapterIndex == chIdx && resolved.anchorId != null) {
            final exists = ch.blocks.any((b) => b.hasAnchor(resolved.anchorId!));
            if (!exists) return;
          }

          final destKey =
              '${resolved.chapterIndex}#${(resolved.anchorId ?? '').toLowerCase()}';
          final uniqueKey = '$destKey|${label.toLowerCase()}';
          if (seenTargets.add(uniqueKey)) {
            distinctDestinations.add(destKey);
            extracted.add(
              TocEntry(
                title: label,
                chapterIndex: resolved.chapterIndex,
                anchorId: resolved.anchorId,
              ),
            );
          }
        }

        for (final run in block.runs) {
          if (run.footnoteId != null) {
            flushLink();
            continue;
          }
          final href = run.linkHref?.trim();
          if (href == null || href.isEmpty) {
            flushLink();
            continue;
          }
          if (activeHref != null && activeHref != href) {
            flushLink();
          }
          activeHref = href;
          labelBuf.write(run.text);
        }
        flushLink();
      }

      // Require at least 2 distinct destinations (or 3 if chapter isn't explicitly titled TOC).
      final minRequired = looksLikeTocChapter ? 2 : 3;
      if (distinctDestinations.length >= minRequired) {
        final score =
            distinctDestinations.length * 10 + (looksLikeTocChapter ? 50 : 0);
        if (score > bestScore) {
          bestScore = score;
          bestEntries = extracted;
        }
      }
    }

    return bestEntries;
  }

  /// Extracts a TOC from heading blocks (`heading1` / `heading2` / `heading3`)
  /// across chapters, assigning synthetic anchor IDs on chapters if needed.
  static ({List<DocumentChapter> chapters, List<TocEntry> toc})
      extractFromHeadings(List<DocumentChapter> chapters) {
    final updatedChapters = <DocumentChapter>[];
    final toc = <TocEntry>[];

    for (final ch in chapters) {
      final newBlocks = <DocumentBlock>[];
      var headingIdx = 0;

      for (final block in ch.blocks) {
        final isHeading = block.type == DocumentBlockType.heading1 ||
            block.type == DocumentBlockType.heading2 ||
            block.type == DocumentBlockType.heading3;
        final text = block.plainText.trim();
        if (isHeading && text.isNotEmpty && text.length <= 160) {
          final anchor = block.anchorId ?? 'll_h_${ch.index}_${headingIdx++}';
          newBlocks.add(
            block.anchorId != null
                ? block
                : DocumentBlock(
                    type: block.type,
                    runs: block.runs,
                    imageKey: block.imageKey,
                    caption: block.caption,
                    anchorId: anchor,
                    extraAnchorIds: block.extraAnchorIds,
                  ),
          );
          toc.add(
            TocEntry(
              title: text,
              chapterIndex: ch.index,
              anchorId: anchor,
            ),
          );
        } else {
          newBlocks.add(block);
        }
      }

      updatedChapters.add(
        DocumentChapter(
          index: ch.index,
          title: ch.title,
          blocks: newBlocks,
          sourceHref: ch.sourceHref,
          footnotes: ch.footnotes,
        ),
      );
    }

    return (chapters: updatedChapters, toc: toc);
  }

  /// Rewrites MOBI/Kindle `filepos="00012345"` links into standard HTML anchor
  /// links (`href="#mobi_fp_12345"`) and inserts matching `<a id="mobi_fp_12345"/>`
  /// anchors at the corresponding byte offsets in the raw HTML stream.
  static String rewriteMobiFileposLinks(Uint8List rawBytes, String decodedHtml) {
    final fileposRx = RegExp(
      r'''\bfilepos\s*=\s*["']?0*(\d+)["']?''',
      caseSensitive: false,
    );
    final matches = fileposRx.allMatches(decodedHtml).toList();
    if (matches.isEmpty) return decodedHtml;

    final targetOffsets = <int>{};
    for (final m in matches) {
      final offset = int.tryParse(m.group(1)!);
      if (offset != null && offset >= 0 && offset < rawBytes.length) {
        targetOffsets.add(offset);
      }
    }
    if (targetOffsets.isEmpty) return decodedHtml;

    // Insert anchor markers at sorted byte offsets (avoiding splitting inside a `<...>` tag).
    final sortedOffsets = targetOffsets.toList()..sort();
    final out = BytesBuilder(copy: false);
    var cursor = 0;

    for (final offset in sortedOffsets) {
      var safePos = offset.clamp(cursor, rawBytes.length);
      // If safePos lands inside an open HTML tag `<...`, advance past `>`.
      final windowStart = (safePos - 256).clamp(cursor, safePos);
      var lastLt = -1;
      var lastGt = -1;
      for (var i = windowStart; i < safePos; i++) {
        if (rawBytes[i] == 0x3C) lastLt = i; // '<'
        if (rawBytes[i] == 0x3E) lastGt = i; // '>'
      }
      if (lastLt > lastGt) {
        // Inside an HTML tag; move right after `>`.
        var closePos = safePos;
        while (closePos < rawBytes.length && rawBytes[closePos] != 0x3E) {
          closePos++;
        }
        if (closePos < rawBytes.length) {
          safePos = closePos + 1;
        }
      }

      if (safePos > cursor) {
        out.add(rawBytes.sublist(cursor, safePos));
      }
      out.add(utf8.encode('<a id="mobi_fp_$offset"></a>'));
      cursor = safePos;
    }
    if (cursor < rawBytes.length) {
      out.add(rawBytes.sublist(cursor));
    }

    final withAnchors = utf8.decode(out.takeBytes(), allowMalformed: true);

    // Rewrite `<a ... filepos="000123" ...>` so it carries `href="#mobi_fp_123"`.
    return withAnchors.replaceAllMapped(fileposRx, (m) {
      final numStr = m.group(1)!;
      final offset = int.tryParse(numStr);
      if (offset == null) return m.group(0)!;
      return 'href="#mobi_fp_$offset"';
    });
  }
}
