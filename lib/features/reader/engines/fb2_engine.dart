import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import 'html_block_parser.dart';
import 'parsed_document.dart';

/// FictionBook (.fb2 & .fb2.zip) parser supporting metadata, embedded binary
/// images, nested chapter sections, poems/epigraphs, and pop-up notes.
class Fb2Engine {
  static Future<ParsedBookDocument> parseFile(String filePath) async {
    final bytes = await File(filePath).readAsBytes();
    return parseBytes(bytes, fileName: p.basename(filePath));
  }

  static ParsedBookDocument parseBytes(
    List<int> bytes, {
    String fileName = 'book.fb2',
  }) {
    var xmlBytes = bytes;
    if (fileName.toLowerCase().endsWith('.zip')) {
      final archive = ZipDecoder().decodeBytes(bytes);
      final fb2Entry = archive.firstWhere(
        (f) => f.isFile && f.name.toLowerCase().endsWith('.fb2'),
        orElse: () => archive.first,
      );
      xmlBytes = fb2Entry.content as List<int>;
    }

    final doc = XmlDocument.parse(utf8.decode(xmlBytes, allowMalformed: true));
    final titleInfo = doc.findAllElements('title-info').firstOrNull;
    final title =
        titleInfo?.findElements('book-title').firstOrNull?.innerText.trim() ??
        p.basenameWithoutExtension(fileName);

    final authorEl = titleInfo?.findElements('author').firstOrNull;
    final author = [
      authorEl?.findElements('first-name').firstOrNull?.innerText.trim() ?? '',
      authorEl?.findElements('last-name').firstOrNull?.innerText.trim() ?? '',
    ].where((s) => s.isNotEmpty).join(' ');

    // Decode embedded <binary> images.
    final images = <String, Uint8List>{};
    for (final binary in doc.findAllElements('binary')) {
      final id = binary.getAttribute('id');
      if (id == null || id.isEmpty) continue;
      try {
        final cleaned = binary.innerText.replaceAll(RegExp(r'\s+'), '');
        images[id] = base64Decode(cleaned);
      } catch (_) {}
    }

    // Collect footnotes from <body name="notes">.
    final footnotes = <String, String>{};
    final bodies = doc.findAllElements('body').toList();
    XmlElement? mainBody;

    for (final body in bodies) {
      final nameAttr = body.getAttribute('name')?.toLowerCase();
      if (nameAttr == 'notes' || nameAttr == 'comments') {
        for (final sec in body.findAllElements('section')) {
          final id = sec.getAttribute('id');
          if (id != null && id.isNotEmpty) {
            final text = sec.innerText.replaceAll(RegExp(r'\s+'), ' ').trim();
            if (text.isNotEmpty) footnotes[id] = text;
          }
        }
      } else {
        mainBody ??= body;
      }
    }

    final chapters = <DocumentChapter>[];
    final toc = <TocEntry>[];

    if (mainBody != null) {
      final topSections = mainBody.findElements('section').toList();
      if (topSections.isEmpty) {
        final blocks = _parseSectionBlocks(mainBody);
        chapters.add(
          DocumentChapter(
            index: 0,
            title: title,
            blocks: blocks,
            footnotes: footnotes,
          ),
        );
        toc.add(TocEntry(title: title, chapterIndex: 0));
      } else {
        for (var i = 0; i < topSections.length; i++) {
          final sec = topSections[i];
          final secTitle =
              sec
                  .findElements('title')
                  .firstOrNull
                  ?.innerText
                  .replaceAll(RegExp(r'\s+'), ' ')
                  .trim() ??
              'Section ${i + 1}';
          final nestedToc = <TocEntry>[];
          var subCounter = 0;
          final blocks = _parseSectionBlocks(
            sec,
            chapterIndex: i,
            nestedTocOut: nestedToc,
            nextAnchorId: () => 'fb2_sec_${i}_${subCounter++}',
          );
          final resolvedTitle = secTitle.isEmpty ? 'Section ${i + 1}' : secTitle;
          chapters.add(
            DocumentChapter(
              index: i,
              title: resolvedTitle,
              blocks: blocks,
              footnotes: footnotes,
            ),
          );
          toc.add(
            TocEntry(
              title: resolvedTitle,
              chapterIndex: i,
              children: nestedToc,
            ),
          );
        }
      }
    }

    final sampleText = chapters.take(3).map((c) => c.plainText).join(' ');
    return ParsedBookDocument(
      title: title.isEmpty ? 'Untitled FB2' : title,
      author: author,
      direction: HtmlBlockParser.detectDirectionFromText(sampleText),
      chapters: chapters,
      toc: toc,
      images: images,
      globalFootnotes: footnotes,
    );
  }

