import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../../core/database/database.dart';
import '../../../core/models/models.dart';
import '../../../core/services/home_widget_sync_service.dart';

enum BookshelfViewMode {
  grid('grid', 'Grid'),
  list('list', 'List');

  const BookshelfViewMode(this.id, this.label);
  final String id;
  final String label;

  static BookshelfViewMode fromId(String? id) =>
      BookshelfViewMode.values.firstWhere(
        (m) => m.id == id,
        orElse: () => BookshelfViewMode.grid,
      );
}

enum BookshelfStyle {
  wood('wood', 'Studio Shelf'),
  floating('floating', 'Floating Ledge'),
  clean('clean', 'Minimal Grid'),
  card('card', 'Editorial Cards');

  const BookshelfStyle(this.id, this.label);
  final String id;
  final String label;

  static BookshelfStyle fromId(String? id) => BookshelfStyle.values.firstWhere(
        (s) => s.id == id,
        orElse: () => BookshelfStyle.clean,
      );
}

/// Manages library state: books, shelves, tags, filters, sorting, bookshelf
/// layout styles, and batch multi-select operations.
class LibraryController extends ChangeNotifier {
  LibraryController(this._db);

  static const String viewModeKey = 'library_view_mode';
  static const String shelfStyleKey = 'library_shelf_style';
  static const String sortByKey = 'library_sort_by';
  static const String sortAscKey = 'library_sort_asc';

  final AppDatabase? _db;

  bool _isLoading = false;
  List<Book> _books = const [];
  Book? _continueReadingBook;
  List<Shelf> _shelves = const [];
  Map<String, int> _shelfBookCounts = const {};
  List<BookTag> _tags = const [];

  BookshelfViewMode _viewMode = BookshelfViewMode.grid;
  BookshelfStyle _shelfStyle = BookshelfStyle.clean;

  String _searchQuery = '';
  ReadingStatus? _statusFilter;
  String? _selectedShelfId;
  String? _selectedTagId;
  bool _favoritesOnly = false;
  BookSortBy _sortBy = BookSortBy.recent;
  bool _ascending = false;

  final Set<String> _selectedBookIds = <String>{};

  bool get isLoading => _isLoading;
  List<Book> get books => List.unmodifiable(_books);
  Book? get continueReadingBook => _continueReadingBook;
  List<Shelf> get shelves => List.unmodifiable(_shelves);
  Map<String, int> get shelfBookCounts => Map.unmodifiable(_shelfBookCounts);
  List<BookTag> get tags => List.unmodifiable(_tags);

  BookshelfViewMode get viewMode => _viewMode;
  BookshelfStyle get shelfStyle => _shelfStyle;

  String get searchQuery => _searchQuery;
  ReadingStatus? get statusFilter => _statusFilter;
  String? get selectedShelfId => _selectedShelfId;
  String? get selectedTagId => _selectedTagId;
  bool get favoritesOnly => _favoritesOnly;
  BookSortBy get sortBy => _sortBy;
  bool get ascending => _ascending;

  Set<String> get selectedBookIds => Set.unmodifiable(_selectedBookIds);
  bool get isSelectionMode => _selectedBookIds.isNotEmpty;

  bool get hasActiveFilters =>
      _searchQuery.trim().isNotEmpty ||
      _statusFilter != null ||
      _selectedShelfId != null ||
      _selectedTagId != null ||
      _favoritesOnly;

  Future<void> initialize() async {
    final db = _db;
    if (db == null) return;
    _isLoading = true;
    notifyListeners();

    final savedView = await db.settings.getString(viewModeKey);
    final savedStyle = await db.settings.getString(shelfStyleKey);
    final savedSort = await db.settings.getString(sortByKey);
    final savedAsc = await db.settings.getBool(sortAscKey);

    _viewMode = BookshelfViewMode.fromId(savedView);
    _shelfStyle = BookshelfStyle.fromId(savedStyle);
    if (savedSort != null) {
      _sortBy = BookSortBy.values.firstWhere(
        (s) => s.name == savedSort,
        orElse: () => BookSortBy.recent,
      );
    }
    if (savedAsc != null) _ascending = savedAsc;

    await refresh();
  }

  Future<void> refresh() async {
    final db = _db;
    if (db == null) return;

    _isLoading = true;
    notifyListeners();

    final results = await Future.wait([
      db.books.query(
        BookQueryFilter(
          searchQuery: _searchQuery,
          status: _statusFilter,
          shelfId: _selectedShelfId,
          tagId: _selectedTagId,
          favoritesOnly: _favoritesOnly,
          sortBy: _sortBy,
          ascending: _ascending,
        ),
      ),
      db.books.getMostRecentlyRead(),
      db.shelves.getAllShelves(),
      db.shelves.getShelfBookCounts(),
      db.shelves.getAllTags(),
    ]);

    _books = results[0] as List<Book>;
    _continueReadingBook = results[1] as Book?;
    _shelves = results[2] as List<Shelf>;
    _shelfBookCounts = results[3] as Map<String, int>;
    _tags = results[4] as List<BookTag>;

    // Drop any selection ids that no longer exist.
    final visibleIds = _books.map((b) => b.id).toSet();
    _selectedBookIds.removeWhere((id) => !visibleIds.contains(id));

    _isLoading = false;
    notifyListeners();

    // Keep Android/iOS home screen widgets fresh in the background.
    unawaited(HomeWidgetSyncService.syncFromDatabase(db));
  }

