import '../models/reader_theme_preset.dart';

/// SQLite schema definitions, indices, and built-in seed data for MobileBookReader.
abstract final class DatabaseSchema {
  static const int version = 2;
  static const String fileName = 'mobile_book_reader.db';

  static const List<String> createTableStatements = [
    '''
    CREATE TABLE books (
      id TEXT PRIMARY KEY,
      title TEXT NOT NULL,
      author TEXT NOT NULL DEFAULT '',
      series TEXT,
      series_index REAL,
      description TEXT,
      publisher TEXT,
      language TEXT,
      isbn TEXT,
      file_path TEXT NOT NULL UNIQUE,
      file_name TEXT NOT NULL,
      file_format TEXT NOT NULL,
      file_size_bytes INTEGER NOT NULL DEFAULT 0,
      file_hash TEXT,
      cover_path TEXT,
      rating REAL NOT NULL DEFAULT 0.0,
      is_favorite INTEGER NOT NULL DEFAULT 0,
      is_hidden INTEGER NOT NULL DEFAULT 0,
      reading_status TEXT NOT NULL DEFAULT 'unread',
      progress REAL NOT NULL DEFAULT 0.0,
      current_chapter_index INTEGER NOT NULL DEFAULT 0,
      current_chapter_title TEXT,
      current_page INTEGER NOT NULL DEFAULT 0,
      total_pages INTEGER NOT NULL DEFAULT 0,
      locator_json TEXT,
      total_reading_seconds INTEGER NOT NULL DEFAULT 0,
      added_at INTEGER NOT NULL,
      last_read_at INTEGER,
      finished_at INTEGER,
      updated_at INTEGER NOT NULL
    )
    ''',
    '''
    CREATE TABLE shelves (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL UNIQUE,
      icon_name TEXT,
      color_value INTEGER,
      is_private INTEGER NOT NULL DEFAULT 0,
      sort_order INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL
    )
    ''',
    '''
    CREATE TABLE book_shelves (
      book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
      shelf_id TEXT NOT NULL REFERENCES shelves(id) ON DELETE CASCADE,
      added_at INTEGER NOT NULL,
      PRIMARY KEY (book_id, shelf_id)
    )
    ''',
    '''
    CREATE TABLE tags (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL UNIQUE,
      color_value INTEGER
    )
    ''',
    '''
    CREATE TABLE book_tags (
      book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
      tag_id TEXT NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
      PRIMARY KEY (book_id, tag_id)
    )
    ''',
    '''
    CREATE TABLE bookmarks (
      id TEXT PRIMARY KEY,
      book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
      title TEXT NOT NULL,
      chapter_index INTEGER NOT NULL DEFAULT 0,
      chapter_title TEXT,
      page_number INTEGER NOT NULL DEFAULT 0,
      progress REAL NOT NULL DEFAULT 0.0,
      locator_json TEXT,
      snippet TEXT,
      note TEXT,
      created_at INTEGER NOT NULL
    )
    ''',
    '''
    CREATE TABLE highlights (
      id TEXT PRIMARY KEY,
      book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
      chapter_index INTEGER NOT NULL DEFAULT 0,
      chapter_title TEXT,
      page_number INTEGER NOT NULL DEFAULT 0,
      selected_text TEXT NOT NULL,
      note TEXT,
      color_value INTEGER NOT NULL,
      style TEXT NOT NULL DEFAULT 'highlight',
      start_offset INTEGER NOT NULL DEFAULT 0,
      end_offset INTEGER NOT NULL DEFAULT 0,
      locator_json TEXT,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    )
    ''',
    '''
    CREATE TABLE reading_sessions (
      id TEXT PRIMARY KEY,
      book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
      started_at INTEGER NOT NULL,
      ended_at INTEGER NOT NULL,
      duration_seconds INTEGER NOT NULL DEFAULT 0,
      pages_read INTEGER NOT NULL DEFAULT 0,
      words_read INTEGER NOT NULL DEFAULT 0,
      session_date TEXT NOT NULL
    )
    ''',
    '''
    CREATE TABLE reader_themes (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL UNIQUE,
      is_built_in INTEGER NOT NULL DEFAULT 0,
      is_dark INTEGER NOT NULL DEFAULT 0,
      background_color INTEGER NOT NULL,
      text_color INTEGER NOT NULL,
      link_color INTEGER NOT NULL,
      background_image_path TEXT,
      font_family TEXT NOT NULL DEFAULT 'Serif',
      font_size REAL NOT NULL DEFAULT 18.0,
      line_height REAL NOT NULL DEFAULT 1.5,
      paragraph_spacing REAL NOT NULL DEFAULT 12.0,
      margin_horizontal REAL NOT NULL DEFAULT 20.0,
      margin_vertical REAL NOT NULL DEFAULT 24.0,
      blue_light_filter REAL NOT NULL DEFAULT 0.0,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    )
    ''',
    '''
    CREATE TABLE app_settings (
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL,
      updated_at INTEGER NOT NULL
    )
    ''',
  ];

