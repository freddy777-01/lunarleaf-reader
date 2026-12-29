import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'html_block_parser.dart';
import 'parsed_document.dart';
import 'toc_detector.dart';
import 'txt_engine.dart';

/// Parses HTML, MHTML, Markdown (MD), and RTF documents into [ParsedBookDocument].
class MarkupDocumentEngine {
  static Future<ParsedBookDocument> parseHtmlFile(String filePath) async {
    final bytes = await File(filePath).readAsBytes();
    final content = TxtEngine.decodeSmartEncoding(bytes);
    final ext = p.extension(filePath).toLowerCase();
    if (ext == '.mhtml' || ext == '.mht') {
      return parseMhtmlString(
        content,
        fallbackTitle: p.basenameWithoutExtension(filePath),
      );
    }
    return parseHtmlString(
      content,
      fallbackTitle: p.basenameWithoutExtension(filePath),
    );
  }

  static ParsedBookDocument parseHtmlString(
    String html, {
    String fallbackTitle = 'Untitled HTML',
    Map<String, Uint8List> images = const {},
  }) {
    final titleMatch = RegExp(
      r'<title[^>]*>([\s\S]*?)</title>',
      caseSensitive: false,
    ).firstMatch(html);
    final extractedTitle = titleMatch == null
        ? ''
        : HtmlBlockParser.stripHtmlTags(titleMatch.group(1)!).trim();
    final title = extractedTitle.isNotEmpty ? extractedTitle : fallbackTitle;

    final parsed = HtmlBlockParser.parse(html);
    return _buildChaptersFromBlocks(
      title: title,
      blocks: parsed.blocks,
      direction: parsed.direction,
      images: images,
      footnotes: parsed.footnotes,
    );
  }

  static ParsedBookDocument parseMhtmlString(
    String mhtml, {
    String fallbackTitle = 'Untitled Web Archive',
  }) {
    final boundaryMatch = RegExp(
      r'boundary="?([^"\r\n;]+)"?',
      caseSensitive: false,
    ).firstMatch(mhtml);
    if (boundaryMatch == null) {
      return parseHtmlString(mhtml, fallbackTitle: fallbackTitle);
    }

    final boundary = '--${boundaryMatch.group(1)!}';
    final parts = mhtml.split(boundary);
    String? htmlPart;
    final images = <String, Uint8List>{};

    for (final rawPart in parts) {
      final sepIdx = rawPart.contains('\r\n\r\n')
          ? rawPart.indexOf('\r\n\r\n')
          : rawPart.indexOf('\n\n');
      if (sepIdx < 0) continue;

      final headerText = rawPart.substring(0, sepIdx);
      final bodyText = rawPart.substring(sepIdx).trim();
      final contentType = RegExp(
        r'Content-Type:\s*([^\r\n;]+)',
        caseSensitive: false,
      ).firstMatch(headerText)?.group(1)?.trim().toLowerCase();
      final encoding = RegExp(
        r'Content-Transfer-Encoding:\s*([^\r\n;]+)',
        caseSensitive: false,
      ).firstMatch(headerText)?.group(1)?.trim().toLowerCase();
      final contentLocation = RegExp(
        r'Content-Location:\s*([^\r\n]+)',
        caseSensitive: false,
      ).firstMatch(headerText)?.group(1)?.trim();

      if (contentType == 'text/html' && htmlPart == null) {
        if (encoding == 'quoted-printable') {
          htmlPart = _decodeQuotedPrintable(bodyText);
        } else if (encoding == 'base64') {
          htmlPart = utf8.decode(
            base64Decode(bodyText.replaceAll(RegExp(r'\s+'), '')),
            allowMalformed: true,
          );
        } else {
          htmlPart = bodyText;
        }
      } else if (contentType != null &&
          contentType.startsWith('image/') &&
          encoding == 'base64' &&
          contentLocation != null) {
        try {
          images[contentLocation] =
              base64Decode(bodyText.replaceAll(RegExp(r'\s+'), ''));
        } catch (_) {}
      }
    }

    return parseHtmlString(
      htmlPart ?? mhtml,
      fallbackTitle: fallbackTitle,
      images: images,
    );
  }

  static Future<ParsedBookDocument> parseMarkdownFile(String filePath) async {
    final bytes = await File(filePath).readAsBytes();
    return parseMarkdownString(
      TxtEngine.decodeSmartEncoding(bytes),
      fallbackTitle: p.basenameWithoutExtension(filePath).replaceAll('_', ' '),
    );
  }

