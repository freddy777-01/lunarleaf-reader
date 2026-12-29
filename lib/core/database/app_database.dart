import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'database_schema.dart';
import 'repositories/annotation_repository.dart';
import 'repositories/book_repository.dart';
import 'repositories/reading_stats_repository.dart';
import 'repositories/shelf_repository.dart';
import 'repositories/settings_repository.dart';

/// Central SQLite database service exposing typed repositories for all features.
class AppDatabase {
  AppDatabase._(this._db)
      : books = BookRepository(_db),
        shelves = ShelfRepository(_db),
        annotations = AnnotationRepository(_db),
        stats = ReadingStatsRepository(_db),
        settings = SettingsRepository(_db);

  final Database _db;

  final BookRepository books;
  final ShelfRepository shelves;
  final AnnotationRepository annotations;
  final ReadingStatsRepository stats;
  final SettingsRepository settings;

  Database get rawDatabase => _db;

  bool get isOpen => _db.isOpen;

  /// Opens the persistent application SQLite database (or a custom path/factory for tests).
  static Future<AppDatabase> open({
    String? databasePath,
    DatabaseFactory? factory,
  }) async {
    final dbFactory = factory ?? databaseFactory;
    final path = databasePath ??
        p.join(await dbFactory.getDatabasesPath(), DatabaseSchema.fileName);

    final db = await dbFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: DatabaseSchema.version,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, version) async {
          final batch = db.batch();
          for (final stmt in DatabaseSchema.createTableStatements) {
            batch.execute(stmt);
          }
          for (final indexStmt in DatabaseSchema.createIndexStatements) {
            batch.execute(indexStmt);
          }
          final now = DateTime.now();
          for (final preset in DatabaseSchema.defaultReaderThemes(now)) {
            batch.insert(
              'reader_themes',
              preset.toMap(),
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
          await batch.commit(noResult: true);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            final nowMs = DateTime.now().millisecondsSinceEpoch;
            // Upgrade legacy blue-slate Night theme to Warm Matte Charcoal
            await db.update(
              'reader_themes',
              {
                'background_color': 0xFF1F1E1C,
                'text_color': 0xFFCCC7BC,
                'link_color': 0xFF8AB89A,
                'updated_at': nowMs,
              },
              where: 'id = ? AND is_built_in = 1',
              whereArgs: ['theme_night'],
            );
            // Warm up AMOLED Black ink for lower eye strain
            await db.update(
              'reader_themes',
              {
                'text_color': 0xFFB8B3A8,
                'link_color': 0xFFD49B4B,
                'updated_at': nowMs,
              },
              where: 'id = ? AND is_built_in = 1',
              whereArgs: ['theme_amoled'],
            );
            // Insert new Warm Night bedtime preset
            final warmNight = DatabaseSchema.defaultReaderThemes(DateTime.now())
                .firstWhere((t) => t.id == 'theme_warm_night');
            await db.insert(
              'reader_themes',
              warmNight.toMap(),
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
        },
      ),
    );

    return AppDatabase._(db);
  }

  /// Opens an isolated in-memory database, ideal for unit and widget tests.
  static Future<AppDatabase> openInMemory({required DatabaseFactory factory}) {
    return open(databasePath: inMemoryDatabasePath, factory: factory);
  }

  Future<void> close() => _db.close();
}
