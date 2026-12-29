import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../../core/database/database.dart';
import '../models/sync_models.dart';

/// Complete one-tap Backup & Restore Archive service for LunarLeaf Reader.
///
/// Packs the entire library state into a portable `.llbackup` (ZIP) archive:
/// - `manifest.json` (format metadata & item counts)
/// - `library.json` (books, shelves, tags, book_shelves, book_tags)
/// - `annotations.json` (bookmarks & highlights)
/// - `stats.json` (reading sessions & daily goals)
/// - `settings.json` (app settings & built-in/custom reader themes)
/// - `covers/*` (bundled book cover images)
class BackupRestoreService {
  BackupRestoreService({
    required AppDatabase database,
    required this.coversDirectoryProvider,
  }) : _db = database;

  static const String archiveExtension = '.llbackup';
  static const int formatVersion = 1;

  final AppDatabase _db;
  final Future<Directory> Function() coversDirectoryProvider;

  /// Creates a complete `.llbackup` ZIP archive inside [outputDirectory].
  Future<BackupArchiveReport> exportBackupArchive({
    required Directory outputDirectory,
    String? customFileName,
  }) async {
    if (!await outputDirectory.exists()) {
      await outputDirectory.create(recursive: true);
    }

    final rawDb = _db.rawDatabase;
    final books = await rawDb.query('books');
    final shelves = await rawDb.query('shelves');
    final bookShelves = await rawDb.query('book_shelves');
    final tags = await rawDb.query('tags');
    final bookTags = await rawDb.query('book_tags');
    final bookmarks = await rawDb.query('bookmarks');
    final highlights = await rawDb.query('highlights');
    final sessions = await rawDb.query('reading_sessions');
    final themes = await rawDb.query('reader_themes');
    final settings = await rawDb.query('app_settings');

    final archive = Archive();
    var coversBundled = 0;
    final rewrittenBooks = <Map<String, Object?>>[];

    for (final book in books) {
      final copy = Map<String, Object?>.from(book);
      final coverPath = book['cover_path'] as String?;
      if (coverPath != null && coverPath.isNotEmpty) {
        final coverFile = File(coverPath);
        if (await coverFile.exists()) {
          final bytes = await coverFile.readAsBytes();
          final coverEntryName = 'covers/${p.basename(coverPath)}';
          archive.addFile(ArchiveFile(coverEntryName, bytes.length, bytes));
          copy['backup_cover_entry'] = coverEntryName;
          coversBundled++;
        }
      }
      rewrittenBooks.add(copy);
    }

    final manifest = {
      'app': 'LunarLeaf Reader',
      'format': 'lunarleaf_backup',
      'version': formatVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'counts': {
        'books': books.length,
        'shelves': shelves.length,
        'tags': tags.length,
        'bookmarks': bookmarks.length,
        'highlights': highlights.length,
        'sessions': sessions.length,
        'themes': themes.length,
        'covers': coversBundled,
      },
    };

    _addJsonFile(archive, 'manifest.json', manifest);
    _addJsonFile(archive, 'library.json', {
      'books': rewrittenBooks,
      'shelves': shelves,
      'book_shelves': bookShelves,
      'tags': tags,
      'book_tags': bookTags,
    });
    _addJsonFile(archive, 'annotations.json', {
      'bookmarks': bookmarks,
      'highlights': highlights,
    });
    _addJsonFile(archive, 'stats.json', {
      'reading_sessions': sessions,
    });
    _addJsonFile(archive, 'settings.json', {
      'reader_themes': themes,
      'app_settings': settings,
    });

    final zipBytes = ZipEncoder().encode(archive);
    final stamp = _timestampSlug(DateTime.now());
    final fileName = customFileName ?? 'LunarLeaf_Backup_$stamp$archiveExtension';
    final outFile = File(p.join(outputDirectory.path, fileName));
    await outFile.writeAsBytes(zipBytes, flush: true);

    return BackupArchiveReport(
      booksCount: books.length,
      shelvesCount: shelves.length,
      tagsCount: tags.length,
      bookmarksCount: bookmarks.length,
      highlightsCount: highlights.length,
      sessionsCount: sessions.length,
      themesCount: themes.length,
      coversCount: coversBundled,
      archivePath: outFile.path,
      archiveSizeBytes: zipBytes.length,
    );
  }

