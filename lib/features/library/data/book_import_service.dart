import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import '../../../core/database/database.dart';
import '../../../core/models/models.dart';
import '../../../core/utils/html_text_formatter.dart';

class ImportResult {
  const ImportResult({
    this.book,
    this.wasDuplicate = false,
    this.error,
  });

  final Book? book;
  final bool wasDuplicate;
  final String? error;

  bool get isSuccess => book != null && !wasDuplicate && error == null;
}

class ImportBatchResult {
  const ImportBatchResult({
    required this.imported,
    required this.duplicatePaths,
    required this.failedPaths,
  });

  final List<Book> imported;
  final List<String> duplicatePaths;
  final Map<String, String> failedPaths;

  int get totalProcessed =>
      imported.length + duplicatePaths.length + failedPaths.length;
}

class ExtractedBookMetadata {
  const ExtractedBookMetadata({
    required this.title,
    this.author = '',
    this.series,
    this.seriesIndex,
    this.description,
    this.publisher,
    this.language,
    this.isbn,
    this.coverBytes,
    this.coverExtension,
  });

  final String title;
  final String author;
  final String? series;
  final double? seriesIndex;
  final String? description;
  final String? publisher;
  final String? language;
  final String? isbn;
  final List<int>? coverBytes;
  final String? coverExtension;
}

/// Imports e-book files and folders into SQLite, performing SHA-256 duplicate
/// detection and extracting metadata & cover images for EPUB, CBZ, FB2, and more.
class BookImportService {
  BookImportService({
    required AppDatabase database,
    required this.coversDirectoryProvider,
  }) : _db = database;

  final AppDatabase _db;
  final Future<Directory> Function() coversDirectoryProvider;

  static const Set<String> supportedExtensions = {
    'epub',
    'txt',
    'pdf',
    'cbz',
    'cbr',
    'fb2',
    'html',
    'htm',
    'mhtml',
    'mht',
    'md',
    'markdown',
    'rtf',
    'mobi',
    'azw3',
    'prc',
    'docx',
    'odt',
  };

  static bool isSupportedFilePath(String filePath) {
    final lower = filePath.toLowerCase();
    if (lower.endsWith('.fb2.zip')) return true;
    final ext = p.extension(lower).replaceFirst('.', '');
    return supportedExtensions.contains(ext);
  }

  static BookFormat detectFormat(String filePath) {
    final lower = filePath.toLowerCase();
    if (lower.endsWith('.fb2.zip')) return BookFormat.fb2;
    final ext = p.extension(lower).replaceFirst('.', '');
    if (ext == 'htm' || ext == 'mhtml' || ext == 'mht') return BookFormat.html;
    if (ext == 'markdown') return BookFormat.md;
    if (ext == 'prc') return BookFormat.mobi;
    return BookFormat.fromExtension(ext);
  }

  /// Copies a file picked from Android's ephemeral `cache/file_picker/` directory
  /// into a persistent app-managed `books/` folder so OS cache cleanup never
  /// deletes imported books.
  static Future<String> persistIfTemporaryCachePath(
    String sourcePath,
    Directory persistentBooksDir,
  ) async {
    final normalized = sourcePath.replaceAll('\\', '/').toLowerCase();
    final isTempCache = normalized.contains('/cache/file_picker/') ||
        normalized.contains('/code_cache/');
    if (!isTempCache) return sourcePath;

    final sourceFile = File(sourcePath);
    if (!await sourceFile.exists()) return sourcePath;

    if (!await persistentBooksDir.exists()) {
      await persistentBooksDir.create(recursive: true);
    }

    final fileName = p.basename(sourcePath);
    var destFile = File(p.join(persistentBooksDir.path, fileName));
    if (await destFile.exists()) {
      final stem = p.basenameWithoutExtension(fileName);
      final ext = p.extension(fileName);
      destFile = File(
        p.join(
          persistentBooksDir.path,
          '${stem}_${DateTime.now().millisecondsSinceEpoch}$ext',
        ),
      );
    }
    await sourceFile.copy(destFile.path);
    return destFile.path;
  }

