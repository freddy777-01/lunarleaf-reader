import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/reader_settings.dart';
import 'parsed_document.dart';

/// A single screen-fitted page inside a chapter.
class RenderedPage {
  const RenderedPage({
    required this.pageIndex,
    required this.blocks,
    required this.wordCount,
    this.startBlockIndex = 0,
    this.endBlockIndex = 0,
  });

  final int pageIndex;
  final List<DocumentBlock> blocks;
  final int wordCount;

  /// Inclusive source block index range in [DocumentChapter.blocks].
  final int startBlockIndex;
  final int endBlockIndex;

  bool hasAnchor(String anchorId) => blocks.any((b) => b.hasAnchor(anchorId));
}

/// Slices a [DocumentChapter] into exact screen-fitted [RenderedPage]s using
/// Flutter's [TextPainter] so typography, margins, line height, OS text scale,
/// inline styles, images, and viewport changes always produce well-filled,
/// unclipped book pages.
class ChapterPaginator {
  static List<RenderedPage> paginate({
    required DocumentChapter chapter,
    required Size pageContentSize,
    required ReaderSettings settings,
    required TextDirection textDirection,
    TextScaler textScaler = TextScaler.noScaling,
    Map<String, Uint8List>? images,
    Set<String> sectionBreakAnchors = const {},
  }) {
    final maxWidth = pageContentSize.width.clamp(120.0, 2000.0);
    // Keep vertical buffer tight so pages fill cleanly down to the bottom margin.
    final maxHeight = (pageContentSize.height - 4.0).clamp(120.0, 4000.0);
    final bodyLineEst =
        settings.fontSize * settings.lineHeight * textScaler.scale(1.0);
    final normalizedBreaks = sectionBreakAnchors
        .map((a) => a.trim().toLowerCase())
        .where((a) => a.isNotEmpty)
        .toSet();

    final pages = <RenderedPage>[];
    var currentBlocks = <DocumentBlock>[];
    var currentStartBlockIdx = 0;
    var currentEndBlockIdx = 0;
    var usedHeight = 0.0;

    void addBlockToCurrent(DocumentBlock block, int sourceIdx) {
      if (currentBlocks.isEmpty) {
        currentStartBlockIdx = sourceIdx;
      }
      currentEndBlockIdx = sourceIdx;
      currentBlocks.add(block);
    }

    void flushPage() {
      if (currentBlocks.isEmpty) return;
      final words = currentBlocks.fold<int>(0, (sum, b) {
        final t = b.plainText.trim();
        return sum + (t.isEmpty ? 0 : t.split(RegExp(r'\s+')).length);
      });
      pages.add(
        RenderedPage(
          pageIndex: pages.length,
          blocks: List<DocumentBlock>.unmodifiable(currentBlocks),
          wordCount: words,
          startBlockIndex: currentStartBlockIdx,
          endBlockIndex: currentEndBlockIdx,
        ),
      );
      currentBlocks = <DocumentBlock>[];
      usedHeight = 0.0;
    }

    for (var blockIdx = 0; blockIdx < chapter.blocks.length; blockIdx++) {
      final rawBlock = chapter.blocks[blockIdx];
      // Start every anchored TOC section cleanly at the top of a fresh page
      // (matching Moon+ Reader section pagination).
      if (normalizedBreaks.isNotEmpty &&
          currentBlocks.isNotEmpty &&
          rawBlock.allAnchorIds.any(
            (id) => normalizedBreaks.contains(id.trim().toLowerCase()),
          )) {
        flushPage();
      }

      if (rawBlock.type == DocumentBlockType.divider) {
        const dividerHeight = 40.0;
        if (usedHeight + dividerHeight > maxHeight &&
            currentBlocks.isNotEmpty) {
          flushPage();
        }
        addBlockToCurrent(rawBlock, blockIdx);
        usedHeight += dividerHeight;
        continue;
      }

      if (rawBlock.type == DocumentBlockType.image) {
        final imageHeight = _estimateImageHeight(
          block: rawBlock,
          maxWidth: maxWidth,
          maxPageHeight: maxHeight,
          settings: settings,
          images: images,
        );
        if (imageHeight <= 0) {
          // Image not present in archive -> renders as SizedBox.shrink().
          if (rawBlock.allAnchorIds.isNotEmpty) {
            addBlockToCurrent(rawBlock, blockIdx);
          }
          continue;
        }
        if (usedHeight + imageHeight > maxHeight && currentBlocks.isNotEmpty) {
          flushPage();
        }
        addBlockToCurrent(rawBlock, blockIdx);
        usedHeight += imageHeight;
        continue;
      }

      final block = _prepareBlock(rawBlock, settings);
      final blockWidth = _effectiveBlockWidth(block.type, maxWidth);
      final style = textStyleForBlock(block.type, settings);
      final isHeading =
          block.type == DocumentBlockType.heading1 ||
          block.type == DocumentBlockType.heading2 ||
          block.type == DocumentBlockType.heading3;
      final spacingBefore = _spacingBefore(block.type);
      final spacingAfter = _spacingAfter(block.type, settings);
      final textAlign = _alignForBlock(block.type, settings);

      // Fast path: measure full block first.
      final fullSpan = _buildMeasureSpan(
        block.runs,
        block.type,
        style,
        settings,
        indentFirstLine: !block.isContinuation,
      );
      final fullHeight = _measureHeight(
        fullSpan,
        maxWidth: blockWidth,
        textDirection: textDirection,
        textAlign: textAlign,
        textScaler: textScaler,
      );

      // Orphan-heading guard: if a heading would land near the very bottom of
      // a non-empty page without room for ~2 lines of following body text,
      // start the heading cleanly at the top of the next page.
      if (isHeading &&
          currentBlocks.isNotEmpty &&
          usedHeight + spacingBefore + fullHeight + spacingAfter +
                  bodyLineEst * 2.0 >
              maxHeight) {
        flushPage();
      }

      if (usedHeight + spacingBefore + fullHeight + spacingAfter <= maxHeight) {
        addBlockToCurrent(block, blockIdx);
        usedHeight += spacingBefore + fullHeight + spacingAfter;
        continue;
      }

      // Headings that fit on a fresh page move intact rather than splitting.
      if (isHeading &&
          currentBlocks.isNotEmpty &&
          spacingBefore + fullHeight + spacingAfter <= maxHeight) {
        flushPage();
        addBlockToCurrent(block, blockIdx);
        usedHeight += spacingBefore + fullHeight + spacingAfter;
        continue;
      }

      // Body blocks (paragraphs, blockquotes, list items, code):
      // Flow smoothly across page breaks line-by-line instead of leaving
      // empty gaps at the bottom of pages.
      final lineEst =
          (style.fontSize ?? settings.fontSize) *
          (style.height ?? 1.4) *
          textScaler.scale(1.0);
      var remainingRuns = block.runs;
      var isContinuation = block.isContinuation;

      while (remainingRuns.isNotEmpty) {
        final topPad = isContinuation ? 0.0 : spacingBefore;
        final available = (maxHeight - usedHeight - topPad).clamp(
          0.0,
          maxHeight,
        );

        // If less than one line fits in the remaining space on a non-empty page,
        // start this paragraph cleanly on the next page.
        if (currentBlocks.isNotEmpty && available < lineEst * 1.15) {
          flushPage();
          continue;
        }

        final (fittedRuns, leftoverRuns, measuredHeight) =
            _splitRunsToFitHeight(
              runs: remainingRuns,
              blockType: block.type,
              style: style,
              settings: settings,
              maxWidth: blockWidth,
              maxHeight: available < lineEst ? maxHeight : available,
              textDirection: textDirection,
              textAlign: textAlign,
              textScaler: textScaler,
              indentFirstLine: !isContinuation,
            );

        if (fittedRuns.isEmpty) {
          if (currentBlocks.isNotEmpty) {
            flushPage();
            continue;
          }
          // Safety guard: force-place at least one chunk so pagination terminates.
          addBlockToCurrent(
            DocumentBlock(
              type: block.type,
              runs: remainingRuns,
              anchorId: isContinuation ? null : block.anchorId,
              extraAnchorIds: isContinuation ? const [] : block.extraAnchorIds,
              isContinuation: isContinuation,
            ),
            blockIdx,
          );
          flushPage();
          break;
        }

        addBlockToCurrent(
          DocumentBlock(
            type: block.type,
            runs: fittedRuns,
            anchorId: isContinuation ? null : block.anchorId,
            extraAnchorIds: isContinuation ? const [] : block.extraAnchorIds,
            isContinuation: isContinuation,
          ),
          blockIdx,
        );
        usedHeight +=
            topPad + measuredHeight + (leftoverRuns.isEmpty ? spacingAfter : 0);

        remainingRuns = leftoverRuns;
        isContinuation = true;
        if (remainingRuns.isNotEmpty) {
          flushPage();
        }
      }
    }

    flushPage();

    if (pages.isEmpty) {
      pages.add(const RenderedPage(pageIndex: 0, blocks: [], wordCount: 0));
    }
    return pages;
  }

