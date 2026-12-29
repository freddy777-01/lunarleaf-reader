import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'html_block_parser.dart';
import 'parsed_document.dart';

/// Plain-text e-book engine with automatic encoding detection (UTF-8, UTF-16 LE/BE,
/// Latin-1 / Windows-1252), regex chapter detection, and smart paragraph reformatting.
class TxtEngine {
  static final RegExp _chapterHeaderRegex = RegExp(
    r'^(?:'
    r'(?:chapter|chap\.?|book|part|section|act|volume|vol\.?|appendix|letter|canto|lesson|unit|module)\s+'
    r'(?:[0-9]+|[ivxlcdm]+|[a-z]|one|two|three|four|five|six|seven|eight|nine|ten|'
    r'eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|'
    r'twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety)(?:[\s:.\-–—].*)?|'
    r'(?:prologue|epilogue|preface|introduction|foreword|afterword|conclusion|acknowledgments?|acknowledgements?|contents|table\s+of\s+contents)(?:[\s:.\-–—].*)?|'
    r'第[0-9零一二三四五六七八九十百千万]+[章节回卷部].*'
    r')$',
    caseSensitive: false,
  );

  static Future<ParsedBookDocument> parseFile(String filePath) async {
    final bytes = await File(filePath).readAsBytes();
    return parseBytes(
      bytes,
      fallbackTitle: p.basenameWithoutExtension(filePath).replaceAll('_', ' '),
    );
  }

  /// Auto-detects UTF-8, UTF-16 LE/BE (with BOM), and Latin-1/Windows-1252 fallback.
  static String decodeSmartEncoding(List<int> bytes) {
    if (bytes.isEmpty) return '';

    // UTF-8 BOM
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      return utf8.decode(bytes.sublist(3), allowMalformed: true);
    }

