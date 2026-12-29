import 'dart:math' as math;

import 'package:pdfrx/pdfrx.dart';

/// Result returned by [PdfTocDetector.detectOutline].
class PdfTocDetectionResult {
  const PdfTocDetectionResult({
    required this.nodes,
    required this.isAutoDetected,
  });

  final List<PdfOutlineNode> nodes;
  final bool isAutoDetected;
}

/// Candidate entry parsed from a printed Table of Contents page in a PDF.
class PrintedTocCandidate {
  const PrintedTocCandidate({
    required this.title,
    required this.printedPage,
  });

  final String title;
  final int printedPage;
}

/// Detects or reconstructs a navigable Table of Contents for PDF documents.
///
/// Detection priority:
/// 1. Native PDF outline / bookmarks via [PdfDocument.loadOutline].
/// 2. Internal PDF link annotations on front-matter Table of Contents pages.
/// 3. Printed Table of Contents lines (with dot leaders or tabular page numbers).
/// 4. Prominent chapter/part headings across pages as a final fallback.
abstract final class PdfTocDetector {
  static final RegExp _tocHeadingPattern = RegExp(
    r'\b(table\s+of\s+contents|contents|toc|sommaire|inhalt|'
    r'inhaltsverzeichnis|índice|indice|содержание|оглавление)\b|'
    r'目录|目錄|目次|목차|المحتويات|فهرس',
    caseSensitive: false,
  );

  static final RegExp _tocLeaderLinePattern = RegExp(
    r'^(.+?)\s*[.·…•_]{2,}\s*(\d{1,5})\s*$',
  );

  static final RegExp _tocTabOrSpacedLinePattern = RegExp(
    r'^(.+?)(?:\t|\s{2,})(\d{1,5})\s*$',
  );

  static final RegExp _trailingLeaderAndPagePattern = RegExp(
    r'(?:\s*[.·…•_]{2,}\s*|\t|\s{2,})\d{1,5}\s*$',
  );

  static final RegExp _trailingLeaderOnlyPattern = RegExp(
    r'\s*[.·…•_]{2,}\s*$',
  );

  static final RegExp _chapterHeadingPattern = RegExp(
    r'^(?:(?:chapter|ch\.?|part|book|section|appendix|unit|lesson|act|scene)\s+'
    r'(?:\d+|[IVXLCDM]+)\b[^\n]{0,90}|'
    r'(?:prologue|epilogue|preface|foreword|introduction|acknowledgements|'
    r'afterword|conclusion|bibliography|glossary|index))\s*$',
    caseSensitive: false,
  );

  /// Loads a PDF's embedded outline or falls back to automatic TOC detection.
  static Future<PdfTocDetectionResult> detectOutline(
    PdfDocument document,
  ) async {
    try {
      final nativeOutline = await document.loadOutline();
      if (nativeOutline.isNotEmpty) {
        return PdfTocDetectionResult(
          nodes: nativeOutline,
          isAutoDetected: false,
        );
      }
    } catch (_) {
      // Fall through to heuristic detection if native outline fails to load.
    }

    final totalPages = document.pages.length;
    if (totalPages == 0) {
      return const PdfTocDetectionResult(nodes: [], isAutoDetected: false);
    }

    final frontScanLimit = math.min(totalPages, 20);
    final loadedTexts = <int, PdfPageText>{};

    Future<PdfPageText?> loadPageTextSafe(PdfPage page) async {
      if (loadedTexts.containsKey(page.pageNumber)) {
        return loadedTexts[page.pageNumber];
      }
      try {
        final text = await page.loadText();
        loadedTexts[page.pageNumber] = text;
        return text;
      } catch (_) {
        return null;
      }
    }

    // Tier 1: Detect clickable internal links on TOC-like front pages.
    final linkNodes = await _detectFromInternalTocLinks(
      document: document,
      frontScanLimit: frontScanLimit,
      loadPageText: loadPageTextSafe,
    );
    if (linkNodes.isNotEmpty) {
      return PdfTocDetectionResult(nodes: linkNodes, isAutoDetected: true);
    }

    // Tier 2: Parse printed Table of Contents lines from front pages.
    final printedNodes = await _detectFromPrintedTocPages(
      document: document,
      frontScanLimit: frontScanLimit,
      loadPageText: loadPageTextSafe,
    );
    if (printedNodes.isNotEmpty) {
      return PdfTocDetectionResult(nodes: printedNodes, isAutoDetected: true);
    }

    // Tier 3: Fallback scan for standalone chapter/section headings.
    final headingNodes = await _detectFromPageHeadings(
      document: document,
      maxPagesToScan: math.min(totalPages, 80),
      loadPageText: loadPageTextSafe,
    );
    return PdfTocDetectionResult(
      nodes: headingNodes,
      isAutoDetected: headingNodes.isNotEmpty,
    );
  }