  /// Estimates an image block's rendered height using fast PNG/JPEG/GIF header
  /// inspection so tiny ornaments/icons don't cause false page breaks and
  /// missing images reserve 0px.
  static double _estimateImageHeight({
    required DocumentBlock block,
    required double maxWidth,
    required double maxPageHeight,
    required ReaderSettings settings,
    Map<String, Uint8List>? images,
  }) {
    const verticalPadding = 20.0;
    final captionHeight =
        (block.caption != null && block.caption!.isNotEmpty)
            ? (settings.fontSize * 0.78 * 1.4 + 6.0)
            : 0.0;

    if (images != null) {
      final bytes = block.imageKey != null ? images[block.imageKey] : null;
      if (bytes == null || bytes.isEmpty) return 0.0;
      final dims = decodeImageDimensions(bytes);
      if (dims != null && dims.width > 0 && dims.height > 0) {
        final aspect = dims.height / dims.width;
        // Image.memory uses natural size up to maxWidth and maxHeight 260.
        final displayWidth =
            dims.width < maxWidth ? dims.width.toDouble() : maxWidth;
        final displayHeight = (displayWidth * aspect).clamp(16.0, 260.0);
        return displayHeight + verticalPadding + captionHeight;
      }
    }

    final fallbackHeight = (maxPageHeight * 0.38).clamp(120.0, 260.0);
    return fallbackHeight + verticalPadding + captionHeight;
  }