  static const List<String> createIndexStatements = [
    'CREATE INDEX idx_books_last_read ON books(last_read_at DESC)',
    'CREATE INDEX idx_books_added_at ON books(added_at DESC)',
    'CREATE INDEX idx_books_status ON books(reading_status)',
    'CREATE INDEX idx_books_hash ON books(file_hash)',
    'CREATE INDEX idx_book_shelves_shelf ON book_shelves(shelf_id)',
    'CREATE INDEX idx_book_tags_tag ON book_tags(tag_id)',
    'CREATE INDEX idx_bookmarks_book ON bookmarks(book_id, created_at DESC)',
    'CREATE INDEX idx_highlights_book ON highlights(book_id, created_at DESC)',
    'CREATE INDEX idx_sessions_book ON reading_sessions(book_id, started_at DESC)',
    'CREATE INDEX idx_sessions_date ON reading_sessions(session_date)',
  ];

  static List<ReaderThemePreset> defaultReaderThemes(DateTime now) {
    return [
      ReaderThemePreset(
        id: 'theme_day',
        name: 'Day',
        isBuiltIn: true,
        isDark: false,
        backgroundColor: 0xFFFFFFFF,
        textColor: 0xFF1A1A1A,
        linkColor: 0xFF1D4ED8,
        createdAt: now,
        updatedAt: now,
      ),
      ReaderThemePreset(
        id: 'theme_sepia',
        name: 'Sepia',
        isBuiltIn: true,
        isDark: false,
        backgroundColor: 0xFFF4ECD8,
        textColor: 0xFF433422,
        linkColor: 0xFF9A3412,
        blueLightFilter: 0.12,
        createdAt: now,
        updatedAt: now,
      ),
      ReaderThemePreset(
        id: 'theme_warm_paper',
        name: 'Warm Paper',
        isBuiltIn: true,
        isDark: false,
        backgroundColor: 0xFFFAF6EE,
        textColor: 0xFF2C2620,
        linkColor: 0xFFB45309,
        blueLightFilter: 0.08,
        createdAt: now,
        updatedAt: now,
      ),
      ReaderThemePreset(
        id: 'theme_eye_care_green',
        name: 'Eye-Care Green',
        isBuiltIn: true,
        isDark: false,
        backgroundColor: 0xFFCDE5CE,
        textColor: 0xFF1D3322,
        linkColor: 0xFF047857,
        blueLightFilter: 0.15,
        createdAt: now,
        updatedAt: now,
      ),
      ReaderThemePreset(
        id: 'theme_night',
        name: 'Night',
        isBuiltIn: true,
        isDark: true,
        backgroundColor: 0xFF1F1E1C,
        textColor: 0xFFCCC7BC,
        linkColor: 0xFF8AB89A,
        createdAt: now,
        updatedAt: now,
      ),
      ReaderThemePreset(
        id: 'theme_warm_night',
        name: 'Warm Night',
        isBuiltIn: true,
        isDark: true,
        backgroundColor: 0xFF1A1612,
        textColor: 0xFFD4C4A8,
        linkColor: 0xFFD99B4E,
        blueLightFilter: 0.14,
        createdAt: now,
        updatedAt: now,
      ),
      ReaderThemePreset(
        id: 'theme_amoled',
        name: 'AMOLED Black',
        isBuiltIn: true,
        isDark: true,
        backgroundColor: 0xFF000000,
        textColor: 0xFFB8B3A8,
        linkColor: 0xFFD49B4B,
        createdAt: now,
        updatedAt: now,
      ),
    ];
  }
}