  /// Cleans a raw TOC line by collapsing whitespace and stripping trailing
  /// dot/dash leaders and trailing page numbers.
  static String cleanTocLabel(String raw) {
    var s = raw.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
    s = s.replaceFirst(_trailingLeaderAndPagePattern, '');
    s = s.replaceFirst(_trailingLeaderOnlyPattern, '');
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return s;
  }

  /// Extracts `(title, printedPage)` candidates from a page's plain text.
  static List<PrintedTocCandidate> extractPrintedTocCandidates(
    String pageText, {
    required int maxPageNumber,
  }) {
    if (maxPageNumber <= 0 || pageText.trim().isEmpty) {
      return const [];
    }

    final results = <PrintedTocCandidate>[];
    final seen = <String>{};

    for (final rawLine in pageText.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.length < 3) continue;

      final match =
          _tocLeaderLinePattern.firstMatch(line) ??
          _tocTabOrSpacedLinePattern.firstMatch(line);
      if (match == null) continue;

      final rawTitle = match.group(1) ?? '';
      final pageStr = match.group(2) ?? '';
      final pageNum = int.tryParse(pageStr);
      if (pageNum == null || pageNum < 1 || pageNum > maxPageNumber) {
        continue;
      }

      final title = cleanTocLabel(rawTitle);
      if (title.length < 2) continue;
      if (RegExp(r'^\d+$').hasMatch(title)) continue;
      if (_isPureTocHeading(title)) continue;

      final key = '${title.toLowerCase()}|$pageNum';
      if (seen.add(key)) {
        results.add(PrintedTocCandidate(title: title, printedPage: pageNum));
      }
    }