  /// Fast header-only dimension decoder for PNG, GIF, and JPEG images.
  static ({int width, int height})? decodeImageDimensions(Uint8List bytes) {
    if (bytes.length < 10) return null;

    // PNG: 8-byte signature + IHDR chunk (width at 16..19, height at 20..23)
    if (bytes.length >= 24 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      final bd = ByteData.sublistView(bytes, 16, 24);
      final w = bd.getUint32(0, Endian.big);
      final h = bd.getUint32(4, Endian.big);
      if (w > 0 && h > 0) return (width: w, height: h);
      return null;
    }

    // GIF: 'GIF87a' or 'GIF89a', width at 6..7, height at 8..9 (little-endian)
    if (bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46) {
      final w = bytes[6] | (bytes[7] << 8);
      final h = bytes[8] | (bytes[9] << 8);
      if (w > 0 && h > 0) return (width: w, height: h);
      return null;
    }

    // JPEG: scan SOF0/SOF1/SOF2 markers (0xFFC0..0xFFC3)
    if (bytes[0] == 0xFF && bytes[1] == 0xD8) {
      var i = 2;
      while (i + 9 < bytes.length) {
        if (bytes[i] != 0xFF) {
          i++;
          continue;
        }
        while (i < bytes.length && bytes[i] == 0xFF) {
          i++;
        }
        if (i >= bytes.length) break;
        final marker = bytes[i++];
        if (marker == 0xD8 || marker == 0xD9 || marker == 0x01) continue;
        if (i + 2 > bytes.length) break;
        final segLen = (bytes[i] << 8) | bytes[i + 1];
        if (segLen < 2 || i + segLen > bytes.length) break;
        if ((marker >= 0xC0 && marker <= 0xC3) ||
            (marker >= 0xC5 && marker <= 0xC7) ||
            (marker >= 0xC9 && marker <= 0xCB) ||
            (marker >= 0xCD && marker <= 0xCF)) {
          if (i + 7 <= bytes.length) {
            final h = (bytes[i + 3] << 8) | bytes[i + 4];
            final w = (bytes[i + 5] << 8) | bytes[i + 6];
            if (w > 0 && h > 0) return (width: w, height: h);
          }
          break;
        }
        i += segLen;
      }
    }

    return null;
  }