  Future<void> setViewMode(BookshelfViewMode mode) async {
    if (_viewMode == mode) return;
    _viewMode = mode;
    notifyListeners();
    await _db?.settings.setString(viewModeKey, mode.id);
  }

  Future<void> setShelfStyle(BookshelfStyle style) async {
    if (_shelfStyle == style) return;
    _shelfStyle = style;
    notifyListeners();
    await _db?.settings.setString(shelfStyleKey, style.id);
  }

  Future<void> setSort(BookSortBy sortBy, {bool? ascending}) async {
    _sortBy = sortBy;
    if (ascending != null) {
      _ascending = ascending;
    } else if (sortBy == BookSortBy.title || sortBy == BookSortBy.author) {
      _ascending = true;
    } else {
      _ascending = false;
    }
    notifyListeners();
    await _db?.settings.setString(sortByKey, _sortBy.name);
    await _db?.settings.setBool(sortAscKey, _ascending);
    await refresh();
  }

  Future<void> setSearchQuery(String query) async {
    if (_searchQuery == query) return;
    _searchQuery = query;
    await refresh();
  }

  Future<void> selectAllBooksFilter() async {
    _statusFilter = null;
    _selectedShelfId = null;
    _selectedTagId = null;
    _favoritesOnly = false;
    await refresh();
  }

  Future<void> setFavoritesOnly(bool value) async {
    _favoritesOnly = value;
    if (value) {
      _selectedShelfId = null;
      _selectedTagId = null;
      _statusFilter = null;
    }
    await refresh();
  }

  Future<void> setStatusFilter(ReadingStatus? status) async {
    _statusFilter = _statusFilter == status ? null : status;
    _favoritesOnly = false;
    await refresh();
  }

  Future<void> setShelfFilter(String? shelfId) async {
    _selectedShelfId = _selectedShelfId == shelfId ? null : shelfId;
    _favoritesOnly = false;
    await refresh();
  }

  Future<void> setTagFilter(String? tagId) async {
    _selectedTagId = _selectedTagId == tagId ? null : tagId;
    _favoritesOnly = false;
    await refresh();
  }

  // --- Shelves & Tags management ---

  Shelf? get selectedShelf {
    final id = _selectedShelfId;
    if (id == null) return null;
    for (final shelf in _shelves) {
      if (shelf.id == id) return shelf;
    }
    return null;
  }

  /// Returns true if another shelf already uses [name] (case-insensitive).
  bool shelfNameExists(String name, {String? excludeShelfId}) {
    final normalized = name.trim().toLowerCase();
    if (normalized.isEmpty) return false;
    return _shelves.any(
      (s) =>
          s.id != excludeShelfId &&
          s.name.trim().toLowerCase() == normalized,
    );
  }

  Future<Shelf?> createShelf(String name, {int? colorValue}) async {
    final db = _db;
    final trimmed = name.trim();
    if (db == null || trimmed.isEmpty) return null;
    if (shelfNameExists(trimmed) ||
        await db.shelves.findShelfByNameIgnoreCase(trimmed) != null) {
      return null;
    }
    final now = DateTime.now();
    final shelf = Shelf(
      id: 'shelf_${now.microsecondsSinceEpoch}',
      name: trimmed,
      colorValue: colorValue,
      sortOrder: _shelves.length,
      createdAt: now,
    );
    await db.shelves.upsertShelf(shelf);
    await refresh();
    return shelf;
  }

  Future<bool> renameShelf(Shelf shelf, String newName) async {
    final db = _db;
    final trimmed = newName.trim();
    if (db == null || trimmed.isEmpty) return false;
    if (shelfNameExists(trimmed, excludeShelfId: shelf.id)) return false;
    final existing = await db.shelves.findShelfByNameIgnoreCase(trimmed);
    if (existing != null && existing.id != shelf.id) return false;
    await db.shelves.upsertShelf(shelf.copyWith(name: trimmed));
    await refresh();
    return true;
  }

  Future<void> deleteShelf(String shelfId) async {
    final db = _db;
    if (db == null) return;
    if (_selectedShelfId == shelfId) _selectedShelfId = null;
    await db.shelves.deleteShelf(shelfId);
    await refresh();
  }

  /// Returns all non-hidden books in the library (ignoring active filters),
  /// used when picking books to add into a custom shelf.
  Future<List<Book>> fetchAllLibraryBooks() async {
    final db = _db;
    if (db == null) return const [];
    return db.books.query(
      const BookQueryFilter(sortBy: BookSortBy.title, ascending: true),
    );
  }