  /// Restores a `.llbackup` (or `.zip`) backup archive from [archiveFilePath].
  Future<BackupArchiveReport> restoreFromFile(
    String archiveFilePath, {
    BackupRestoreMode mode = BackupRestoreMode.merge,
  }) async {
    final file = File(archiveFilePath);
    if (!await file.exists()) {
      throw const FileSystemException('Backup archive file does not exist.');
    }
    final bytes = await file.readAsBytes();
    return restoreFromBytes(bytes, mode: mode, sourcePath: archiveFilePath);
  }

  /// Restores a complete backup from raw ZIP [bytes].
  Future<BackupArchiveReport> restoreFromBytes(
    List<int> bytes, {
    BackupRestoreMode mode = BackupRestoreMode.merge,
    String? sourcePath,
  }) async {
    final archive = ZipDecoder().decodeBytes(bytes);

    final manifest = _readJsonFile(archive, 'manifest.json');
    if (manifest == null || manifest['format'] != 'lunarleaf_backup') {
      throw const FormatException(
        'Selected file is not a valid LunarLeaf backup archive.',
      );
    }

    final libraryJson = _readJsonFile(archive, 'library.json') ?? const {};
    final annotationsJson =
        _readJsonFile(archive, 'annotations.json') ?? const {};
    final statsJson = _readJsonFile(archive, 'stats.json') ?? const {};
    final settingsJson = _readJsonFile(archive, 'settings.json') ?? const {};

    // Restore bundled cover files first so restored books have valid local paths.
    final coversDir = await coversDirectoryProvider();
    if (!await coversDir.exists()) {
      await coversDir.create(recursive: true);
    }
    final restoredCoverPaths = <String, String>{};
    for (final entry in archive.files) {
      if (!entry.isFile || !entry.name.startsWith('covers/')) continue;
      final fileName = p.basename(entry.name);
      if (fileName.isEmpty) continue;
      final outPath = p.join(coversDir.path, fileName);
      final data = entry.content as List<int>;
      await File(outPath).writeAsBytes(data, flush: true);
      restoredCoverPaths[entry.name] = outPath;
    }

    final books = _extractRowList(libraryJson['books']);
    final shelves = _extractRowList(libraryJson['shelves']);
    final bookShelves = _extractRowList(libraryJson['book_shelves']);
    final tags = _extractRowList(libraryJson['tags']);
    final bookTags = _extractRowList(libraryJson['book_tags']);
    final bookmarks = _extractRowList(annotationsJson['bookmarks']);
    final highlights = _extractRowList(annotationsJson['highlights']);
    final sessions = _extractRowList(statsJson['reading_sessions']);
    final themes = _extractRowList(settingsJson['reader_themes']);
    final settings = _extractRowList(settingsJson['app_settings']);

    final rawDb = _db.rawDatabase;
    await rawDb.transaction((txn) async {
      if (mode == BackupRestoreMode.replace) {
        await txn.delete('reading_sessions');
        await txn.delete('highlights');
        await txn.delete('bookmarks');
        await txn.delete('book_tags');
        await txn.delete('book_shelves');
        await txn.delete('tags');
        await txn.delete('shelves');
        await txn.delete('books');
        await txn.delete('reader_themes', where: 'is_built_in = 0');
      }

      // 1. Restore/merge books safely (UPDATE before INSERT to avoid ON DELETE CASCADE
      //    wiping local relations, and remap backup book_id -> existing book_id when
      //    the same file was already re-imported with a new UUID).
      final existingBooks = await txn.query(
        'books',
        columns: const ['id', 'file_path', 'file_hash'],
      );
      final bookIdById = <String, String>{};
      final bookIdByPath = <String, String>{};
      final bookIdByHash = <String, String>{};
      for (final eb in existingBooks) {
        final id = eb['id'] as String?;
        final fp = eb['file_path'] as String?;
        final fh = eb['file_hash'] as String?;
        if (id != null) bookIdById[id] = id;
        if (id != null && fp != null && fp.isNotEmpty) bookIdByPath[fp] = id;
        if (id != null && fh != null && fh.isNotEmpty) bookIdByHash[fh] = id;
      }
      final remappedBookIds = <String, String>{};

      for (final row in books) {
        final mutable = Map<String, Object?>.from(row);
        final backupCoverEntry = mutable.remove('backup_cover_entry') as String?;
        if (backupCoverEntry != null &&
            restoredCoverPaths.containsKey(backupCoverEntry)) {
          mutable['cover_path'] = restoredCoverPaths[backupCoverEntry];
        }
        final backupId = mutable['id'] as String?;
        if (backupId == null || backupId.isEmpty) continue;
        final fp = mutable['file_path'] as String?;
        final fh = mutable['file_hash'] as String?;

        final matchedLocalId = bookIdById[backupId] ??
            (fp != null ? bookIdByPath[fp] : null) ??
            (fh != null && fh.isNotEmpty ? bookIdByHash[fh] : null);

        if (matchedLocalId != null) {
          // Keep local file_path if it differs (e.g. restored on a new device where
          // the book was already re-imported at a new path).
          final updateRow = Map<String, Object?>.from(mutable)
            ..remove('id');
          if (fp != null && bookIdByPath[fp] != matchedLocalId) {
            updateRow.remove('file_path');
          }
          await txn.update(
            'books',
            updateRow,
            where: 'id = ?',
            whereArgs: [matchedLocalId],
          );
          remappedBookIds[backupId] = matchedLocalId;
        } else {
          await txn.insert(
            'books',
            mutable,
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
          remappedBookIds[backupId] = backupId;
          bookIdById[backupId] = backupId;
          if (fp != null && fp.isNotEmpty) bookIdByPath[fp] = backupId;
          if (fh != null && fh.isNotEmpty) bookIdByHash[fh] = backupId;
        }
      }

      // 2. Restore/merge shelves without triggering ON DELETE CASCADE on name/id match.
      final existingShelves =
          await txn.query('shelves', columns: const ['id', 'name']);
      final shelfIdById = <String, String>{};
      final shelfIdByLowerName = <String, String>{};
      for (final es in existingShelves) {
        final id = es['id'] as String?;
        final name = (es['name'] as String?)?.trim().toLowerCase();
        if (id != null) shelfIdById[id] = id;
        if (id != null && name != null && name.isNotEmpty) {
          shelfIdByLowerName[name] = id;
        }
      }
      final remappedShelfIds = <String, String>{};

      for (final row in shelves) {
        final backupId = row['id'] as String?;
        final name = (row['name'] as String?)?.trim() ?? '';
        if (backupId == null || name.isEmpty) continue;
        final lower = name.toLowerCase();
        final matchedId = shelfIdById[backupId] ?? shelfIdByLowerName[lower];
        if (matchedId != null) {
          final updateRow = Map<String, Object?>.from(row)..remove('id');
          await txn.update(
            'shelves',
            updateRow,
            where: 'id = ?',
            whereArgs: [matchedId],
          );
          remappedShelfIds[backupId] = matchedId;
        } else {
          await txn.insert(
            'shelves',
            row,
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
          remappedShelfIds[backupId] = backupId;
          shelfIdById[backupId] = backupId;
          shelfIdByLowerName[lower] = backupId;
        }
      }

      // 3. Restore/merge tags without triggering ON DELETE CASCADE.
      final existingTags =
          await txn.query('tags', columns: const ['id', 'name']);
      final tagIdById = <String, String>{};
      final tagIdByLowerName = <String, String>{};
      for (final et in existingTags) {
        final id = et['id'] as String?;
        final name = (et['name'] as String?)?.trim().toLowerCase();
        if (id != null) tagIdById[id] = id;
        if (id != null && name != null && name.isNotEmpty) {
          tagIdByLowerName[name] = id;
        }
      }
      final remappedTagIds = <String, String>{};

      for (final row in tags) {
        final backupId = row['id'] as String?;
        final name = (row['name'] as String?)?.trim() ?? '';
        if (backupId == null || name.isEmpty) continue;
        final lower = name.toLowerCase();
        final matchedId = tagIdById[backupId] ?? tagIdByLowerName[lower];
        if (matchedId != null) {
          final updateRow = Map<String, Object?>.from(row)..remove('id');
          await txn.update(
            'tags',
            updateRow,
            where: 'id = ?',
            whereArgs: [matchedId],
          );
          remappedTagIds[backupId] = matchedId;
        } else {
          await txn.insert(
            'tags',
            row,
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
          remappedTagIds[backupId] = backupId;
          tagIdById[backupId] = backupId;
          tagIdByLowerName[lower] = backupId;
        }
      }

      // 4. Restore book_shelves & book_tags with remapped IDs.
      for (final row in bookShelves) {
        final bId = remappedBookIds[row['book_id']] ?? row['book_id'] as String?;
        final sId =
            remappedShelfIds[row['shelf_id']] ?? row['shelf_id'] as String?;
        if (bId == null ||
            sId == null ||
            !bookIdById.containsKey(bId) ||
            !shelfIdById.containsKey(sId)) {
          continue;
        }
        await txn.insert(
          'book_shelves',
          {
            'book_id': bId,
            'shelf_id': sId,
            'added_at': row['added_at'] ?? DateTime.now().millisecondsSinceEpoch,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }

      for (final row in bookTags) {
        final bId = remappedBookIds[row['book_id']] ?? row['book_id'] as String?;
        final tId = remappedTagIds[row['tag_id']] ?? row['tag_id'] as String?;
        if (bId == null ||
            tId == null ||
            !bookIdById.containsKey(bId) ||
            !tagIdById.containsKey(tId)) {
          continue;
        }
        await txn.insert(
          'book_tags',
          {'book_id': bId, 'tag_id': tId},
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }

      // 5. Restore bookmarks, highlights, and reading sessions with remapped book_id.
      for (final row in bookmarks) {
        final bId = remappedBookIds[row['book_id']] ?? row['book_id'] as String?;
        if (bId == null || !bookIdById.containsKey(bId)) continue;
        final mutable = Map<String, Object?>.from(row)..['book_id'] = bId;
        await txn.insert(
          'bookmarks',
          mutable,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      for (final row in highlights) {
        final bId = remappedBookIds[row['book_id']] ?? row['book_id'] as String?;
        if (bId == null || !bookIdById.containsKey(bId)) continue;
        final mutable = Map<String, Object?>.from(row)..['book_id'] = bId;
        await txn.insert(
          'highlights',
          mutable,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      for (final row in sessions) {
        final bId = remappedBookIds[row['book_id']] ?? row['book_id'] as String?;
        if (bId == null || !bookIdById.containsKey(bId)) continue;
        final mutable = Map<String, Object?>.from(row)..['book_id'] = bId;
        await txn.insert(
          'reading_sessions',
          mutable,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      // 6. Restore themes safely (update by id or name to avoid UNIQUE collision).
      for (final row in themes) {
        final id = row['id'] as String?;
        final name = row['name'] as String?;
        if (id == null || name == null) continue;
        final updated = await txn.update(
          'reader_themes',
          Map<String, Object?>.from(row)..remove('id'),
          where: 'id = ? OR LOWER(name) = LOWER(?)',
          whereArgs: [id, name],
        );
        if (updated == 0) {
          await txn.insert(
            'reader_themes',
            row,
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
      }

      // 7. Restore app settings.
      for (final row in settings) {
        await txn.insert(
          'app_settings',
          row,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });

    return BackupArchiveReport(
      booksCount: books.length,
      shelvesCount: shelves.length,
      tagsCount: tags.length,
      bookmarksCount: bookmarks.length,
      highlightsCount: highlights.length,
      sessionsCount: sessions.length,
      themesCount: themes.length,
      coversCount: restoredCoverPaths.length,
      archivePath: sourcePath,
      archiveSizeBytes: bytes.length,
    );
  }

  static void _addJsonFile(
    Archive archive,
    String fileName,
    Map<String, dynamic> data,
  ) {
    final encoded = utf8.encode(const JsonEncoder.withIndent('  ').convert(data));
    archive.addFile(ArchiveFile(fileName, encoded.length, encoded));
  }

  static Map<String, dynamic>? _readJsonFile(Archive archive, String fileName) {
    final entry = archive.findFile(fileName);
    if (entry == null || !entry.isFile) return null;
    final decoded = jsonDecode(utf8.decode(entry.content as List<int>));
    return decoded is Map<String, dynamic> ? decoded : null;
  }

  static List<Map<String, Object?>> _extractRowList(dynamic value) {
    if (value is! List) return const [];
    return value
        .whereType<Map>()
        .map((m) => m.map((k, v) => MapEntry(k.toString(), v as Object?)))
        .toList();
  }

  static String _timestampSlug(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}${two(dt.month)}${two(dt.day)}_${two(dt.hour)}${two(dt.minute)}';
  }
}