  static TextStyle textStyleForBlock(
    DocumentBlockType type,
    ReaderSettings settings, {
    Color? color,
  }) {
    final multiplier = switch (type) {
      DocumentBlockType.heading1 => 1.45,
      DocumentBlockType.heading2 => 1.26,
      DocumentBlockType.heading3 => 1.12,
      DocumentBlockType.code => 0.85,
      _ => 1.0,
    };
    final isHeading =
        type == DocumentBlockType.heading1 ||
        type == DocumentBlockType.heading2 ||
        type == DocumentBlockType.heading3;

    return TextStyle(
      fontFamily: type == DocumentBlockType.code
          ? 'monospace'
          : settings.effectiveFlutterFontFamily,
      fontSize: settings.fontSize * multiplier,
      fontWeight: isHeading ? FontWeight.w700 : settings.fontWeight,
      fontStyle: settings.italic ? FontStyle.italic : FontStyle.normal,
      height: settings.lineHeight,
      letterSpacing: settings.letterSpacing,
      wordSpacing: settings.wordSpacing,
      color: color,
    );
  }

  /// Inserts Unicode soft hyphens (`\u00AD`) inside long English/Latin words
  /// so justified text wraps smoothly with fewer wide gaps.
  static String applySoftHyphenation(String text) {
    return text.replaceAllMapped(RegExp(r'\b[A-Za-z]{8,}\b'), (m) {
      final word = m.group(0)!;
      final out = StringBuffer();
      for (var i = 0; i < word.length; i++) {
        out.write(word[i]);
        if (i >= 2 &&
            i < word.length - 3 &&
            _isVowel(word[i]) &&
            !_isVowel(word[i + 1])) {
          out.write('\u00AD');
        }
      }
      return out.toString();
    });
  }

  static bool _isVowel(String ch) => 'aeiouyAEIOUY'.contains(ch);

  static DocumentBlock _prepareBlock(
    DocumentBlock block,
    ReaderSettings settings,
  ) {
    if (!settings.hyphenation || block.type == DocumentBlockType.code) {
      return block;
    }
    return DocumentBlock(
      type: block.type,
      imageKey: block.imageKey,
      caption: block.caption,
      anchorId: block.anchorId,
      extraAnchorIds: block.extraAnchorIds,
      isContinuation: block.isContinuation,
      runs: [
        for (final r in block.runs)
          TextRun(
            text: applySoftHyphenation(r.text),
            bold: r.bold,
            italic: r.italic,
            underline: r.underline,
            monospace: r.monospace,
            footnoteId: r.footnoteId,
            linkHref: r.linkHref,
          ),
      ],
    );
  }

  static double _effectiveBlockWidth(DocumentBlockType type, double maxWidth) {
    return switch (type) {
      DocumentBlockType.blockquote => (maxWidth - 29).clamp(80.0, maxWidth),
      DocumentBlockType.code => (maxWidth - 24).clamp(80.0, maxWidth),
      DocumentBlockType.listItem => (maxWidth - 28).clamp(80.0, maxWidth),
      _ => maxWidth,
    };
  }

  static double _spacingBefore(DocumentBlockType type) {
    return switch (type) {
      DocumentBlockType.heading1 ||
      DocumentBlockType.heading2 ||
      DocumentBlockType.heading3 => 12.0,
      DocumentBlockType.blockquote => 16.0,
      DocumentBlockType.code => 20.0,
      _ => 0.0,
    };
  }

  static double _spacingAfter(DocumentBlockType type, ReaderSettings settings) {
    return switch (type) {
      DocumentBlockType.heading1 ||
      DocumentBlockType.heading2 ||
      DocumentBlockType.heading3 => 8.0,
      DocumentBlockType.blockquote => 16.0,
      DocumentBlockType.code => 20.0,
      DocumentBlockType.listItem => 6.0,
      _ => settings.paragraphSpacing,
    };
  }

  static TextAlign _alignForBlock(
    DocumentBlockType type,
    ReaderSettings settings,
  ) {
    if (type == DocumentBlockType.heading1 ||
        type == DocumentBlockType.heading2 ||
        type == DocumentBlockType.heading3 ||
        type == DocumentBlockType.code) {
      return TextAlign.start;
    }
    return settings.textAlign.flutterAlign;
  }

  static String _indentString(
    DocumentBlockType type,
    ReaderSettings settings, {
    required bool indentFirstLine,
  }) {
    if (!indentFirstLine ||
        type != DocumentBlockType.paragraph ||
        settings.firstLineIndent <= 0) {
      return '';
    }
    return '\u2003' *
        (settings.firstLineIndent / (settings.fontSize * 0.9))
            .round()
            .clamp(1, 4);
  }

