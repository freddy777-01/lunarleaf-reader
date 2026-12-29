import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:mobile_book_reader/core/database/database.dart';
import 'package:mobile_book_reader/core/models/models.dart';
import 'package:mobile_book_reader/features/reader/engines/comic_archive_engine.dart';
import 'package:mobile_book_reader/features/reader/engines/document_engine_factory.dart';
import 'package:mobile_book_reader/features/reader/engines/epub_engine.dart';
import 'package:mobile_book_reader/features/reader/engines/fb2_engine.dart';
import 'package:mobile_book_reader/features/reader/engines/markup_document_engine.dart';
import 'package:mobile_book_reader/features/reader/engines/office_ebook_engine.dart';
import 'package:mobile_book_reader/features/reader/engines/parsed_document.dart';
import 'package:mobile_book_reader/features/reader/engines/txt_engine.dart';
import 'package:mobile_book_reader/features/reader/presentation/comic_reader_screen.dart';
import 'package:mobile_book_reader/features/reader/presentation/reflowable_reader_screen.dart';

void main() {
  sqfliteFfiInit();

  final samplePng = Uint8List.fromList(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    ),
  );

  List<int> makeZipBytes(Map<String, List<int>> entries) {
    final archive = Archive();
    for (final entry in entries.entries) {
      archive.addFile(ArchiveFile(entry.key, entry.value.length, entry.value));
    }
    return ZipEncoder().encode(archive);
  }

  test('EpubEngine parses EPUB 3 chapters, nested Nav TOC, images, footnotes, and RTL', () {
    const containerXml = '''
<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles><rootfile full-path="OEBPS/content.opf"/></rootfiles>
</container>
''';
    const opfXml = '''
<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>Lunar Chronicles</dc:title>
    <dc:creator>A. Reader</dc:creator>
  </metadata>
  <manifest>
    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
    <item id="ch2" href="ch2.xhtml" media-type="application/xhtml+xml"/>
    <item id="fig1" href="img/moon.png" media-type="image/png"/>
  </manifest>
  <spine page-progression-direction="rtl">
    <itemref idref="ch1"/>
    <itemref idref="ch2"/>
  </spine>
</package>
''';
    const navXhtml = '''
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
  <body>
    <nav epub:type="toc">
      <ol>
        <li>
          <a href="ch1.xhtml">Part I: Moonrise</a>
          <ol><li><a href="ch2.xhtml">Chapter 2: Dawn</a></li></ol>
        </li>
      </ol>
    </nav>
  </body>
</html>
''';
    const ch1Html = '''
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
  <body>
    <h1>Moonrise</h1>
    <p>Hello <strong>bold</strong> world<a epub:type="noteref" href="#fn1">[1]</a>.</p>
    <img src="img/moon.png" alt="Moon graphic"/>
    <aside id="fn1" epub:type="footnote">Footnote explanation about Moonrise.</aside>
  </body>
</html>
''';
    const ch2Html = '''
<html xmlns="http://www.w3.org/1999/xhtml">
  <body><h2>Dawn</h2><p>Second chapter text.</p></body>
</html>
''';

    final epubBytes = makeZipBytes({
      'META-INF/container.xml': utf8.encode(containerXml),
      'OEBPS/content.opf': utf8.encode(opfXml),
      'OEBPS/nav.xhtml': utf8.encode(navXhtml),
      'OEBPS/ch1.xhtml': utf8.encode(ch1Html),
      'OEBPS/ch2.xhtml': utf8.encode(ch2Html),
      'OEBPS/img/moon.png': samplePng,
    });

    final doc = EpubEngine.parseBytes(epubBytes);
    expect(doc.title, 'Lunar Chronicles');
    expect(doc.author, 'A. Reader');
    expect(doc.direction, BookTextDirection.rtl);
    expect(doc.chapters.length, 2);
    expect(doc.toc.first.title, 'Part I: Moonrise');
    expect(doc.toc.first.children.first.title, 'Chapter 2: Dawn');
    expect(doc.images.containsKey('OEBPS/img/moon.png'), isTrue);
    expect(doc.resolveFootnote(0, 'fn1'), 'Footnote explanation about Moonrise.');
  });

  test('TxtEngine auto-detects UTF-16/Windows-1252 encodings, splits chapters, and reflows paragraphs', () {
    // Windows-1252 smart quotes: 0x93 = “, 0x94 = ”
    final cp1252Bytes = <int>[0x93, ...utf8.encode('Hello'), 0x94];
    expect(TxtEngine.decodeSmartEncoding(cp1252Bytes), '“Hello”');

    // UTF-16 LE with BOM
    final utf16Le = <int>[0xFF, 0xFE, 0x48, 0x00, 0x69, 0x00];
    expect(TxtEngine.decodeSmartEncoding(utf16Le), 'Hi');

    const novel = '''
Prologue
This is a hard-wrapped line
that continues smoothly here.

Chapter 1: The Beginning
First paragraph of chapter one.

Chapter 2: The Journey
Second chapter content.
''';
    final doc = TxtEngine.parseString(novel, title: 'Novel');
    expect(doc.chapters.length, 3);
    expect(doc.chapters[0].title, 'Prologue');
    expect(doc.chapters[1].title, 'Chapter 1: The Beginning');
    expect(
      doc.chapters[0].blocks.last.plainText,
      'This is a hard-wrapped line that continues smoothly here.',
    );
  });

  test('Fb2Engine parses sections, embedded binary images, and notes', () {
    final fb2 = '''
<?xml version="1.0" encoding="utf-8"?>
<FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0" xmlns:l="http://www.w3.org/1999/xlink">
  <description>
    <title-info>
      <book-title>Starlight</book-title>
      <author><first-name>Jane</first-name><last-name>Doe</last-name></author>
    </title-info>
  </description>
  <body>
    <section>
      <title><p>Chapter One</p></title>
      <p>Look at this<a type="note" l:href="#n1">[1]</a>.</p>
      <image l:href="#pic1.png"/>
    </section>
  </body>
  <body name="notes">
    <section id="n1"><p>A starlight note.</p></section>
  </body>
  <binary id="pic1.png" content-type="image/png">${base64Encode(samplePng)}</binary>
</FictionBook>
''';
    final doc = Fb2Engine.parseBytes(utf8.encode(fb2), fileName: 'starlight.fb2');
    expect(doc.title, 'Starlight');
    expect(doc.author, 'Jane Doe');
    expect(doc.chapters.length, 1);
    expect(doc.images.containsKey('pic1.png'), isTrue);
    expect(doc.resolveFootnote(0, 'n1'), 'A starlight note.');
  });

  test('MarkupDocumentEngine parses HTML, MHTML, Markdown, and RTF cleanly', () {
    final mdDoc = MarkupDocumentEngine.parseMarkdownString('''
# Guide Title
Intro **bold** and *italic* with `code`.

> A wise quote.

## Chapter Two
- First bullet
''');
    expect(mdDoc.title, 'Guide Title');
    expect(mdDoc.chapters.length, 2);
    expect(mdDoc.chapters[1].blocks.any((b) => b.type == DocumentBlockType.listItem), isTrue);

    const rtf = r'{\rtf1\ansi{\fonttbl\f0 Arial;}Hello \u8212? World\par Second paragraph.}';
    final rtfDoc = MarkupDocumentEngine.parseRtfString(rtf, fallbackTitle: 'Memo');
    expect(rtfDoc.chapters.first.plainText, contains('Hello — World'));
    expect(rtfDoc.chapters.first.plainText, contains('Second paragraph.'));

    const mhtml = '''
MIME-Version: 1.0
Content-Type: multipart/related; boundary="BOUND123"

--BOUND123
Content-Type: text/html
Content-Transfer-Encoding: quoted-printable

<html><head><title>Saved Web</title></head><body><h1>Article</h1><p>Hello=20World</p></body></html>
--BOUND123--
''';
    final mhtmlDoc = MarkupDocumentEngine.parseMhtmlString(mhtml);
    expect(mhtmlDoc.title, 'Saved Web');
    expect(mhtmlDoc.chapters.first.plainText, contains('Hello World'));
  });

  test('OfficeAndMobiEngine parses DOCX, ODT, and DRM-free PalmDOC LZ77 MOBI', () {
    const docxXml = '''
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>Part 1</w:t></w:r></w:p>
    <w:p><w:r><w:rPr><w:b/></w:rPr><w:t>Bold text</w:t></w:r></w:p>
  </w:body>
</w:document>
''';
    final docxDoc = OfficeAndMobiEngine.parseDocxBytes(
      makeZipBytes({'word/document.xml': utf8.encode(docxXml)}),
      fallbackTitle: 'Spec',
    );
    expect(docxDoc.chapters.first.blocks.first.type, DocumentBlockType.heading1);
    expect(docxDoc.chapters.first.blocks[1].runs.first.bold, isTrue);

    const odtXml = '''
<office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
  xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0">
  <office:body><office:text>
    <text:h text:outline-level="1">ODT Title</text:h>
    <text:p>ODT body paragraph.</text:p>
  </office:text></office:body>
</office:document-content>
''';
    final odtDoc = OfficeAndMobiEngine.parseOdtBytes(
      makeZipBytes({'content.xml': utf8.encode(odtXml)}),
      fallbackTitle: 'OpenDoc',
    );
    expect(odtDoc.chapters.first.plainText, contains('ODT body paragraph.'));

    // PalmDOC LZ77 decompressor check: 0xC0 | 'a' -> " a"
    final decompressed = OfficeAndMobiEngine.decompressPalmDocLz77(
      Uint8List.fromList([0x48, 0x69, 0xC0 | 0x61]),
    );
    expect(utf8.decode(decompressed), 'Hi a');

    // Synthetic uncompressed DRM-free MOBI/PalmDOC container.
    final payload = utf8.encode('<html><body><h1>MOBI Chapter</h1><p>Hello Kindle world</p></body></html>');
    final record0 = ByteData(16)
      ..setUint16(0, 1, Endian.big) // uncompressed
      ..setUint16(8, 1, Endian.big) // 1 text record
      ..setUint16(12, 0, Endian.big); // DRM-free
    final header = Uint8List(78 + 2 * 8);
    final headerData = ByteData.sublistView(header);
    final nameBytes = latin1.encode('MyMobiBook');
    header.setRange(0, nameBytes.length, nameBytes);
    headerData.setUint16(76, 2, Endian.big); // 2 records total
    final rec0Offset = header.length;
    final rec1Offset = rec0Offset + record0.lengthInBytes;
    headerData.setUint32(78, rec0Offset, Endian.big);
    headerData.setUint32(86, rec1Offset, Endian.big);

    final mobiBytes = BytesBuilder()
      ..add(header)
      ..add(record0.buffer.asUint8List())
      ..add(payload);

    final mobiDoc = OfficeAndMobiEngine.parseMobiBytes(mobiBytes.takeBytes());
    expect(mobiDoc.title, 'MyMobiBook');
    expect(mobiDoc.chapters.first.plainText, contains('Hello Kindle world'));
  });

  test('ComicArchiveEngine naturally sorts CBZ pages and detects RAR signatures', () {
    final cbzBytes = makeZipBytes({
      'page10.png': samplePng,
      'page2.png': samplePng,
      'page1.png': samplePng,
    });
    final comic = ComicArchiveEngine.openBytes(cbzBytes, fallbackTitle: 'Manga');
    expect(comic.pages.map((p) => p.name), ['page1.png', 'page2.png', 'page10.png']);

    // RAR signature triggers helpful FormatException.
    expect(
      () => ComicArchiveEngine.openBytes([0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x01, 0x00]),
      throwsFormatException,
    );
    expect(DocumentEngineFactory.renderKindFor(BookFormat.pdf), DocumentRenderKind.pdf);
    expect(DocumentEngineFactory.renderKindFor(BookFormat.cbz), DocumentRenderKind.comic);
  });

  testWidgets('ReflowableReaderScreen renders chapters, TOC navigation, and persists progress', (
    WidgetTester tester,
  ) async {
    final db = await AppDatabase.openInMemory(factory: databaseFactoryFfiNoIsolate);
    addTearDown(db.close);

    final now = DateTime(2026, 12, 26);
    final book = Book(
      id: 'b_reflow',
      title: 'Test Novel',
      filePath: '/virtual/test.epub',
      fileName: 'test.epub',
      fileFormat: BookFormat.epub,
      addedAt: now,
      updatedAt: now,
    );
    await db.books.upsert(book);

    const parsedDoc = ParsedBookDocument(
      title: 'Test Novel',
      chapters: [
        DocumentChapter(
          index: 0,
          title: 'Chapter 1',
          blocks: [
            DocumentBlock(
              type: DocumentBlockType.heading1,
              runs: [TextRun(text: 'Chapter 1')],
            ),
            DocumentBlock(
              type: DocumentBlockType.paragraph,
              runs: [TextRun(text: 'Opening paragraph text.')],
            ),
          ],
        ),
        DocumentChapter(
          index: 1,
          title: 'Chapter 2',
          blocks: [
            DocumentBlock(
              type: DocumentBlockType.heading1,
              runs: [TextRun(text: 'Chapter 2')],
            ),
            DocumentBlock(
              type: DocumentBlockType.paragraph,
              runs: [TextRun(text: 'Second chapter arrival.')],
            ),
          ],
        ),
      ],
      toc: [
        TocEntry(title: 'Chapter 1', chapterIndex: 0),
        TocEntry(title: 'Chapter 2', chapterIndex: 1),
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

    expect(find.text('Opening paragraph text.'), findsOneWidget);

    // Open TOC and jump to Chapter 2.
    await tester.tap(find.byKey(const ValueKey('reader_toc_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chapter 2'));
    await tester.pumpAndSettle();

    expect(find.text('Second chapter arrival.'), findsOneWidget);
    final updated = await db.books.findById('b_reflow');
    expect(updated!.currentChapterIndex, 1);
    expect(updated.progress, closeTo(1.0, 0.01));
  });

  testWidgets('ComicReaderScreen toggles Manga RTL and Double-Page Spread modes', (
    WidgetTester tester,
  ) async {
    final db = await AppDatabase.openInMemory(factory: databaseFactoryFfiNoIsolate);
    addTearDown(db.close);

    final now = DateTime(2026, 12, 26);
    final book = Book(
      id: 'b_comic',
      title: 'Space Manga',
      filePath: '/virtual/manga.cbz',
      fileName: 'manga.cbz',
      fileFormat: BookFormat.cbz,
      addedAt: now,
      updatedAt: now,
    );
    await db.books.upsert(book);

    final archive = ComicArchiveDocument(
      title: 'Space Manga',
      pages: [
        ComicPageEntry(index: 0, name: '01.png', bytes: samplePng),
        ComicPageEntry(index: 1, name: '02.png', bytes: samplePng),
        ComicPageEntry(index: 2, name: '03.png', bytes: samplePng),
      ],
    );

    await tester.pumpWidget(
      AppDatabaseScope(
        database: db,
        child: MaterialApp(
          home: ComicReaderScreen(book: book, preloadedArchive: archive),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1 / 3'), findsOneWidget);
    expect(find.text('LTR'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('comic_rtl_toggle')));
    await tester.pumpAndSettle();
    expect(find.text('RTL'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('comic_spread_toggle')));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNWidgets(2));
  });
}
