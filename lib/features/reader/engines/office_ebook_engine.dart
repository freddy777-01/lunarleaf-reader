import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import 'html_block_parser.dart';
import 'markup_document_engine.dart';
import 'parsed_document.dart';
import 'toc_detector.dart';
import 'txt_engine.dart';

/// Pure-Dart parsers for DOCX, ODT, and DRM-free MOBI / PRC / AZW3 e-books.
class OfficeAndMobiEngine {
  static Future<ParsedBookDocument> parseDocxFile(String filePath) async {
    final bytes = await File(filePath).readAsBytes();
    return parseDocxBytes(
      bytes,
      fallbackTitle: p.basenameWithoutExtension(filePath).replaceAll('_', ' '),
    );
  }

  static ParsedBookDocument parseDocxBytes(
    List<int> bytes, {
    String fallbackTitle = 'Untitled Document',
  }) {
    final archive = ZipDecoder().decodeBytes(bytes);
    ArchiveFile? findEntry(String name) => archive
        .where((f) => f.name.toLowerCase() == name.toLowerCase())
        .firstOrNull;

    final docEntry = findEntry('word/document.xml');
    if (docEntry == null) {
      throw const FormatException('Invalid DOCX: missing word/document.xml.');
    }

    // Load relationship map rId -> target media path.
    final rels = <String, String>{};
    final relsEntry = findEntry('word/_rels/document.xml.rels');
    if (relsEntry != null) {
      final relDoc = XmlDocument.parse(
        utf8.decode(relsEntry.content as List<int>, allowMalformed: true),
      );
      for (final rel in relDoc.findAllElements('Relationship')) {
        final id = rel.getAttribute('Id');
        final target = rel.getAttribute('Target');
        if (id != null && target != null) {
          rels[id] = p.posix.normalize(p.posix.join('word', target));
        }
      }
    }

    final images = <String, Uint8List>{};
    for (final file in archive) {
      if (file.isFile && file.name.toLowerCase().startsWith('word/media/')) {
        images[file.name] = Uint8List.fromList(file.content as List<int>);
      }
    }

    final xml = XmlDocument.parse(
      utf8.decode(docEntry.content as List<int>, allowMalformed: true),
    );
    final blocks = <DocumentBlock>[];

    for (final pEl in xml.descendants.whereType<XmlElement>()) {
      if (pEl.name.local != 'p') continue;

      // Detect heading style if present.
      var blockType = DocumentBlockType.paragraph;
      final pStyle = pEl.descendants
          .whereType<XmlElement>()
          .where((e) => e.name.local == 'pStyle')
          .firstOrNull
          ?.attributes
          .where((a) => a.name.local == 'val')
          .map((a) => a.value.toLowerCase())
          .firstOrNull;
      if (pStyle != null) {
        final normStyle = pStyle.replaceAll(RegExp(r'[\s_-]+'), '');
        if (normStyle.contains('heading1') ||
            normStyle == 'title' ||
            normStyle == 'h1') {
          blockType = DocumentBlockType.heading1;
        } else if (normStyle.contains('heading2') ||
            normStyle == 'subtitle' ||
            normStyle == 'h2') {
          blockType = DocumentBlockType.heading2;
        } else if (normStyle.contains('heading') || normStyle == 'h3') {
          blockType = DocumentBlockType.heading3;
        } else if (normStyle.contains('quote')) {
          blockType = DocumentBlockType.blockquote;
        }
      }

      // Check for embedded images via blip r:embed.
      for (final blip in pEl.descendants.whereType<XmlElement>().where((e) => e.name.local == 'blip')) {
        final rId = blip.attributes
            .where((a) => a.name.local == 'embed')
            .map((a) => a.value)
            .firstOrNull;
        final target = rId != null ? rels[rId] : null;
        if (target != null && images.containsKey(target)) {
          blocks.add(DocumentBlock(type: DocumentBlockType.image, imageKey: target));
        }
      }

      final runs = <TextRun>[];
      for (final rEl in pEl.children.whereType<XmlElement>().where((e) => e.name.local == 'r')) {
        final rPr = rEl.children
            .whereType<XmlElement>()
            .where((e) => e.name.local == 'rPr')
            .firstOrNull;
        final isBold = rPr?.children.whereType<XmlElement>().any((e) => e.name.local == 'b') ?? false;
        final isItalic = rPr?.children.whereType<XmlElement>().any((e) => e.name.local == 'i') ?? false;
        final text = rEl.descendants
            .whereType<XmlElement>()
            .where((e) => e.name.local == 't')
            .map((e) => e.innerText)
            .join();
        if (text.isNotEmpty) {
          runs.add(TextRun(text: text, bold: isBold, italic: isItalic));
        }
      }

      if (runs.isNotEmpty) {
        blocks.add(DocumentBlock(type: blockType, runs: runs));
      }
    }

    return _splitBlocksIntoChapters(
      title: fallbackTitle,
      blocks: blocks,
      images: images,
    );
  }