  static ParsedBookDocument parseMarkdownString(
    String markdown, {
    String fallbackTitle = 'Untitled Markdown',
  }) {
    final normalized = markdown.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = normalized.split('\n');
    final blocks = <DocumentBlock>[];
    String? docTitle;

    var inCodeFence = false;
    final codeBuffer = StringBuffer();
    final paraBuffer = StringBuffer();

    void flushParagraph() {
      final text = paraBuffer.toString().trim();
      paraBuffer.clear();
      if (text.isNotEmpty) {
        blocks.add(
          DocumentBlock(
            type: DocumentBlockType.paragraph,
            runs: _parseMarkdownInline(text),
          ),
        );
      }
    }

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.startsWith('```')) {
        flushParagraph();
        if (inCodeFence) {
          blocks.add(
            DocumentBlock(
              type: DocumentBlockType.code,
              runs: [TextRun(text: codeBuffer.toString().trimRight(), monospace: true)],
            ),
          );
          codeBuffer.clear();
          inCodeFence = false;
        } else {
          inCodeFence = true;
        }
        continue;
      }
      if (inCodeFence) {
        codeBuffer.writeln(line);
        continue;
      }

      if (trimmed.isEmpty) {
        flushParagraph();
        continue;
      }

      final headingMatch = RegExp(r'^(#{1,6})\s+(.+)$').firstMatch(trimmed);
      if (headingMatch != null) {
        flushParagraph();
        final level = headingMatch.group(1)!.length;
        final text = headingMatch.group(2)!.trim();
        docTitle ??= level == 1 ? text : null;
        final type = switch (level) {
          1 => DocumentBlockType.heading1,
          2 => DocumentBlockType.heading2,
          _ => DocumentBlockType.heading3,
        };
        blocks.add(
          DocumentBlock(
            type: type,
            runs: _parseMarkdownInline(text, baseBold: true),
          ),
        );
        continue;
      }

      if (RegExp(r'^(-{3,}|\*{3,}|_{3,})$').hasMatch(trimmed)) {
        flushParagraph();
        blocks.add(const DocumentBlock(type: DocumentBlockType.divider));
        continue;
      }

      if (trimmed.startsWith('>')) {
        flushParagraph();
        final quote = trimmed.replaceFirst(RegExp(r'^>\s*'), '');
        blocks.add(
          DocumentBlock(
            type: DocumentBlockType.blockquote,
            runs: _parseMarkdownInline(quote, baseItalic: true),
          ),
        );
        continue;
      }

      final listMatch = RegExp(r'^(?:[-*+]|\d+\.)\s+(.+)$').firstMatch(trimmed);
      if (listMatch != null) {
        flushParagraph();
        blocks.add(
          DocumentBlock(
            type: DocumentBlockType.listItem,
            runs: _parseMarkdownInline(listMatch.group(1)!),
          ),
        );
        continue;
      }