  static TextSpan _buildMeasureSpan(
    List<TextRun> runs,
    DocumentBlockType type,
    TextStyle baseStyle,
    ReaderSettings settings, {
    required bool indentFirstLine,
  }) {
    final indentSpaces = _indentString(
      type,
      settings,
      indentFirstLine: indentFirstLine,
    );

    return TextSpan(
      style: baseStyle,
      children: [
        if (indentSpaces.isNotEmpty) TextSpan(text: indentSpaces),
        for (final run in runs)
          TextSpan(
            text: run.text,
            style: TextStyle(
              fontWeight: run.bold ? FontWeight.w700 : null,
              fontStyle: run.italic ? FontStyle.italic : null,
              fontFamily: run.monospace ? 'monospace' : null,
            ),
          ),
      ],
    );
  }

  static double _measureHeight(
    TextSpan span, {
    required double maxWidth,
    required TextDirection textDirection,
    required TextAlign textAlign,
    required TextScaler textScaler,
  }) {
    final painter = TextPainter(
      text: span,
      textDirection: textDirection,
      textAlign: textAlign,
      textScaler: textScaler,
    )..layout(maxWidth: maxWidth);
    final h = painter.height;
    painter.dispose();
    return h;
  }

  static (List<TextRun> fitted, List<TextRun> leftover, double height)
  _splitRunsToFitHeight({
    required List<TextRun> runs,
    required DocumentBlockType blockType,
    required TextStyle style,
    required ReaderSettings settings,
    required double maxWidth,
    required double maxHeight,
    required TextDirection textDirection,
    required TextAlign textAlign,
    required TextScaler textScaler,
    required bool indentFirstLine,
  }) {
    final flatText = runs.map((r) => r.text).join();
    if (flatText.isEmpty) return (const [], const [], 0.0);

    final indentPrefix = _indentString(
      blockType,
      settings,
      indentFirstLine: indentFirstLine,
    );
    final span = _buildMeasureSpan(
      runs,
      blockType,
      style,
      settings,
      indentFirstLine: indentFirstLine,
    );

    final painter = TextPainter(
      text: span,
      textDirection: textDirection,
      textAlign: textAlign,
      textScaler: textScaler,
    )..layout(maxWidth: maxWidth);

    final metrics = painter.computeLineMetrics();
    var accHeight = 0.0;
    var fittingLines = 0;
    for (final line in metrics) {
      if (accHeight + line.height > maxHeight) break;
      accHeight += line.height;
      fittingLines++;
    }

    if (fittingLines == 0) {
      painter.dispose();
      return (const [], runs, 0.0);
    }
    if (fittingLines >= metrics.length) {
      final h = painter.height;
      painter.dispose();
      return (runs, const [], h);
    }

    // Find exact character cutoff at the end of the last fitting line.
    final lastLine = metrics[fittingLines - 1];
    final pos = painter.getPositionForOffset(
      Offset(maxWidth, lastLine.baseline),
    );
    painter.dispose();

    var splitAt = (pos.offset - indentPrefix.length).clamp(1, flatText.length);
    // Avoid splitting mid-word when a nearby whitespace exists.
    if (splitAt < flatText.length && flatText[splitAt] != ' ') {
      final prevSpace = flatText.lastIndexOf(' ', splitAt);
      if (prevSpace > 0 && splitAt - prevSpace <= 28) {
        splitAt = prevSpace + 1;
      }
    }

    final fitted = <TextRun>[];
    final leftover = <TextRun>[];
    var cursor = 0;
    for (final run in runs) {
      final runEnd = cursor + run.text.length;
      if (runEnd <= splitAt) {
        fitted.add(run);
      } else if (cursor >= splitAt) {
        leftover.add(run);
      } else {
        final cut = splitAt - cursor;
        final leftPart = run.text.substring(0, cut).trimRight();
        final rightPart = run.text.substring(cut).trimLeft();
        if (leftPart.isNotEmpty) {
          fitted.add(_copyRunWithText(run, leftPart));
        }
        if (rightPart.isNotEmpty) {
          leftover.add(_copyRunWithText(run, rightPart));
        }
      }
      cursor = runEnd;
    }

    return (fitted, leftover, accHeight);
  }

  static TextRun _copyRunWithText(TextRun run, String text) {
    return TextRun(
      text: text,
      bold: run.bold,
      italic: run.italic,
      underline: run.underline,
      monospace: run.monospace,
      footnoteId: run.footnoteId,
      linkHref: run.linkHref,
    );
  }
}