  static Future<ParsedBookDocument> parseOdtFile(String filePath) async {
    final bytes = await File(filePath).readAsBytes();
    return parseOdtBytes(
      bytes,
      fallbackTitle: p.basenameWithoutExtension(filePath).replaceAll('_', ' '),
    );
  }

  static ParsedBookDocument parseOdtBytes(
    List<int> bytes, {
    String fallbackTitle = 'Untitled ODT',
  }) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final contentEntry = archive
        .where((f) => f.name.toLowerCase() == 'content.xml')
        .firstOrNull;
    if (contentEntry == null) {
      throw const FormatException('Invalid ODT: missing content.xml.');
    }

    final images = <String, Uint8List>{};
    for (final file in archive) {
      if (file.isFile && file.name.startsWith('Pictures/')) {
        images[file.name] = Uint8List.fromList(file.content as List<int>);
      }
    }

    final xml = XmlDocument.parse(
      utf8.decode(contentEntry.content as List<int>, allowMalformed: true),
    );
    final blocks = <DocumentBlock>[];

    for (final el in xml.descendants.whereType<XmlElement>()) {
      final local = el.name.local;
      if (local == 'h') {
        final rawLevel = el.attributes
            .where((a) => a.name.local == 'outline-level')
            .map((a) => a.value)
            .firstOrNull;
        final level = int.tryParse(rawLevel ?? '') ?? 1;
        final text = el.innerText.trim();
        if (text.isNotEmpty) {
          blocks.add(
            DocumentBlock(
              type: level <= 1
                  ? DocumentBlockType.heading1
                  : (level == 2
                      ? DocumentBlockType.heading2
                      : DocumentBlockType.heading3),
              runs: [TextRun(text: text, bold: true)],
            ),
          );
        }
      } else if (local == 'p') {
        for (final img in el.descendants.whereType<XmlElement>().where((e) => e.name.local == 'image')) {
          final href = img.attributes
              .where((a) => a.name.local == 'href')
              .map((a) => a.value)
              .firstOrNull;
          if (href != null && images.containsKey(href)) {
            blocks.add(DocumentBlock(type: DocumentBlockType.image, imageKey: href));
          }
        }
        final text = el.innerText.trim();
        if (text.isNotEmpty) {
          blocks.add(
            DocumentBlock(
              type: DocumentBlockType.paragraph,
              runs: [TextRun(text: text)],
            ),
          );
        }
      }
    }