      if (paraBuffer.isNotEmpty) paraBuffer.write(' ');
      paraBuffer.write(trimmed);
    }

    flushParagraph();
    if (inCodeFence && codeBuffer.isNotEmpty) {
      blocks.add(
        DocumentBlock(
          type: DocumentBlockType.code,
          runs: [TextRun(text: codeBuffer.toString().trimRight(), monospace: true)],
        ),
      );
    }

    return _buildChaptersFromBlocks(
      title: docTitle ?? fallbackTitle,
      blocks: blocks,
      direction: HtmlBlockParser.detectDirectionFromText(normalized),
    );
  }

  static Future<ParsedBookDocument> parseRtfFile(String filePath) async {
    final bytes = await File(filePath).readAsBytes();
    return parseRtfString(
      latin1.decode(bytes, allowInvalid: true),
      fallbackTitle: p.basenameWithoutExtension(filePath).replaceAll('_', ' '),
    );
  }

  static ParsedBookDocument parseRtfString(
    String rtf, {
    String fallbackTitle = 'Untitled RTF',
  }) {
    final text = _decodeRtfToPlainText(rtf);
    return TxtEngine.parseString(text, title: fallbackTitle);
  }

  static String _decodeRtfToPlainText(String rtf) {
    final out = StringBuffer();
    final skipDestinations = <String>{
      'fonttbl',
      'colortbl',
      'stylesheet',
      'info',
      'pict',
      'object',
      'header',
      'footer',
      'listtable',
      'listoverridetable',
    };

    var i = 0;
    var depth = 0;
    int? skipUntilDepth;

    while (i < rtf.length) {
      final ch = rtf[i];
      if (ch == '{') {
        depth++;
        i++;
        continue;
      }
      if (ch == '}') {
        if (skipUntilDepth != null && depth == skipUntilDepth) {
          skipUntilDepth = null;
        }
        if (depth > 0) depth--;
        i++;
        continue;
      }
      if (ch == '\r' || ch == '\n') {
        i++;
        continue;
      }

      if (ch == r'\') {
        if (i + 1 >= rtf.length) break;
        final next = rtf[i + 1];
        if (next == '{' || next == '}' || next == r'\') {
          if (skipUntilDepth == null) out.write(next);
          i += 2;
          continue;
        }
        if (next == '~') {
          if (skipUntilDepth == null) out.write(' ');
          i += 2;
          continue;
        }
        if (next == '*') {
          skipUntilDepth ??= depth;
          i += 2;
          continue;
        }
        if (next == "'" && i + 3 < rtf.length) {
          final hex = rtf.substring(i + 2, i + 4);
          final code = int.tryParse(hex, radix: 16);
          if (code != null && skipUntilDepth == null) {
            out.writeCharCode(code);
          }
          i += 4;
          continue;
        }

        // Control word: \[a-z]+[-0-9]*[ ]?
        var j = i + 1;
        while (j < rtf.length && RegExp(r'[a-zA-Z]').hasMatch(rtf[j])) {
          j++;
        }
        final word = rtf.substring(i + 1, j);
        var k = j;
        if (k < rtf.length && (rtf[k] == '-' || RegExp(r'[0-9]').hasMatch(rtf[k]))) {
          k++;
          while (k < rtf.length && RegExp(r'[0-9]').hasMatch(rtf[k])) {
            k++;
          }
        }
        final paramStr = rtf.substring(j, k);
        if (k < rtf.length && rtf[k] == ' ') k++;
        i = k;

        if (skipDestinations.contains(word)) {
          skipUntilDepth ??= depth;
          continue;
        }
        if (skipUntilDepth != null) continue;

        if (word == 'par' || word == 'line') {
          out.write('\n\n');
        } else if (word == 'tab') {
          out.write('\t');
        } else if (word == 'emdash') {
          out.write('—');
        } else if (word == 'endash') {
          out.write('–');
        } else if (word == 'lquote') {
          out.write('‘');
        } else if (word == 'rquote') {
          out.write('’');
        } else if (word == 'ldblquote') {
          out.write('“');
        } else if (word == 'rdblquote') {
          out.write('”');
        } else if (word == 'u' && paramStr.isNotEmpty) {
          var code = int.tryParse(paramStr);
          if (code != null) {
            if (code < 0) code += 65536;
            out.writeCharCode(code);
            // Skip single replacement character following \uN if present.
            if (i < rtf.length && rtf[i] == '?') i++;
          }
        }
        continue;
      }

      if (skipUntilDepth == null) {
        out.write(ch);
      }
      i++;
    }

    return out.toString();
  }

  static List<TextRun> _parseMarkdownInline(
    String text, {
    bool baseBold = false,
    bool baseItalic = false,
  }) {
    final runs = <TextRun>[];
    final pattern = RegExp(
      r'(\*\*[^*]+\*\*|__[^_]+__|`[^`]+`|\*[^*]+\*|_[^_]+_|\[([^\]]+)\]\(([^)]+)\))',
    );
    var cursor = 0;

    for (final m in pattern.allMatches(text)) {
      if (m.start > cursor) {
        runs.add(
          TextRun(
            text: text.substring(cursor, m.start),
            bold: baseBold,
            italic: baseItalic,
          ),
        );
      }
      final token = m.group(0)!;
      if ((token.startsWith('**') && token.endsWith('**')) ||
          (token.startsWith('__') && token.endsWith('__'))) {
        runs.add(
          TextRun(
            text: token.substring(2, token.length - 2),
            bold: true,
            italic: baseItalic,
          ),
        );
      } else if (token.startsWith('`') && token.endsWith('`')) {
        runs.add(
          TextRun(
            text: token.substring(1, token.length - 1),
            bold: baseBold,
            italic: baseItalic,
            monospace: true,
          ),
        );
      } else if ((token.startsWith('*') && token.endsWith('*')) ||
          (token.startsWith('_') && token.endsWith('_'))) {
        runs.add(
          TextRun(
            text: token.substring(1, token.length - 1),
            bold: baseBold,
            italic: true,
          ),
        );
      } else if (m.group(2) != null) {
        runs.add(
          TextRun(
            text: m.group(2)!,
            bold: baseBold,
            italic: baseItalic,
            underline: true,
            linkHref: m.group(3),
          ),
        );
      }
      cursor = m.end;
    }

    if (cursor < text.length) {
      runs.add(
        TextRun(
          text: text.substring(cursor),
          bold: baseBold,
          italic: baseItalic,
        ),
      );
    }
    return runs.isEmpty
        ? [TextRun(text: text, bold: baseBold, italic: baseItalic)]
        : runs;
  }

  static String _decodeQuotedPrintable(String input) {
    final unfolded = input.replaceAll(RegExp(r'=\r?\n'), '');
    final bytes = <int>[];
    for (var i = 0; i < unfolded.length; i++) {
      if (unfolded[i] == '=' && i + 2 < unfolded.length) {
        final hex = unfolded.substring(i + 1, i + 3);
        final val = int.tryParse(hex, radix: 16);
        if (val != null) {
          bytes.add(val);
          i += 2;
          continue;
        }
      }
      bytes.add(unfolded.codeUnitAt(i));
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  static ParsedBookDocument _buildChaptersFromBlocks({
    required String title,
    required List<DocumentBlock> blocks,
    required BookTextDirection direction,
    Map<String, Uint8List> images = const {},
    Map<String, String> footnotes = const {},
  }) {
    final chapters = <DocumentChapter>[];
    var currentTitle = title;
    var currentBlocks = <DocumentBlock>[];

    for (final block in blocks) {
      final isSplitHeading = (block.type == DocumentBlockType.heading1 ||
              block.type == DocumentBlockType.heading2) &&
          currentBlocks.isNotEmpty;
      if (isSplitHeading) {
        chapters.add(
          DocumentChapter(
            index: chapters.length,
            title: currentTitle,
            blocks: currentBlocks,
            footnotes: footnotes,
          ),
        );
        currentTitle = block.plainText.trim().isEmpty
            ? 'Section ${chapters.length + 1}'
            : block.plainText.trim();
        currentBlocks = [block];
      } else {
        if (currentBlocks.isEmpty &&
            (block.type == DocumentBlockType.heading1 ||
                block.type == DocumentBlockType.heading2) &&
            block.plainText.trim().isNotEmpty) {
          currentTitle = block.plainText.trim();
        }
        currentBlocks.add(block);
      }
    }

    if (currentBlocks.isNotEmpty || chapters.isEmpty) {
      chapters.add(
        DocumentChapter(
          index: chapters.length,
          title: currentTitle,
          blocks: currentBlocks,
          footnotes: footnotes,
        ),
      );
    }

    var toc = [
      for (final ch in chapters)
        TocEntry(title: ch.title, chapterIndex: ch.index),
    ];

    final provisionalDoc = ParsedBookDocument(
      title: title,
      direction: direction,
      chapters: chapters,
      toc: toc,
      images: images,
      globalFootnotes: footnotes,
    );

    // Detect in-book HTML Table of Contents links (e.g. MOBI/HTML TOC pages
    // with `<a href="#chapter_1">...</a>`) when chapters didn't split cleanly.
    final inBookToc = TocDetector.detectFromInBookLinks(provisionalDoc);
    if (inBookToc.length > toc.length && inBookToc.length >= 2) {
      toc = inBookToc;
    }

    // If still only 1 TOC entry, extract headings (including h3) with anchors.
    var finalChapters = chapters;
    if (toc.length <= 1) {
      final headingResult = TocDetector.extractFromHeadings(chapters);
      if (headingResult.toc.length >= 2) {
        finalChapters = headingResult.chapters;
        toc = headingResult.toc;
      }
    }

    return ParsedBookDocument(
      title: title,
      direction: direction,
      chapters: finalChapters,
      toc: toc,
      images: images,
      globalFootnotes: footnotes,
    );
  }
}
