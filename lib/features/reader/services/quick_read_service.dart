import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/database/database.dart';
import '../../../core/models/book.dart';
import '../../library/data/book_import_service.dart';

/// Manages LunarLeaf Reader's **Quick Read Mode** (untracked document viewing):
/// - Opens external files (Downloads, WhatsApp, Email, Files) and unimported
///   My Files entries without adding them to the Shelf, Continue Reading card,
///   Home Widgets, Reading Stats, or Backups/Cloud Sync.
/// - Allows promoting any Quick Read document to the Shelf in one tap while
///   preserving the user's current reading position.
/// - Persists the optional "Auto-add external files to Shelf" preference
///   (default `false` = Quick Read).
abstract final class QuickReadService {
  static const String autoImportExternalKey =
      'quick_read_auto_import_external_v1';

  /// Returns `true` if externally opened files should automatically import to
  /// the Shelf. Defaults to `false` (Quick Read Mode).
  static Future<bool> getAutoImportExternal(AppDatabase? db) async {
    return (await db?.settings.getBool(autoImportExternalKey)) ?? false;
  }

  static Future<void> setAutoImportExternal(
    AppDatabase? db,
    bool value,
  ) async {
    await db?.settings.setBool(autoImportExternalKey, value);
  }

  /// Creates a lightweight in-memory [Book] descriptor for Quick Read Mode
  /// without inserting anything into SQLite.
  static Book buildEphemeralBook(String filePath) {
    final now = DateTime.now();
    final fileName = p.basename(filePath);
    final rawTitle = p.basenameWithoutExtension(filePath).trim();
    final cleanTitle = rawTitle.isEmpty
        ? fileName
        : rawTitle.replaceAll(RegExp(r'[_]+'), ' ').trim();
    final file = File(filePath);
    final sizeBytes = file.existsSync() ? file.lengthSync() : 0;

    return Book(
      id: 'quick_read_${now.microsecondsSinceEpoch}',
      title: cleanTitle,
      author: '',
      filePath: filePath,
      fileName: fileName,
      fileFormat: BookImportService.detectFormat(filePath),
      fileSizeBytes: sizeBytes,
      addedAt: now,
      updatedAt: now,
    );
  }

  /// Promotes an active Quick Read document into the persistent Library Shelf
  /// and carries over the user's current reading position.
  static Future<Book?> promoteToShelf({
    required AppDatabase db,
    required Book ephemeralBook,
    Future<Directory> Function()? coversDirectoryProvider,
    double progress = 0.0,
    int currentChapterIndex = 0,
    String? currentChapterTitle,
    int currentPage = 0,
    int totalPages = 0,
    String? locatorJson,
  }) async {
    final existing = await db.books.findByFilePath(ephemeralBook.filePath);
    Book? target = existing;

    if (target == null) {
      final importer = BookImportService(
        database: db,
        coversDirectoryProvider: coversDirectoryProvider ?? _defaultCoversDir,
      );
      final batch = await importer.importFiles([ephemeralBook.filePath]);
      target = batch.imported.isNotEmpty
          ? batch.imported.first
          : await db.books.findByFilePath(ephemeralBook.filePath);
    }

    if (target == null) return null;

    if (progress > 0 || currentPage > 0 || currentChapterIndex > 0) {
      await db.books.updateProgress(
        bookId: target.id,
        progress: progress.clamp(0.0, 1.0),
        currentChapterIndex: currentChapterIndex,
        currentChapterTitle: currentChapterTitle,
        currentPage: currentPage,
        totalPages: totalPages,
        locatorJson: locatorJson,
      );
      target = (await db.books.findById(target.id)) ?? target;
    }

    return target;
  }

  static Future<Directory> _defaultCoversDir() async {
    try {
      final docs = await getApplicationDocumentsDirectory();
      return Directory(p.join(docs.path, 'covers'));
    } catch (_) {
      return Directory.systemTemp;
    }
  }
}