    return _splitBlocksIntoChapters(
      title: fallbackTitle,
      blocks: blocks,
      images: images,
    );
  }

  /// Parses DRM-free MOBI / PRC / AZW3 (PalmDB + PalmDOC / LZ77 compression).
  static Future<ParsedBookDocument> parseMobiFile(String filePath) async {
    final bytes = await File(filePath).readAsBytes();
    return parseMobiBytes(
      bytes,
      fallbackTitle: p.basenameWithoutExtension(filePath).replaceAll('_', ' '),
    );
  }

  static ParsedBookDocument parseMobiBytes(
    List<int> bytes, {
    String fallbackTitle = 'Untitled MOBI',
  }) {
    final data = ByteData.sublistView(Uint8List.fromList(bytes));
    if (bytes.length < 78) {
      throw const FormatException('Invalid MOBI/AZW3 file (header too short).');
    }

    // PalmDB database name (first 32 bytes, null-terminated).
    final rawDbName = bytes.sublist(0, 32).takeWhile((b) => b != 0).toList();
    final dbName = latin1.decode(rawDbName, allowInvalid: true).trim();

    final numRecords = data.getUint16(76, Endian.big);
    if (numRecords < 2 || bytes.length < 78 + numRecords * 8) {
      throw const FormatException('Invalid PalmDB record table.');
    }

    final recordOffsets = <int>[];
    for (var i = 0; i < numRecords; i++) {
      recordOffsets.add(data.getUint32(78 + i * 8, Endian.big));
    }

    Uint8List getRecord(int index) {
      final start = recordOffsets[index];
      final end = index + 1 < recordOffsets.length
          ? recordOffsets[index + 1]
          : bytes.length;
      if (start < 0 || start >= bytes.length || end <= start) {
        return Uint8List(0);
      }
      return Uint8List.fromList(bytes.sublist(start, end.clamp(start, bytes.length)));
    }

    final record0 = getRecord(0);
    if (record0.length < 16) {
      throw const FormatException('Invalid PalmDOC record 0 header.');
    }

    final r0 = ByteData.sublistView(record0);
    final compression = r0.getUint16(0, Endian.big);
    final textRecordCount = r0.getUint16(8, Endian.big);
    final encryptionType = r0.getUint16(12, Endian.big);

    if (encryptionType != 0) {
      throw const FormatException(
        'This MOBI/AZW3 book is DRM-encrypted. Only DRM-free files are supported.',
      );
    }

    if (compression != 1 && compression != 2) {
      throw FormatException(
        'Unsupported MOBI compression type ($compression). Only uncompressed and PalmDOC LZ77 are supported.',
      );
    }

    var textEncoding = 65001; // UTF-8 default
    var fullTitle = dbName.isNotEmpty ? dbName : fallbackTitle;
    if (record0.length >= 96 &&
        latin1.decode(record0.sublist(16, 20), allowInvalid: true) == 'MOBI') {
      textEncoding = r0.getUint32(28, Endian.big);
      final titleOffset = r0.getUint32(84, Endian.big);
      final titleLength = r0.getUint32(88, Endian.big);
      if (titleOffset > 0 &&
          titleLength > 0 &&
          titleOffset + titleLength <= record0.length) {
        final decodedTitle = utf8
            .decode(
              record0.sublist(titleOffset, titleOffset + titleLength),
              allowMalformed: true,
            )
            .trim();
        if (decodedTitle.isNotEmpty) fullTitle = decodedTitle;
      }
    }

    final outputBytes = BytesBuilder(copy: false);
    final maxTextRec = textRecordCount.clamp(1, numRecords - 1);
    for (var i = 1; i <= maxTextRec; i++) {
      final rec = getRecord(i);
      if (compression == 1) {
        outputBytes.add(rec);
      } else {
        outputBytes.add(decompressPalmDocLz77(rec));
      }
    }

    final rawBytes = outputBytes.takeBytes();
    final content = textEncoding == 65001
        ? utf8.decode(rawBytes, allowMalformed: true)
        : TxtEngine.decodeSmartEncoding(rawBytes);

    if (RegExp(r'<(html|body|p|div|h[1-6]|a)\b', caseSensitive: false)
        .hasMatch(content)) {
      final htmlWithFilepos =
          TocDetector.rewriteMobiFileposLinks(rawBytes, content);
      return MarkupDocumentEngine.parseHtmlString(
        htmlWithFilepos,
        fallbackTitle: fullTitle,
      );
    }
    return TxtEngine.parseString(content, title: fullTitle);
  }

  /// Standard PalmDOC LZ77 decompressor used by MOBI/PRC/AZW3 records.
  static Uint8List decompressPalmDocLz77(Uint8List input) {
    final out = <int>[];
    var i = 0;
    while (i < input.length) {
      final b = input[i++];
      if (b == 0x00 || (b >= 0x09 && b <= 0x7F)) {
        out.add(b);
      } else if (b >= 0x01 && b <= 0x08) {
        for (var j = 0; j < b && i < input.length; j++) {
          out.add(input[i++]);
        }
      } else if (b >= 0x80 && b <= 0xBF) {
        if (i >= input.length) break;
        final next = input[i++];
        final pair = ((b << 8) | next) & 0x3FFF;
        final distance = pair >> 3;
        final length = (pair & 0x07) + 3;
        if (distance > 0 && distance <= out.length) {
          for (var j = 0; j < length; j++) {
            out.add(out[out.length - distance]);
          }
        }
      } else {
        // 0xC0..0xFF: space followed by (b ^ 0x80)
        out.add(0x20);
        out.add(b ^ 0x80);
      }
    }
    return Uint8List.fromList(out);
  }

  static ParsedBookDocument _splitBlocksIntoChapters({
    required String title,
    required List<DocumentBlock> blocks,
    Map<String, Uint8List> images = const {},
  }) {
    final chapters = <DocumentChapter>[];
    var currentTitle = title;
    var currentBlocks = <DocumentBlock>[];

    for (final block in blocks) {
      if ((block.type == DocumentBlockType.heading1 ||
              block.type == DocumentBlockType.heading2) &&
          currentBlocks.isNotEmpty) {
        chapters.add(
          DocumentChapter(
            index: chapters.length,
            title: currentTitle,
            blocks: currentBlocks,
          ),
        );
        currentTitle = block.plainText.trim().isEmpty
            ? 'Section ${chapters.length + 1}'
            : block.plainText.trim();
        currentBlocks = [block];
      } else {
        currentBlocks.add(block);
      }
    }

    if (currentBlocks.isNotEmpty || chapters.isEmpty) {
      chapters.add(
        DocumentChapter(
          index: chapters.length,
          title: currentTitle,
          blocks: currentBlocks,
        ),
      );
    }

    final sample = chapters.take(3).map((c) => c.plainText).join(' ');
    var finalChapters = chapters;
    var toc = [
      for (final ch in chapters)
        TocEntry(title: ch.title, chapterIndex: ch.index),
    ];

    if (toc.length <= 1) {
      final headingResult = TocDetector.extractFromHeadings(chapters);
      if (headingResult.toc.length >= 2) {
        finalChapters = headingResult.chapters;
        toc = headingResult.toc;
      }
    }

    return ParsedBookDocument(
      title: title,
      direction: HtmlBlockParser.detectDirectionFromText(sample),
      chapters: finalChapters,
      toc: toc,
      images: images,
    );
  }
}