    return results;
  }

  static bool _isPureTocHeading(String text) {
    final trimmed = text.trim();
    if (trimmed.length > 40) return false;
    final match = _tocHeadingPattern.firstMatch(trimmed);
    return match != null && match.group(0)!.length >= trimmed.length - 4;
  }

  static Future<List<PdfOutlineNode>> _detectFromInternalTocLinks({
    required PdfDocument document,
    required int frontScanLimit,
    required Future<PdfPageText?> Function(PdfPage page) loadPageText,
  }) async {
    final collected = <PdfOutlineNode>[];
    final seenKeys = <String>{};
    var insideTocSequence = false;

    for (var i = 0; i < frontScanLimit; i++) {
      final page = document.pages[i];
      List<PdfLink> links;
      try {
        links = await page.loadLinks(
          compact: true,
          enableAutoLinkDetection: false,
        );
      } catch (_) {
        continue;
      }

      final internalLinks = links
          .where(
            (l) =>
                l.dest != null &&
                l.dest!.pageNumber >= 1 &&
                l.dest!.pageNumber <= document.pages.length &&
                l.dest!.pageNumber != page.pageNumber,
          )
          .toList();

      if (internalLinks.length < 2) {
        if (insideTocSequence && collected.isNotEmpty) {
          break;
        }
        continue;
      }

      final pageText = await loadPageText(page);
      if (pageText == null) continue;

      final hasTocHeading = _tocHeadingPattern.hasMatch(pageText.fullText);
      final distinctTargetPages = internalLinks
          .map((l) => l.dest!.pageNumber)
          .toSet();

      final qualifies =
          hasTocHeading ||
          insideTocSequence ||
          distinctTargetPages.length >= 3;
      if (!qualifies) continue;

      final pageNodes = <PdfOutlineNode>[];
      for (final link in internalLinks) {
        final label = _extractTextForLinkRects(pageText, link.rects);
        final cleaned = cleanTocLabel(label);
        if (cleaned.length < 2 || _isPureTocHeading(cleaned)) continue;

        final dest = link.dest!;
        final key = '${cleaned.toLowerCase()}|${dest.pageNumber}';
        if (seenKeys.add(key)) {
          pageNodes.add(
            PdfOutlineNode(
              title: cleaned,
              dest: dest,
              children: const [],
            ),
          );
        }
      }

      if (pageNodes.length >= 2) {
        insideTocSequence = true;
        collected.addAll(pageNodes);
      } else if (insideTocSequence && collected.isNotEmpty) {
        break;
      }
    }

    return collected;
  }

  static String _extractTextForLinkRects(
    PdfPageText pageText,
    List<PdfRect> rects,
  ) {
    if (rects.isEmpty || pageText.fragments.isEmpty) return '';
    final buf = StringBuffer();
    for (final fragment in pageText.fragments) {
      final fb = fragment.bounds;
      final overlaps = rects.any((r) => _rectsOverlap(fb, r));
      if (overlaps) {
        if (buf.isNotEmpty) buf.write(' ');
        buf.write(fragment.text);
      }
    }
    return buf.toString();
  }

  static bool _rectsOverlap(PdfRect a, PdfRect b) {
    const pad = 2.0;
    final horizontal = a.right + pad >= b.left && b.right + pad >= a.left;
    final vertical = a.top + pad >= b.bottom && b.top + pad >= a.bottom;
    return horizontal && vertical;
  }

  static Future<List<PdfOutlineNode>> _detectFromPrintedTocPages({
    required PdfDocument document,
    required int frontScanLimit,
    required Future<PdfPageText?> Function(PdfPage page) loadPageText,
  }) async {
    final allCandidates = <PrintedTocCandidate>[];
    final seen = <String>{};
    var tocEndPageNumber = 0;
    var foundTocStart = false;

    for (var i = 0; i < frontScanLimit; i++) {
      final page = document.pages[i];
      final pageText = await loadPageText(page);
      if (pageText == null) continue;

      final fullText = pageText.fullText;
      final hasTocHeading = _tocHeadingPattern.hasMatch(fullText);
      final candidates = extractPrintedTocCandidates(
        fullText,
        maxPageNumber: document.pages.length,
      );

      final qualifies =
          (hasTocHeading && candidates.length >= 2) ||
          (foundTocStart && candidates.length >= 2) ||
          candidates.length >= 4;

      if (qualifies) {
        foundTocStart = true;
        tocEndPageNumber = page.pageNumber;
        for (final c in candidates) {
          final key = '${c.title.toLowerCase()}|${c.printedPage}';
          if (seen.add(key)) {
            allCandidates.add(c);
          }
        }
      } else if (foundTocStart) {
        break;
      }
    }

    if (allCandidates.length < 2) return const [];

    // Estimate offset between printed page numbers and 1-based PDF page indices.
    var pageOffset = 0;
    final first = allCandidates.first;
    if (first.printedPage <= tocEndPageNumber &&
        tocEndPageNumber < document.pages.length) {
      pageOffset = tocEndPageNumber;
    }

    return [
      for (final c in allCandidates)
        PdfOutlineNode(
          title: c.title,
          dest: PdfDest(
            (c.printedPage + pageOffset).clamp(1, document.pages.length),
            PdfDestCommand.fit,
            null,
          ),
          children: const [],
        ),
    ];
  }

  static Future<List<PdfOutlineNode>> _detectFromPageHeadings({
    required PdfDocument document,
    required int maxPagesToScan,
    required Future<PdfPageText?> Function(PdfPage page) loadPageText,
  }) async {
    final nodes = <PdfOutlineNode>[];
    final seen = <String>{};

    for (var i = 0; i < maxPagesToScan; i++) {
      final page = document.pages[i];
      final pageText = await loadPageText(page);
      if (pageText == null) continue;

      final lines = pageText.fullText
          .split(RegExp(r'\r?\n'))
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .take(8);

      for (final line in lines) {
        if (line.length < 3 || line.length > 100) continue;
        if (!_chapterHeadingPattern.hasMatch(line)) continue;

        final cleaned = cleanTocLabel(line);
        final key = '${cleaned.toLowerCase()}|${page.pageNumber}';
        if (seen.add(key)) {
          nodes.add(
            PdfOutlineNode(
              title: cleaned,
              dest: PdfDest(page.pageNumber, PdfDestCommand.fit, null),
              children: const [],
            ),
          );
          break;
        }
      }
    }

    return nodes.length >= 2 ? nodes : const [];
  }
}