  /// Imports a single local file into the library if not already present.
  Future<ImportResult> importFile(String filePath) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) {
        return const ImportResult(error: 'File does not exist');
      }
      if (!isSupportedFilePath(filePath)) {
        return const ImportResult(error: 'Unsupported e-book format');
      }

      // 1. Check path-based duplicate first.
      final existingByPath = await _db.books.findByFilePath(filePath);
      if (existingByPath != null) {
        return ImportResult(book: existingByPath, wasDuplicate: true);
      }

      final bytes = await file.readAsBytes();
      final hash = sha256.convert(bytes).toString();

      // 2. Check content-hash duplicate.
      final existingByHash = await _db.books.findByFileHash(hash);
      if (existingByHash != null) {
        return ImportResult(book: existingByHash, wasDuplicate: true);
      }

      final format = detectFormat(filePath);
      final fileName = p.basename(filePath);
      final metadata = _extractMetadata(
        fileName: fileName,
        format: format,
        bytes: bytes,
      );

      final now = DateTime.now();
      final id = 'book_${hash.substring(0, 16)}_${now.microsecondsSinceEpoch}';

      String? coverPath;
      if (metadata.coverBytes != null && metadata.coverBytes!.isNotEmpty) {
        coverPath = await _saveCoverBytes(
          bookId: id,
          bytes: metadata.coverBytes!,
          extension: metadata.coverExtension ?? '.jpg',
        );
      }

      final book = Book(
        id: id,
        title: metadata.title,
        author: metadata.author,
        series: metadata.series,
        seriesIndex: metadata.seriesIndex,
        description: metadata.description,
        publisher: metadata.publisher,
        language: metadata.language,
        isbn: metadata.isbn,
        filePath: filePath,
        fileName: fileName,
        fileFormat: format,
        fileSizeBytes: bytes.length,
        fileHash: hash,
        coverPath: coverPath,
        addedAt: now,
        updatedAt: now,
      );

      await _db.books.upsert(book);
      return ImportResult(book: book);
    } catch (e) {
      return ImportResult(error: e.toString());
    }
  }

  /// Imports multiple file paths and summarizes newly added, duplicate, and failed items.
  Future<ImportBatchResult> importFiles(Iterable<String> filePaths) async {
    final imported = <Book>[];
    final duplicates = <String>[];
    final failed = <String, String>{};

    for (final path in filePaths) {
      final result = await importFile(path);
      if (result.isSuccess && result.book != null) {
        imported.add(result.book!);
      } else if (result.wasDuplicate) {
        duplicates.add(path);
      } else {
        failed[path] = result.error ?? 'Unknown error';
      }
    }

    return ImportBatchResult(
      imported: imported,
      duplicatePaths: duplicates,
      failedPaths: failed,
    );
  }

  /// Recursively scans a directory for supported e-book files and imports them.
  ///
  /// Uses a resilient queue-based traversal so a single unreadable or restricted
  /// subfolder (such as Android system folders) never aborts the entire scan.
  Future<ImportBatchResult> scanDirectory(
    Directory directory, {
    Set<BookFormat>? allowedFormats,
    bool recursive = true,
  }) async {
    if (!await directory.exists()) {
      return const ImportBatchResult(
        imported: [],
        duplicatePaths: [],
        failedPaths: {},
      );
    }

    final candidates = <String>[];
    final queue = <Directory>[directory];
    final visited = <String>{};

    while (queue.isNotEmpty) {
      final current = queue.removeAt(0);
      final canonical = current.path;
      if (!visited.add(canonical)) continue;

      List<FileSystemEntity> entries;
      try {
        entries = current.listSync(followLinks: false);
      } on FileSystemException {
        // Skip restricted subfolders instead of aborting the entire scan.
        continue;
      }

      for (final entity in entries) {
        final name = p.basename(entity.path);
        if (name.startsWith('.')) continue;

        if (entity is Directory) {
          if (recursive) queue.add(entity);
        } else if (entity is File) {
          if (!isSupportedFilePath(entity.path)) continue;
          if (allowedFormats != null &&
              !allowedFormats.contains(detectFormat(entity.path))) {
            continue;
          }
          candidates.add(entity.path);
        }
      }
    }

    candidates.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return importFiles(candidates);
  }

  /// Copies a user-picked custom cover image into the managed covers folder.
  Future<String> saveCustomCover({
    required String bookId,
    required String sourceImagePath,
  }) async {
    final bytes = await File(sourceImagePath).readAsBytes();
    final ext = p.extension(sourceImagePath).toLowerCase();
    final safeExt = (ext == '.png' || ext == '.webp' || ext == '.jpeg' || ext == '.jpg')
        ? ext
        : '.jpg';
    return _saveCoverBytes(bookId: bookId, bytes: bytes, extension: safeExt);
  }

  Future<String> _saveCoverBytes({
    required String bookId,
    required List<int> bytes,
    required String extension,
  }) async {
    final dir = await coversDirectoryProvider();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final normalizedExt = extension.startsWith('.') ? extension : '.$extension';
    final outFile = File(p.join(dir.path, '$bookId$normalizedExt'));
    await outFile.writeAsBytes(bytes, flush: true);
    return outFile.path;
  }

  ExtractedBookMetadata _extractMetadata({
    required String fileName,
    required BookFormat format,
    required List<int> bytes,
  }) {
    final fallbackTitle = _cleanTitleFromFileName(fileName);
    try {
      return switch (format) {
        BookFormat.epub => _parseEpub(bytes, fallbackTitle),
        BookFormat.cbz => _parseCbz(bytes, fallbackTitle),
        BookFormat.fb2 => _parseFb2(fileName, bytes, fallbackTitle),
        _ => ExtractedBookMetadata(title: fallbackTitle),
      };
    } catch (_) {
      return ExtractedBookMetadata(title: fallbackTitle);
    }
  }

  ExtractedBookMetadata _parseEpub(List<int> bytes, String fallbackTitle) {
    final archive = ZipDecoder().decodeBytes(bytes);
    ArchiveFile? findEntry(String entryPath) {
      final normalized = entryPath.replaceAll('\\', '/').replaceFirst('./', '');
      for (final file in archive) {
        if (file.name.replaceAll('\\', '/') == normalized) return file;
      }
      for (final file in archive) {
        if (file.name.toLowerCase().replaceAll('\\', '/') ==
            normalized.toLowerCase()) {
          return file;
        }
      }
      return null;
    }

    String? opfPath;
    final containerEntry = findEntry('META-INF/container.xml');
    if (containerEntry != null) {
      final xml = XmlDocument.parse(
        utf8.decode(containerEntry.content as List<int>, allowMalformed: true),
      );
      final rootfile = xml.findAllElements('rootfile').firstOrNull;
      opfPath = rootfile?.getAttribute('full-path');
    }

    if (opfPath == null) {
      for (final f in archive) {
        if (f.name.toLowerCase().endsWith('.opf')) {
          opfPath = f.name;
          break;
        }
      }
    }

    if (opfPath == null) {
      return ExtractedBookMetadata(title: fallbackTitle);
    }

    final opfEntry = findEntry(opfPath);
    if (opfEntry == null) {
      return ExtractedBookMetadata(title: fallbackTitle);
    }

    final opfDoc = XmlDocument.parse(
      utf8.decode(opfEntry.content as List<int>, allowMalformed: true),
    );

    String? firstText(String localName) {
      for (final el in opfDoc.descendants.whereType<XmlElement>()) {
        if (el.name.local == localName) {
          final text = el.innerText.trim();
          if (text.isNotEmpty) return text;
        }
      }
      return null;
    }

    final rawTitle = firstText('title');
    final title = (rawTitle != null && rawTitle.isNotEmpty)
        ? HtmlTextFormatter.toPlainText(rawTitle)
        : fallbackTitle;
    final rawAuthor = firstText('creator');
    final author =
        rawAuthor != null ? HtmlTextFormatter.toPlainText(rawAuthor) : '';
    final description = firstText('description');
    final rawPublisher = firstText('publisher');
    final publisher = rawPublisher != null
        ? HtmlTextFormatter.toPlainText(rawPublisher)
        : null;
    final language = firstText('language');

    String? series;
    double? seriesIndex;
    String? coverMetaId;
    for (final meta in opfDoc.descendants.whereType<XmlElement>()) {
      if (meta.name.local != 'meta') continue;
      final nameAttr = meta.getAttribute('name')?.toLowerCase();
      final propAttr = meta.getAttribute('property')?.toLowerCase();
      if (nameAttr == 'cover') {
        coverMetaId = meta.getAttribute('content');
      } else if (nameAttr == 'calibre:series') {
        series = meta.getAttribute('content')?.trim();
      } else if (nameAttr == 'calibre:series_index') {
        seriesIndex = double.tryParse(meta.getAttribute('content') ?? '');
      } else if (propAttr == 'belongs-to-collection' && series == null) {
        series = meta.innerText.trim();
      }
    }

    // Resolve cover href from manifest.
    String? coverHref;
    for (final item in opfDoc.descendants.whereType<XmlElement>()) {
      if (item.name.local != 'item') continue;
      final id = item.getAttribute('id');
      final props = item.getAttribute('properties') ?? '';
      final mediaType = item.getAttribute('media-type') ?? '';
      final href = item.getAttribute('href');
      if (href == null) continue;
      if (props.split(' ').contains('cover-image') ||
          (coverMetaId != null && id == coverMetaId)) {
        coverHref = href;
        break;
      }
      if (coverHref == null &&
          mediaType.startsWith('image/') &&
          (id?.toLowerCase().contains('cover') == true ||
              href.toLowerCase().contains('cover'))) {
        coverHref = href;
      }
    }

    List<int>? coverBytes;
    String? coverExt;
    if (coverHref != null) {
      final opfDir = p.posix.dirname(opfPath.replaceAll('\\', '/'));
      final resolved = opfDir == '.'
          ? coverHref
          : p.posix.normalize(p.posix.join(opfDir, Uri.decodeFull(coverHref)));
      final coverEntry = findEntry(resolved) ?? findEntry(coverHref);
      if (coverEntry != null && coverEntry.isFile) {
        coverBytes = coverEntry.content as List<int>;
        coverExt = p.extension(coverEntry.name).toLowerCase();
        if (coverExt.isEmpty) coverExt = '.jpg';
      }
    }

    return ExtractedBookMetadata(
      title: title,
      author: author,
      series: series,
      seriesIndex: seriesIndex,
      description: description,
      publisher: publisher,
      language: language,
      coverBytes: coverBytes,
      coverExtension: coverExt,
    );
  }

  ExtractedBookMetadata _parseCbz(List<int> bytes, String fallbackTitle) {
    final archive = ZipDecoder().decodeBytes(bytes);
    const imageExts = {'.jpg', '.jpeg', '.png', '.webp'};
    final imageFiles = archive
        .where(
          (f) =>
              f.isFile &&
              !f.name.startsWith('__MACOSX') &&
              imageExts.contains(p.extension(f.name).toLowerCase()),
        )
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    if (imageFiles.isEmpty) {
      return ExtractedBookMetadata(title: fallbackTitle);
    }

    final first = imageFiles.first;
    return ExtractedBookMetadata(
      title: fallbackTitle,
      coverBytes: first.content as List<int>,
      coverExtension: p.extension(first.name).toLowerCase(),
    );
  }

  ExtractedBookMetadata _parseFb2(
    String fileName,
    List<int> bytes,
    String fallbackTitle,
  ) {
    List<int> xmlBytes = bytes;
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
    if (titleInfo == null) {
      return ExtractedBookMetadata(title: fallbackTitle);
    }

    final title =
        titleInfo.findElements('book-title').firstOrNull?.innerText.trim();
    final authorEl = titleInfo.findElements('author').firstOrNull;
    final authorParts = <String>[
      if (authorEl?.findElements('first-name').firstOrNull?.innerText.trim()
          case final first? when first.isNotEmpty)
        first,
      if (authorEl?.findElements('last-name').firstOrNull?.innerText.trim()
          case final last? when last.isNotEmpty)
        last,
    ];
    final annotation =
        titleInfo.findElements('annotation').firstOrNull?.innerText.trim();
    final language =
        titleInfo.findElements('lang').firstOrNull?.innerText.trim();

    String? coverRef;
    final coverImage = titleInfo
        .findElements('coverpage')
        .firstOrNull
        ?.findElements('image')
        .firstOrNull;
    if (coverImage != null) {
      for (final attr in coverImage.attributes) {
        if (attr.name.local == 'href') {
          coverRef = attr.value.replaceFirst('#', '');
          break;
        }
      }
    }

    List<int>? coverBytes;
    String? coverExt;
    if (coverRef != null) {
      for (final binary in doc.findAllElements('binary')) {
        if (binary.getAttribute('id') == coverRef) {
          final cleaned = binary.innerText.replaceAll(RegExp(r'\s+'), '');
          coverBytes = base64Decode(cleaned);
          final ct = binary.getAttribute('content-type') ?? '';
          coverExt = ct.contains('png') ? '.png' : '.jpg';
          break;
        }
      }
    }

    return ExtractedBookMetadata(
      title: (title != null && title.isNotEmpty) ? title : fallbackTitle,
      author: authorParts.join(' '),
      description: (annotation != null && annotation.isNotEmpty)
          ? annotation
          : null,
      language: (language != null && language.isNotEmpty) ? language : null,
      coverBytes: coverBytes,
      coverExtension: coverExt,
    );
  }

  static String _cleanTitleFromFileName(String fileName) {
    var base = fileName;
    if (base.toLowerCase().endsWith('.fb2.zip')) {
      base = base.substring(0, base.length - 8);
    } else {
      base = p.basenameWithoutExtension(base);
    }
    final spaced = base.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
    return spaced.isEmpty ? fileName : spaced;
  }
}