  static List<DocumentBlock> _parseSectionBlocks(
    XmlElement section, {
    int chapterIndex = 0,
    List<TocEntry>? nestedTocOut,
    String Function()? nextAnchorId,
    String? sectionAnchorId,
  }) {
    final blocks = <DocumentBlock>[];
    var pendingAnchor = sectionAnchorId ?? section.getAttribute('id');

    DocumentBlock withPendingAnchor(DocumentBlock block) {
      if (pendingAnchor == null || pendingAnchor!.isEmpty) return block;
      final a = pendingAnchor;
      pendingAnchor = null;
      return DocumentBlock(
        type: block.type,
        runs: block.runs,
        imageKey: block.imageKey,
        caption: block.caption,
        anchorId: a,
        extraAnchorIds: block.extraAnchorIds,
      );
    }

    for (final child in section.children.whereType<XmlElement>()) {
      switch (child.name.local.toLowerCase()) {
        case 'title':
          final txt = child.innerText.replaceAll(RegExp(r'\s+'), ' ').trim();
          if (txt.isNotEmpty) {
            blocks.add(
              withPendingAnchor(
                DocumentBlock(
                  type: DocumentBlockType.heading1,
                  runs: [TextRun(text: txt, bold: true)],
                ),
              ),
            );
          }
        case 'subtitle':
          final txt = child.innerText.replaceAll(RegExp(r'\s+'), ' ').trim();
          if (txt.isNotEmpty) {
            blocks.add(
              withPendingAnchor(
                DocumentBlock(
                  type: DocumentBlockType.heading2,
                  runs: [TextRun(text: txt, bold: true)],
                ),
              ),
            );
          }
        case 'p':
          final runs = _parseInlineRuns(child);
          if (runs.isNotEmpty) {
            blocks.add(
              withPendingAnchor(
                DocumentBlock(type: DocumentBlockType.paragraph, runs: runs),
              ),
            );
          }
        case 'epigraph':
        case 'cite':
        case 'poem':
          final txt = child.innerText.replaceAll(RegExp(r'[ \t]+'), ' ').trim();
          if (txt.isNotEmpty) {
            blocks.add(
              withPendingAnchor(
                DocumentBlock(
                  type: DocumentBlockType.blockquote,
                  runs: [TextRun(text: txt, italic: true)],
                ),
              ),
            );
          }
        case 'image':
          final href = child.attributes
              .where((a) => a.name.local == 'href')
              .map((a) => a.value.replaceFirst('#', ''))
              .firstOrNull;
          if (href != null && href.isNotEmpty) {
            blocks.add(
              withPendingAnchor(
                DocumentBlock(type: DocumentBlockType.image, imageKey: href),
              ),
            );
          }
        case 'empty-line':
          blocks.add(const DocumentBlock(type: DocumentBlockType.divider));
        case 'section':
          final subTitle = child
              .findElements('title')
              .firstOrNull
              ?.innerText
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
          final subAnchor = child.getAttribute('id') ?? nextAnchorId?.call();
          final subChildren = <TocEntry>[];
          blocks.addAll(
            _parseSectionBlocks(
              child,
              chapterIndex: chapterIndex,
              nestedTocOut: subChildren,
              nextAnchorId: nextAnchorId,
              sectionAnchorId: subAnchor,
            ),
          );
          if (nestedTocOut != null &&
              subTitle != null &&
              subTitle.isNotEmpty) {
            nestedTocOut.add(
              TocEntry(
                title: subTitle,
                chapterIndex: chapterIndex,
                anchorId: subAnchor,
                children: subChildren,
              ),
            );
          } else if (nestedTocOut != null && subChildren.isNotEmpty) {
            nestedTocOut.addAll(subChildren);
          }
      }
    }
    return blocks;
  }

  static List<TextRun> _parseInlineRuns(XmlElement el) {
    final runs = <TextRun>[];
    void visit(XmlNode node, bool bold, bool italic, String? fnId) {
      if (node is XmlText) {
        final t = node.value.replaceAll(RegExp(r'\s+'), ' ');
        if (t.isNotEmpty) {
          runs.add(
            TextRun(text: t, bold: bold, italic: italic, footnoteId: fnId),
          );
        }
        return;
      }
      if (node is! XmlElement) return;
      final tag = node.name.local.toLowerCase();
      final nextBold = bold || tag == 'strong';
      final nextItalic = italic || tag == 'emphasis';
      var nextFn = fnId;
      if (tag == 'a') {
        final type = node.getAttribute('type')?.toLowerCase();
        final href = node.attributes
            .where((a) => a.name.local == 'href')
            .map((a) => a.value.replaceFirst('#', ''))
            .firstOrNull;
        if (type == 'note' && href != null && href.isNotEmpty) {
          nextFn = href;
        }
      }
      for (final c in node.children) {
        visit(c, nextBold, nextItalic, nextFn);
      }
    }

    for (final c in el.children) {
      visit(c, false, false, null);
    }
    return runs;
  }
}
