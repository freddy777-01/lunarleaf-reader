import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:mobile_book_reader/core/database/database.dart';
import 'package:mobile_book_reader/core/models/models.dart';
import 'package:mobile_book_reader/features/library/data/book_import_service.dart';

void main() {
  sqfliteFfiInit();

  late AppDatabase db;
  late Directory tempDir;
  late Directory coversDir;
  late BookImportService service;

  // Minimal 1x1 transparent PNG bytes.
  final samplePng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  );

  setUp(() async {
    db = await AppDatabase.openInMemory(factory: databaseFactoryFfi);
    tempDir = await Directory.systemTemp.createTemp('lunarleaf_import_test_');
    coversDir = Directory(p.join(tempDir.path, 'covers'));
    service = BookImportService(
      database: db,
      coversDirectoryProvider: () async => coversDir,
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  File writeZip(String fileName, Map<String, List<int>> entries) {
    final archive = Archive();
    for (final e in entries.entries) {
      archive.addFile(ArchiveFile(e.key, e.value.length, e.value));
    }
    final bytes = ZipEncoder().encode(archive);
    final file = File(p.join(tempDir.path, fileName));
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(bytes);
    return file;
  }

  test('extracts EPUB metadata, series, and embedded cover image', () async {
    const containerXml = '''
<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>
''';
    const opfXml = '''
<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>Dune</dc:title>
    <dc:creator>Frank Herbert</dc:creator>
    <dc:publisher>Chilton Books</dc:publisher>
    <dc:language>en</dc:language>
    <dc:description>Desert planet Arrakis epic.</dc:description>
    <meta name="cover" content="cover-img"/>
    <meta name="calibre:series" content="Dune Chronicles"/>
    <meta name="calibre:series_index" content="1"/>
  </metadata>
  <manifest>
    <item id="cover-img" href="images/cover.png" media-type="image/png" properties="cover-image"/>
  </manifest>
</package>
''';

    final epubFile = writeZip('dune.epub', {
      'META-INF/container.xml': utf8.encode(containerXml),
      'OEBPS/content.opf': utf8.encode(opfXml),
      'OEBPS/images/cover.png': samplePng,
    });

    final result = await service.importFile(epubFile.path);
    expect(result.isSuccess, isTrue);
    final book = result.book!;
    expect(book.title, 'Dune');
    expect(book.author, 'Frank Herbert');
    expect(book.series, 'Dune Chronicles');
    expect(book.seriesIndex, 1.0);
    expect(book.publisher, 'Chilton Books');
    expect(book.language, 'en');
    expect(book.fileFormat, BookFormat.epub);
    expect(book.coverPath, isNotNull);
    expect(File(book.coverPath!).existsSync(), isTrue);

    // Duplicate detection by file hash even when copied to a different path.
    final copyFile = await epubFile.copy(p.join(tempDir.path, 'dune_copy.epub'));
    final dupResult = await service.importFile(copyFile.path);
    expect(dupResult.wasDuplicate, isTrue);
    expect(await db.books.count(), 1);
  });

  test('extracts first page image cover from CBZ comic archive', () async {
    final cbzFile = writeZip('Akira_Vol_01.cbz', {
      '002.png': samplePng,
      '001.png': samplePng,
    });

    final result = await service.importFile(cbzFile.path);
    expect(result.isSuccess, isTrue);
    expect(result.book!.title, 'Akira Vol 01');
    expect(result.book!.fileFormat, BookFormat.cbz);
    expect(result.book!.coverPath, isNotNull);
    expect(File(result.book!.coverPath!).existsSync(), isTrue);
  });

  test('extracts FB2 metadata and embedded base64 cover', () async {
    final fb2Xml = '''
<?xml version="1.0" encoding="utf-8"?>
<FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0" xmlns:l="http://www.w3.org/1999/xlink">
  <description>
    <title-info>
      <author><first-name>Leo</first-name><last-name>Tolstoy</last-name></author>
      <book-title>War and Peace</book-title>
      <lang>en</lang>
      <coverpage><image l:href="#cover.png"/></coverpage>
    </title-info>
  </description>
  <binary id="cover.png" content-type="image/png">${base64Encode(samplePng)}</binary>
</FictionBook>
''';
    final fb2File = File(p.join(tempDir.path, 'war_and_peace.fb2'))
      ..writeAsStringSync(fb2Xml);

    final result = await service.importFile(fb2File.path);
    expect(result.isSuccess, isTrue);
    expect(result.book!.title, 'War and Peace');
    expect(result.book!.author, 'Leo Tolstoy');
    expect(result.book!.fileFormat, BookFormat.fb2);
    expect(result.book!.coverPath, isNotNull);
  });

  test('recursively scans directories, skips unsupported files and duplicates', () async {
    final scanRoot = Directory(p.join(tempDir.path, 'library_scan'))
      ..createSync(recursive: true);
    final subDir = Directory(p.join(scanRoot.path, 'nested'))..createSync();

    File(p.join(scanRoot.path, 'notes_one.txt')).writeAsStringSync('Hello book 1');
    File(p.join(subDir.path, 'guide_two.md')).writeAsStringSync('# Guide Two');
    File(p.join(subDir.path, 'ignored.exe')).writeAsStringSync('binary');

    final firstScan = await service.scanDirectory(scanRoot);
    expect(firstScan.imported.length, 2);
    expect(firstScan.duplicatePaths, isEmpty);
    expect(firstScan.failedPaths, isEmpty);

    final secondScan = await service.scanDirectory(scanRoot);
    expect(secondScan.imported, isEmpty);
    expect(secondScan.duplicatePaths.length, 2);
  });
}
