import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:mobile_book_reader/core/database/database.dart';
import 'package:mobile_book_reader/core/models/models.dart';
import 'package:mobile_book_reader/features/reader/engines/epub_engine.dart';
import 'package:mobile_book_reader/features/reader/engines/fb2_engine.dart';
import 'package:mobile_book_reader/features/reader/engines/markup_document_engine.dart';
import 'package:mobile_book_reader/features/reader/engines/office_ebook_engine.dart';
import 'package:mobile_book_reader/features/reader/engines/parsed_document.dart';
import 'package:mobile_book_reader/features/reader/pdf/pdf_toc_detector.dart';
import 'package:mobile_book_reader/features/reader/presentation/reflowable_reader_screen.dart';

void main() {
  sqfliteFfiInit();

  List<int> makeZipBytes(Map<String, List<int>> entries) {
    final archive = Archive();
    for (final entry in entries.entries) {
      archive.addFile(ArchiveFile(entry.key, entry.value.length, entry.value));
    }
    return ZipEncoder().encode(archive);
  }

  test('EpubEngine parses HTML5 EPUB 3 Nav with void tags, percent-encoded paths, and span wrappers', () {
    const containerXml = '''
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles><rootfile full-path="OEBPS/content.opf"/></rootfiles>
</container>
''';
    const opfXml = '''
<package xmlns="http://www.idpf.org/2007/opf" version="3.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>HTML5 Nav Book</dc:title>
  </metadata>
  <manifest>
    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    <item id="c1" href="Text/Chapter%201.xhtml" media-type="application/xhtml+xml"/>
    <item id="c2" href="Text/Chapter%202.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine>
    <itemref idref="nav"/>
    <itemref idref="c1"/>
    <itemref idref="c2"/>
  </spine>
</package>
''';
    // Unclosed HTML5 <meta> and <link> void tags + <div> wrapper + <span> section header
    const navXhtml = '''
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
  <head>
    <meta charset="utf-8">
    <link rel="stylesheet" href="style.css">
  </head>
  <body>
    <nav epub:type="toc">
      <h1>Contents</h1>
      <div>
        <ol>
          <li>
            <span>Part I</span>
            <ol>
              <li><span><a href="Text/Chapter%201.xhtml#start1">Chapter One &amp; Intro</a></span></li>
              <li><a href="Text/Chapter%202.xhtml#sec_two">Chapter Two</a></li>
            </ol>
          </li>
        </ol>
      </div>
    </nav>
  </body>
</html>
''';
    const ch1 = '''
<html><body>
  <div id="start1"><p>Opening of chapter one.</p></div>
</body></html>
''';
    const ch2 = '''
<html><body>
  <section id="sec_two"><p>Opening of chapter two.</p></section>
</body></html>
''';

    final epub = makeZipBytes({
      'META-INF/container.xml': utf8.encode(containerXml),
      'OEBPS/content.opf': utf8.encode(opfXml),
      'OEBPS/nav.xhtml': utf8.encode(navXhtml),
      'OEBPS/Text/Chapter 1.xhtml': utf8.encode(ch1),
      'OEBPS/Text/Chapter 2.xhtml': utf8.encode(ch2),
    });

    final doc = EpubEngine.parseBytes(epub);
    // Visible <nav epub:type="toc"> in spine is preserved, so 3 chapters total.
    expect(doc.chapters.length, 3);
    expect(doc.toc.length, 1);
    expect(doc.toc.first.title, 'Part I');
    expect(doc.toc.first.children.length, 2);
    expect(doc.toc.first.children[0].title, 'Chapter One & Intro');
    expect(doc.toc.first.children[0].chapterIndex, 1);
    expect(doc.toc.first.children[0].anchorId, 'start1');
    expect(doc.toc.first.children[1].title, 'Chapter Two');
    expect(doc.toc.first.children[1].chapterIndex, 2);
    expect(doc.toc.first.children[1].anchorId, 'sec_two');
    // Container <div id="start1"> and <section id="sec_two"> anchors are preserved on blocks.
    expect(doc.chapters[1].blocks.first.hasAnchor('start1'), isTrue);
    expect(doc.chapters[2].blocks.first.hasAnchor('sec_two'), isTrue);
  });

  test('EpubEngine resolves namespaced EPUB 2 NCX referenced via spine toc attribute', () {
    const containerXml = '''
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles><rootfile full-path="content.opf"/></rootfiles>
</container>
''';
    const opfXml = '''
<opf:package xmlns:opf="http://www.idpf.org/2007/opf" version="2.0">
  <opf:metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>Namespaced NCX Book</dc:title>
  </opf:metadata>
  <opf:manifest>
    <opf:item id="my_toc" href="toc.xml" media-type="application/xml"/>
    <opf:item id="body" href="book.xhtml" media-type="application/xhtml+xml"/>
  </opf:manifest>
  <opf:spine toc="my_toc">
    <opf:itemref idref="body"/>
  </opf:spine>
</opf:package>
''';
    const ncxXml = '''
<ncx:ncx xmlns:ncx="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
  <ncx:navMap>
    <ncx:navPoint id="p1" playOrder="1">
      <ncx:navLabel><ncx:text>Prologue</ncx:text></ncx:navLabel>
      <ncx:content src="book.xhtml#pro"/>
    </ncx:navPoint>
    <ncx:navPoint id="p2" playOrder="2">
      <ncx:navLabel><ncx:text>Epilogue</ncx:text></ncx:navLabel>
      <ncx:content src="book.xhtml#epi"/>
    </ncx:navPoint>
  </ncx:navMap>
</ncx:ncx>
''';
    const bodyHtml = '''
<html><body>
  <a name="pro"></a><p>Prologue text here.</p>
  <a id="epi"></a><p>Epilogue text here.</p>
</body></html>
''';

    final epub = makeZipBytes({
      'META-INF/container.xml': utf8.encode(containerXml),
      'content.opf': utf8.encode(opfXml),
      'toc.xml': utf8.encode(ncxXml),
      'book.xhtml': utf8.encode(bodyHtml),
    });

    final doc = EpubEngine.parseBytes(epub);
    expect(doc.toc.length, 2);
    expect(doc.toc[0].title, 'Prologue');
    expect(doc.toc[0].anchorId, 'pro');
    expect(doc.toc[1].title, 'Epilogue');
    expect(doc.toc[1].anchorId, 'epi');
    expect(doc.findChapterIndexForAnchor('pro'), 0);
    expect(doc.findChapterIndexForAnchor('epi'), 0);
  });

  test('EpubEngine detects TOC links from in-book HTML Table of Contents when NCX/Nav are absent', () {
    const containerXml = '''
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles><rootfile full-path="content.opf"/></rootfiles>
</container>
''';
    const opfXml = '''
<package xmlns="http://www.idpf.org/2007/opf" version="2.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>In-Book TOC Novel</dc:title>
  </metadata>
  <manifest>
    <item id="tocpage" href="contents.html" media-type="application/xhtml+xml"/>
    <item id="p1" href="part1.html" media-type="application/xhtml+xml"/>
    <item id="p2" href="part2.html" media-type="application/xhtml+xml"/>
  </manifest>
  <spine>
    <itemref idref="tocpage"/>
    <itemref idref="p1"/>
    <itemref idref="p2"/>
  </spine>
</package>
''';
    const contentsHtml = '''
<html><body>
  <p><b>Table of Contents</b></p>
  <p><a href="part1.html#alpha">Alpha Chapter</a></p>
  <p><a href="part1.html#beta">Beta Section</a></p>
  <p><a href="part2.html#gamma">Gamma Finale</a></p>
</body></html>
''';
    const part1Html = '''
<html><body>
  <p id="alpha">Alpha text.</p>
  <p id="beta">Beta text.</p>
</body></html>
''';
    const part2Html = '''
<html><body>
  <div id="gamma"><p>Gamma text.</p></div>
</body></html>
''';

    final epub = makeZipBytes({
      'META-INF/container.xml': utf8.encode(containerXml),
      'content.opf': utf8.encode(opfXml),
      'contents.html': utf8.encode(contentsHtml),
      'part1.html': utf8.encode(part1Html),
      'part2.html': utf8.encode(part2Html),
    });

    final doc = EpubEngine.parseBytes(epub);
    expect(doc.toc.map((e) => e.title), [
      'Alpha Chapter',
      'Beta Section',
      'Gamma Finale',
    ]);
    expect(doc.toc[0].chapterIndex, 1);
    expect(doc.toc[0].anchorId, 'alpha');
    expect(doc.toc[1].chapterIndex, 1);
    expect(doc.toc[1].anchorId, 'beta');
    expect(doc.toc[2].chapterIndex, 2);
    expect(doc.toc[2].anchorId, 'gamma');
  });

  test('MOBI filepos TOC links and HTML in-book TOC links are detected and resolvable', () {
    const html = '''
<html><body>
  <p><b>Table of Contents</b></p>
  <p><a href="#c1">Chapter One</a></p>
  <p><a href="#c2">Chapter Two</a></p>
  <div id="c1"><p>First chapter body.</p></div>
  <div id="c2"><p>Second chapter body.</p></div>
</body></html>
''';
    final htmlDoc = MarkupDocumentEngine.parseHtmlString(
      html,
      fallbackTitle: 'Single HTML Book',
    );
    expect(htmlDoc.toc.map((e) => e.title), ['Chapter One', 'Chapter Two']);
    expect(htmlDoc.toc[0].anchorId, 'c1');
    expect(htmlDoc.toc[1].anchorId, 'c2');

    // Synthetic MOBI with filepos attributes pointing to chapter offsets.
    const prefix = '<html><body><p>Contents</p>'
        '<p><a filepos="0000000000">Ch 1</a></p>'
        '<p><a filepos="0000000000">Ch 2</a></p>';
    const ch1Part = '<p>Chapter One Body</p>';
    const ch2Part = '<p>Chapter Two Body</p></body></html>';
    final ch1Offset = prefix.length;
    final ch2Offset = prefix.length + ch1Part.length;
    final mobiHtml = '<html><body><p>Contents</p>'
        '<p><a filepos="${ch1Offset.toString().padLeft(10, '0')}">Ch 1</a></p>'
        '<p><a filepos="${ch2Offset.toString().padLeft(10, '0')}">Ch 2</a></p>'
        '$ch1Part$ch2Part';

    final payload = utf8.encode(mobiHtml);
    final record0 = ByteData(16)
      ..setUint16(0, 1, Endian.big)
      ..setUint16(8, 1, Endian.big)
      ..setUint16(12, 0, Endian.big);
    final header = Uint8List(78 + 2 * 8);
    final headerData = ByteData.sublistView(header);
    header.setRange(0, 8, latin1.encode('MobiTest'));
    headerData.setUint16(76, 2, Endian.big);
    headerData.setUint32(78, header.length, Endian.big);
    headerData.setUint32(86, header.length + record0.lengthInBytes, Endian.big);

    final mobiBytes = BytesBuilder()
      ..add(header)
      ..add(record0.buffer.asUint8List())
      ..add(payload);

    final mobiDoc = OfficeAndMobiEngine.parseMobiBytes(mobiBytes.takeBytes());
    expect(mobiDoc.toc.map((e) => e.title), ['Ch 1', 'Ch 2']);
    expect(mobiDoc.toc[0].anchorId, 'mobi_fp_$ch1Offset');
    expect(mobiDoc.toc[1].anchorId, 'mobi_fp_$ch2Offset');
  });

  test('Fb2Engine builds nested TOC hierarchy for nested sections with anchors', () {
    const fb2 = '''
<?xml version="1.0" encoding="utf-8"?>
<FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0">
  <description><title-info><book-title>Nested FB2</book-title></title-info></description>
  <body>
    <section>
      <title><p>Part I</p></title>
      <section>
        <title><p>Chapter 1</p></title>
        <p>First chapter text.</p>
      </section>
      <section>
        <title><p>Chapter 2</p></title>
        <p>Second chapter text.</p>
      </section>
    </section>
  </body>
</FictionBook>
''';
    final doc = Fb2Engine.parseBytes(utf8.encode(fb2), fileName: 'nested.fb2');
    expect(doc.toc.length, 1);
    expect(doc.toc.first.title, 'Part I');
    expect(doc.toc.first.children.length, 2);
    expect(doc.toc.first.children[0].title, 'Chapter 1');
    expect(doc.toc.first.children[0].anchorId, isNotNull);
    expect(doc.toc.first.children[1].title, 'Chapter 2');
    expect(doc.toc.first.children[1].anchorId, isNotNull);
  });

  test('PdfTocDetector parses printed TOC lines and cleans dot leaders', () {
    const printedToc = '''
Table of Contents
Chapter 1: Getting Started ............ 1
Chapter 2: Deep Dive .................. 15
2.1 Architecture Details     28
Appendix A — Reference ................ 104
''';
    final entries = PdfTocDetector.extractPrintedTocCandidates(
      printedToc,
      maxPageNumber: 150,
    );
    expect(entries.length, 4);
    expect(entries[0].title, 'Chapter 1: Getting Started');
    expect(entries[0].printedPage, 1);
    expect(entries[2].title, '2.1 Architecture Details');
    expect(entries[2].printedPage, 28);
    expect(
      PdfTocDetector.cleanTocLabel('Chapter 3: Summary ......... 42'),
      'Chapter 3: Summary',
    );
  });

  testWidgets('ReflowableReaderScreen jumps to exact TOC anchor and supports clickable in-book TOC links', (
    WidgetTester tester,
  ) async {
    final db = await AppDatabase.openInMemory(factory: databaseFactoryFfiNoIsolate);
    addTearDown(db.close);

    final now = DateTime(2026, 12, 27);
    final book = Book(
      id: 'b_toc_links',
      title: 'Linked Book',
      filePath: '/virtual/linked.epub',
      fileName: 'linked.epub',
      fileFormat: BookFormat.epub,
      addedAt: now,
      updatedAt: now,
    );
    await db.books.upsert(book);

    // Chapter 0 has an in-book TOC link; Chapter 1 has many filler paragraphs then an anchored target.
    final fillerBlocks = [
      for (var i = 0; i < 45; i++)
        DocumentBlock(
          type: DocumentBlockType.paragraph,
          runs: [
            TextRun(
              text:
                  'Filler paragraph $i with enough prose to span multiple rendered book pages comfortably in pagination mode.',
            ),
          ],
        ),
      const DocumentBlock(
        type: DocumentBlockType.heading2,
        anchorId: 'secret_section',
        runs: [TextRun(text: 'Secret Section Target')],
      ),
      const DocumentBlock(
        type: DocumentBlockType.paragraph,
        runs: [TextRun(text: 'Arrived at the exact anchored destination.')],
      ),
    ];

    final parsedDoc = ParsedBookDocument(
      title: 'Linked Book',
      chapters: [
        const DocumentChapter(
          index: 0,
          title: 'Table of Contents',
          sourceHref: 'OEBPS/toc.xhtml',
          blocks: [
            DocumentBlock(
              type: DocumentBlockType.heading1,
              runs: [TextRun(text: 'Contents')],
            ),
            DocumentBlock(
              type: DocumentBlockType.paragraph,
              runs: [
                TextRun(
                  text: 'Jump to Secret Section',
                  linkHref: 'chapter1.xhtml#secret_section',
                ),
              ],
            ),
          ],
        ),
        DocumentChapter(
          index: 1,
          title: 'Chapter 1',
          sourceHref: 'OEBPS/chapter1.xhtml',
          blocks: fillerBlocks,
        ),
      ],
      toc: const [
        TocEntry(title: 'Table of Contents', chapterIndex: 0),
        TocEntry(
          title: 'Secret Section',
          chapterIndex: 1,
          anchorId: 'secret_section',
        ),
      ],
    );

    await tester.pumpWidget(
      AppDatabaseScope(
        database: db,
        child: MaterialApp(
          home: ReflowableReaderScreen(book: book, preloadedDocument: parsedDoc),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify the in-book link is visible on Chapter 0 and clicking it navigates straight to the anchor!
    expect(find.text('Jump to Secret Section'), findsOneWidget);
    await tester.tap(find.text('Jump to Secret Section'));
    await tester.pumpAndSettle();

    expect(
      find.text('Arrived at the exact anchored destination.'),
      findsOneWidget,
    );

    // History Back should return to the Table of Contents page.
    await tester.tap(find.byKey(const ValueKey('reader_history_back')));
    await tester.pumpAndSettle();
    expect(find.text('Jump to Secret Section'), findsOneWidget);

    // Tapping the anchored TOC entry in the TOC sheet should also land directly on the target page.
    await tester.tap(find.byKey(const ValueKey('reader_toc_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Secret Section'));
    await tester.pumpAndSettle();

    expect(
      find.text('Arrived at the exact anchored destination.'),
      findsOneWidget,
    );
  });
}