  /// Assigns [bookIds] to [shelfId] and refreshes shelf counts & visible list.
  Future<void> addBooksToShelf(String shelfId, Iterable<String> bookIds) async {
    final db = _db;
    if (db == null) return;
    for (final bookId in bookIds) {
      await db.shelves.addBookToShelf(bookId: bookId, shelfId: shelfId);
    }
    await refresh();
  }

  Future<BookTag?> createTag(String name, {int? colorValue}) async {
    final db = _db;
    final trimmed = name.trim();
    if (db == null || trimmed.isEmpty) return null;
    final tag = BookTag(
      id: 'tag_${DateTime.now().microsecondsSinceEpoch}',
      name: trimmed,
      colorValue: colorValue,
    );
    await db.shelves.upsertTag(tag);
    await refresh();
    return tag;
  }

  Future<void> deleteTag(String tagId) async {
    final db = _db;
    if (db == null) return;
    if (_selectedTagId == tagId) _selectedTagId = null;
    await db.shelves.deleteTag(tagId);
    await refresh();
  }

  // --- Single book actions ---

  Future<void> toggleFavorite(Book book) async {
    final db = _db;
    if (db == null) return;
    await db.books.setFavorite(book.id, isFavorite: !book.isFavorite);
    await refresh();
  }

  Future<void> updateBook(Book updated) async {
    final db = _db;
    if (db == null) return;
    await db.books.upsert(updated.copyWith(updatedAt: DateTime.now()));
    await refresh();
  }

  Future<void> deleteBook(Book book, {bool deleteFileOnDisk = false}) async {
    final db = _db;
    if (db == null) return;
    await db.books.delete(book.id);
    if (deleteFileOnDisk) {
      final f = File(book.filePath);
      if (await f.exists()) {
        try {
          await f.delete();
        } catch (_) {}
      }
    }
    await refresh();
  }

  // --- Batch multi-select operations ---

  void toggleBookSelection(String bookId) {
    if (_selectedBookIds.contains(bookId)) {
      _selectedBookIds.remove(bookId);
    } else {
      _selectedBookIds.add(bookId);
    }
    notifyListeners();
  }

  void selectAllVisible() {
    _selectedBookIds
      ..clear()
      ..addAll(_books.map((b) => b.id));
    notifyListeners();
  }

  void clearSelection() {
    if (_selectedBookIds.isEmpty) return;
    _selectedBookIds.clear();
    notifyListeners();
  }

  Future<void> batchAddToShelf(String shelfId) async {
    final db = _db;
    if (db == null || _selectedBookIds.isEmpty) return;
    for (final bookId in _selectedBookIds) {
      await db.shelves.addBookToShelf(bookId: bookId, shelfId: shelfId);
    }
    _selectedBookIds.clear();
    await refresh();
  }

  Future<void> batchRemoveFromShelf(String shelfId) async {
    final db = _db;
    if (db == null || _selectedBookIds.isEmpty) return;
    for (final bookId in _selectedBookIds) {
      await db.shelves.removeBookFromShelf(bookId: bookId, shelfId: shelfId);
    }
    _selectedBookIds.clear();
    await refresh();
  }

  Future<void> batchAddTag(String tagId) async {
    final db = _db;
    if (db == null || _selectedBookIds.isEmpty) return;
    for (final bookId in _selectedBookIds) {
      await db.shelves.addTagToBook(bookId: bookId, tagId: tagId);
    }
    _selectedBookIds.clear();
    await refresh();
  }

  Future<void> batchMarkStatus(ReadingStatus status) async {
    final db = _db;
    if (db == null || _selectedBookIds.isEmpty) return;
    await db.books.markStatusMany(_selectedBookIds.toList(), status);
    _selectedBookIds.clear();
    await refresh();
  }

  Future<void> setBookHidden(String bookId, {required bool isHidden}) async {
    final db = _db;
    if (db == null) return;
    await db.books.setHidden(bookId, isHidden: isHidden);
    _selectedBookIds.remove(bookId);
    await refresh();
  }

  Future<void> batchHideSelected() async {
    final db = _db;
    if (db == null || _selectedBookIds.isEmpty) return;
    await db.books.setHiddenMany(_selectedBookIds.toList(), isHidden: true);
    _selectedBookIds.clear();
    await refresh();
  }

  Future<void> batchDeleteSelected({bool deleteFilesOnDisk = false}) async {
    final db = _db;
    if (db == null || _selectedBookIds.isEmpty) return;
    final ids = _selectedBookIds.toList();
    if (deleteFilesOnDisk) {
      for (final b in _books.where((b) => _selectedBookIds.contains(b.id))) {
        final f = File(b.filePath);
        if (await f.exists()) {
          try {
            await f.delete();
          } catch (_) {}
        }
      }
    }
    await db.books.deleteMany(ids);
    _selectedBookIds.clear();
    await refresh();
  }
}