    // UTF-16 LE BOM
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return _decodeUtf16(bytes.sublist(2), littleEndian: true);
    }

    // UTF-16 BE BOM
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return _decodeUtf16(bytes.sublist(2), littleEndian: false);
    }

    // Try strict UTF-8 first.
    try {
      return utf8.decode(bytes, allowMalformed: false);
    } catch (_) {
      // Fallback to Windows-1252 / Latin-1 decoding.
      return _decodeWindows1252(bytes);
    }
  }

  static ParsedBookDocument parseBytes(
    List<int> bytes, {
    String fallbackTitle = 'Untitled Text',
  }) {
    final rawText = decodeSmartEncoding(bytes);
    return parseString(rawText, title: fallbackTitle);
  }

  static ParsedBookDocument parseString(
    String rawText, {
    String title = 'Untitled Text',
  }) {
    final normalized = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = normalized.split('\n');
    final direction = HtmlBlockParser.detectDirectionFromText(normalized);

    // Split into raw chapters using chapter heading regex heuristics.
    final rawChapters = <({String title, List<String> lines})>[];
    var currentTitle = 'Opening';
    var currentLines = <String>[];

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isNotEmpty &&
          trimmed.length <= 90 &&
          _chapterHeaderRegex.hasMatch(trimmed)) {
        if (currentLines.any((l) => l.trim().isNotEmpty)) {
          rawChapters.add((title: currentTitle, lines: currentLines));
        }
        currentTitle = trimmed;
        currentLines = <String>[];
      } else {
        currentLines.add(line);
      }
    }
    if (currentLines.any((l) => l.trim().isNotEmpty) || rawChapters.isEmpty) {
      rawChapters.add((
        title: rawChapters.isEmpty ? title : currentTitle,
        lines: currentLines,
      ));
    }

    // If no headings were found and the document is huge, split into ~3,000-word sections.
    final finalRawChapters = rawChapters.length == 1
        ? _chunkLargeSingleChapter(rawChapters.first.lines, title)
        : rawChapters;

    final chapters = <DocumentChapter>[];
    for (var i = 0; i < finalRawChapters.length; i++) {
      final raw = finalRawChapters[i];
      final blocks = _reformatLinesToBlocks(
        raw.lines,
        heading: finalRawChapters.length > 1 ? raw.title : null,
      );
      chapters.add(
        DocumentChapter(
          index: i,
          title: raw.title,
          blocks: blocks,
        ),
      );
    }

    final toc = [
      for (final ch in chapters)
        TocEntry(title: ch.title, chapterIndex: ch.index),
    ];

    return ParsedBookDocument(
      title: title,
      direction: direction,
      chapters: chapters,
      toc: toc,
    );
  }

  static List<({String title, List<String> lines})> _chunkLargeSingleChapter(
    List<String> lines,
    String title,
  ) {
    final fullText = lines.join('\n').trim();
    if (fullText.length < 25000) {
      return [(title: title, lines: lines)];
    }

    final chunks = <({String title, List<String> lines})>[];
    var buf = <String>[];
    var chars = 0;
    for (final line in lines) {
      buf.add(line);
      chars += line.length + 1;
      if (chars >= 18000 && line.trim().isEmpty) {
        chunks.add((title: 'Part ${chunks.length + 1}', lines: buf));
        buf = <String>[];
        chars = 0;
      }
    }
    if (buf.any((l) => l.trim().isNotEmpty)) {
      chunks.add((title: 'Part ${chunks.length + 1}', lines: buf));
    }
    return chunks.isEmpty ? [(title: title, lines: lines)] : chunks;
  }

  /// Reflows hard-wrapped lines into clean paragraphs while preserving blank-line breaks.
  static List<DocumentBlock> _reformatLinesToBlocks(
    List<String> lines, {
    String? heading,
  }) {
    final blocks = <DocumentBlock>[];
    if (heading != null && heading.isNotEmpty) {
      blocks.add(
        DocumentBlock(
          type: DocumentBlockType.heading2,
          runs: [TextRun(text: heading, bold: true)],
        ),
      );
    }

    final paragraphBuffer = StringBuffer();
    void flushParagraph() {
      final text = paragraphBuffer.toString().trim();
      paragraphBuffer.clear();
      if (text.isNotEmpty) {
        blocks.add(
          DocumentBlock(
            type: DocumentBlockType.paragraph,
            runs: [TextRun(text: text)],
          ),
        );
      }
    }

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        flushParagraph();
        continue;
      }
      if (RegExp(r'^[-*_]{3,}$').hasMatch(trimmed)) {
        flushParagraph();
        blocks.add(const DocumentBlock(type: DocumentBlockType.divider));
        continue;
      }
      if (paragraphBuffer.isNotEmpty) {
        paragraphBuffer.write(' ');
      }
      paragraphBuffer.write(trimmed);
    }
    flushParagraph();

    return blocks;
  }

  static String _decodeUtf16(List<int> bytes, {required bool littleEndian}) {
    final codeUnits = <int>[];
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      final unit = littleEndian
          ? (bytes[i] | (bytes[i + 1] << 8))
          : ((bytes[i] << 8) | bytes[i + 1]);
      codeUnits.add(unit);
    }
    return String.fromCharCodes(codeUnits);
  }

  static String _decodeWindows1252(List<int> bytes) {
    const cp1252Map = <int, int>{
      0x80: 0x20AC,
      0x82: 0x201A,
      0x83: 0x0192,
      0x84: 0x201E,
      0x85: 0x2026,
      0x86: 0x2020,
      0x87: 0x2021,
      0x88: 0x02C6,
      0x89: 0x2030,
      0x8A: 0x0160,
      0x8B: 0x2039,
      0x8C: 0x0152,
      0x8E: 0x017D,
      0x91: 0x2018,
      0x92: 0x2019,
      0x93: 0x201C,
      0x94: 0x201D,
      0x95: 0x2022,
      0x96: 0x2013,
      0x97: 0x2014,
      0x98: 0x02DC,
      0x99: 0x2122,
      0x9A: 0x0161,
      0x9B: 0x203A,
      0x9C: 0x0153,
      0x9E: 0x017E,
      0x9F: 0x0178,
    };
    final units = <int>[
      for (final b in bytes) cp1252Map[b] ?? b,
    ];
    return String.fromCharCodes(units);
  }
}
