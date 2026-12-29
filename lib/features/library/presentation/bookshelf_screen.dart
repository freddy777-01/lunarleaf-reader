import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/database/database.dart';
import '../../../core/models/models.dart';
import '../../../core/services/storage_permission_service.dart';
import '../../annotations/presentation/all_notes_screen.dart';
import '../../reader/presentation/reader_launcher.dart';
import '../data/book_import_service.dart';
import 'book_detail_screen.dart';
import 'library_controller.dart';
import 'widgets/architectural_bookshelf_sliver.dart';
import 'widgets/book_cover_widget.dart';

/// Main LunarLeaf Bookshelf screen with Studio Shelf, Floating Ledge, Minimal Grid,
/// Editorial Cards & Detailed List views, Continue Reading banner, Shelves/Tags
/// filters, Search/Sort, Batch actions, and File/Folder import.
class BookshelfScreen extends StatefulWidget {
  const BookshelfScreen({
    super.key,
    required this.controller,
    this.onNavigateToMyFiles,
  });

  final LibraryController controller;
  final VoidCallback? onNavigateToMyFiles;

  @override
  State<BookshelfScreen> createState() => _BookshelfScreenState();
}

class _BookshelfScreenState extends State<BookshelfScreen> {
  final TextEditingController _searchController = TextEditingController();
  bool _importing = false;

  LibraryController get _ctrl => widget.controller;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<BookImportService?> _createImporter() async {
    final db = AppDatabaseScope.maybeOf(context);
    if (db == null) return null;
    return BookImportService(
      database: db,
      coversDirectoryProvider: () async {
        final docs = await getApplicationDocumentsDirectory();
        return Directory(p.join(docs.path, 'covers'));
      },
    );
  }

  Future<void> _importFiles() async {
    final importer = await _createImporter();
    if (importer == null) return;

    // Use FileType.any on Android because Android's MIME map rejects or greys
    // out custom e-book extensions like .epub, .cbz, .fb2, .mobi, and .azw3.
    final result = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: Platform.isAndroid ? FileType.any : FileType.custom,
      allowedExtensions: Platform.isAndroid
          ? null
          : BookImportService.supportedExtensions.toList(),
    );
    if (result == null) return;

    final rawPaths = result.paths.whereType<String>().toList();
    if (rawPaths.isEmpty) return;

    setState(() => _importing = true);
    try {
      final docs = await getApplicationDocumentsDirectory();
      final booksDir = Directory(p.join(docs.path, 'books'));
      final persistentPaths = <String>[];
      for (final rawPath in rawPaths) {
        if (!BookImportService.isSupportedFilePath(rawPath)) {
          persistentPaths.add(rawPath);
          continue;
        }
        persistentPaths.add(
          await BookImportService.persistIfTemporaryCachePath(
            rawPath,
            booksDir,
          ),
        );
      }

      final batch = await importer.importFiles(persistentPaths);
      await _ctrl.refresh();
      if (!mounted) return;
      _showImportSummary(batch);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Import failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _scanFolder() async {
    final importer = await _createImporter();
    if (importer == null || !mounted) return;

    final granted = await StoragePermissionService.ensureFolderScanAccess(context);
    if (!granted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Storage access is required to scan folders for e-books. '
              'You can still use "Import Book Files" to pick files individually.',
            ),
          ),
        );
      }
      return;
    }

    final selectedDir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Select Folder to Scan for Books',
    );
    if (selectedDir == null) return;

    setState(() => _importing = true);
    try {
      final batch = await importer.scanDirectory(Directory(selectedDir));
      await _ctrl.refresh();
      if (!mounted) return;
      _showImportSummary(batch);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Folder scan failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  void _showImportSummary(ImportBatchResult batch) {
    final parts = <String>[
      if (batch.imported.isNotEmpty) '${batch.imported.length} imported',
      if (batch.duplicatePaths.isNotEmpty)
        '${batch.duplicatePaths.length} already in shelf',
      if (batch.failedPaths.isNotEmpty) '${batch.failedPaths.length} failed',
    ];
    final message =
        parts.isEmpty ? 'No supported books found.' : 'Import: ${parts.join(', ')}.';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showImportOptionsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.note_add_outlined),
              title: const Text('Import Book Files'),
              subtitle: const Text('EPUB, PDF, TXT, CBZ, CBR, FB2, MOBI, MD...'),
              onTap: () {
                Navigator.of(ctx).pop();
                _importFiles();
              },
            ),
            ListTile(
              leading: const Icon(Icons.create_new_folder_outlined),
              title: const Text('Scan Local Folder'),
              subtitle: const Text('Recursively import all books & skip duplicates'),
              onTap: () {
                Navigator.of(ctx).pop();
                _scanFolder();
              },
            ),
            if (widget.onNavigateToMyFiles != null)
              ListTile(
                leading: const Icon(Icons.folder_open_outlined),
                title: const Text('Browse My Files'),
                subtitle: const Text('Explore folders & pin book directories'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  widget.onNavigateToMyFiles!();
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showCreateShelfDialog({Shelf? existing}) async {
    final existingNames = _ctrl.shelves
        .where((s) => s.id != existing?.id)
        .map((s) => s.name)
        .toList();

    final result = await showDialog<_ShelfDialogResult>(
      context: context,
      builder: (_) => _ShelfNameDialog(
        existing: existing,
        existingNames: existingNames,
      ),
    );
    if (result == null || !mounted) return;

    try {
      if (result.delete && existing != null) {
        await _ctrl.deleteShelf(existing.id);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Deleted shelf "${existing.name}".')),
        );
        return;
      }

      final name = result.name?.trim() ?? '';
      if (name.isEmpty) return;

      if (existing == null) {
        final created = await _ctrl.createShelf(name);
        if (!mounted) return;
        if (created == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('A shelf named "$name" already exists.')),
          );
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Created shelf "${created.name}".'),
            action: SnackBarAction(
              label: 'Add Books',
              onPressed: () => _showAddBooksToShelfSheet(created),
            ),
          ),
        );
      } else {
        final renamed = await _ctrl.renameShelf(existing, name);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              renamed
                  ? 'Renamed shelf to "$name".'
                  : 'A shelf named "$name" already exists.',
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update shelf: $e')),
      );
    }
  }

  Future<void> _showAddBooksToShelfSheet(Shelf shelf) async {
    final allBooks = await _ctrl.fetchAllLibraryBooks();
    if (!mounted) return;

    if (allBooks.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Import books first before adding them to a shelf.'),
        ),
      );
      return;
    }

    final db = AppDatabaseScope.maybeOf(context);
    final alreadyInShelf = <String>{};
    if (db != null) {
      for (final book in allBooks) {
        final bookShelves = await db.shelves.getShelvesForBook(book.id);
        if (bookShelves.any((s) => s.id == shelf.id)) {
          alreadyInShelf.add(book.id);
        }
      }
    }
    if (!mounted) return;

    final selected = Set<String>.from(alreadyInShelf);
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSheetState) {
          final theme = Theme.of(context);
          final allSelected =
              allBooks.isNotEmpty && selected.length == allBooks.length;
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.72,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Books in "${shelf.name}"',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '${selected.length} of ${allBooks.length} selected',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton.icon(
                          key: const ValueKey('shelf_books_select_all_button'),
                          onPressed: () => setSheetState(() {
                            if (allSelected) {
                              selected.clear();
                            } else {
                              selected
                                ..clear()
                                ..addAll(allBooks.map((b) => b.id));
                            }
                          }),
                          icon: Icon(
                            allSelected
                                ? Icons.deselect_rounded
                                : Icons.select_all_rounded,
                            size: 18,
                          ),
                          label: Text(allSelected ? 'Clear' : 'Select All'),
                        ),
                        const SizedBox(width: 4),
                        FilledButton(
                          key: const ValueKey('save_shelf_books_button'),
                          onPressed: () => Navigator.of(ctx).pop(true),
                          child: const Text('Done'),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: allBooks.length,
                      itemBuilder: (_, index) {
                        final book = allBooks[index];
                        final checked = selected.contains(book.id);
                        return CheckboxListTile(
                          value: checked,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 4,
                          ),
                          secondary: BookCoverWidget(
                            book: book,
                            width: 38,
                            height: 54,
                            borderRadius: 6,
                            showFormatBadge: false,
                            elevationShadow: false,
                          ),
                          title: Text(
                            book.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: book.author.isNotEmpty
                              ? Text(
                                  book.author,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                )
                              : null,
                          onChanged: (v) => setSheetState(() {
                            if (v == true) {
                              selected.add(book.id);
                            } else {
                              selected.remove(book.id);
                            }
                          }),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (confirmed != true || !mounted) return;

    final toAdd = selected.difference(alreadyInShelf);
    final toRemove = alreadyInShelf.difference(selected);
    if (toAdd.isNotEmpty) {
      await _ctrl.addBooksToShelf(shelf.id, toAdd);
    }
    if (toRemove.isNotEmpty && db != null) {
      for (final bookId in toRemove) {
        await db.shelves.removeBookFromShelf(bookId: bookId, shelfId: shelf.id);
      }
      await _ctrl.refresh();
    }
  }

  Future<void> _showSortSheet() async {
    const sortLabels = {
      BookSortBy.recent: 'Recently Read',
      BookSortBy.addedDate: 'Date Added',
      BookSortBy.title: 'Title (A–Z)',
      BookSortBy.author: 'Author',
      BookSortBy.progress: 'Reading Progress',
      BookSortBy.fileSize: 'File Size',
    };

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Sort Books',
                    style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _ctrl.setSort(_ctrl.sortBy, ascending: !_ctrl.ascending);
                    },
                    icon: Icon(
                      _ctrl.ascending
                          ? Icons.arrow_upward_rounded
                          : Icons.arrow_downward_rounded,
                      size: 16,
                    ),
                    label: Text(_ctrl.ascending ? 'Ascending' : 'Descending'),
                  ),
                ],
              ),
            ),
            for (final entry in sortLabels.entries)
              ListTile(
                title: Text(entry.value),
                trailing: _ctrl.sortBy == entry.key
                    ? Icon(
                        Icons.check,
                        color: Theme.of(ctx).colorScheme.primary,
                      )
                    : null,
                onTap: () {
                  Navigator.of(ctx).pop();
                  _ctrl.setSort(entry.key);
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showLayoutStyleSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Bookshelf Layout',
                style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<BookshelfViewMode>(
                segments: const [
                  ButtonSegment(
                    value: BookshelfViewMode.grid,
                    icon: Icon(Icons.grid_view_rounded),
                    label: Text('Bookshelf Grid'),
                  ),
                  ButtonSegment(
                    value: BookshelfViewMode.list,
                    icon: Icon(Icons.view_list_rounded),
                    label: Text('Detailed List'),
                  ),
                ],
                selected: {_ctrl.viewMode},
                onSelectionChanged: (set) {
                  _ctrl.setViewMode(set.first);
                  Navigator.of(ctx).pop();
                },
              ),
              const SizedBox(height: 16),
              Text(
                'Shelf Style',
                style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final style in BookshelfStyle.values)
                    ChoiceChip(
                      key: ValueKey('shelf_style_${style.id}'),
                      avatar: Icon(
                        switch (style) {
                          BookshelfStyle.wood => Icons.shelves,
                          BookshelfStyle.floating => Icons.horizontal_rule_rounded,
                          BookshelfStyle.clean => Icons.grid_view_rounded,
                          BookshelfStyle.card => Icons.dashboard_outlined,
                        },
                        size: 16,
                      ),
                      label: Text(style.label),
                      selected: _ctrl.shelfStyle == style,
                      onSelected: (_) {
                        _ctrl.setViewMode(BookshelfViewMode.grid);
                        _ctrl.setShelfStyle(style);
                        Navigator.of(ctx).pop();
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openBookDetails(Book book) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => BookDetailScreen(book: book, controller: _ctrl),
      ),
    );
    await _ctrl.refresh();
  }

  Future<void> _showBatchShelfPicker() async {
    if (_ctrl.shelves.isEmpty) {
      await _showCreateShelfDialog();
      if (_ctrl.shelves.isEmpty || !mounted) return;
    }
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text(
                'Add Selected Books to Shelf',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            for (final shelf in _ctrl.shelves)
              ListTile(
                leading: const Icon(Icons.shelves),
                title: Text(shelf.name),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _ctrl.batchAddToShelf(shelf.id);
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmBatchDelete() async {
    final activeShelf = _ctrl.selectedShelf;
    var removeFromLibrary = activeShelf == null;
    var deleteOnDisk = false;
    final count = _ctrl.selectedBookIds.length;
    final noun = count == 1 ? 'Book' : 'Books';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final scheme = Theme.of(context).colorScheme;
          return AlertDialog(
            title: Text(
              activeShelf != null
                  ? 'Remove $count $noun?'
                  : 'Remove $count $noun from Library?',
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (activeShelf != null) ...[
                  RadioGroup<bool>(
                    groupValue: removeFromLibrary,
                    onChanged: (v) {
                      if (v == null) return;
                      setDialogState(() {
                        removeFromLibrary = v;
                        if (!removeFromLibrary) deleteOnDisk = false;
                      });
                    },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        RadioListTile<bool>(
                          key: const ValueKey('batch_remove_shelf_only_option'),
                          value: false,
                          contentPadding: EdgeInsets.zero,
                          title: Text('Remove from "${activeShelf.name}" only'),
                          subtitle: const Text('Books stay safely in All Books'),
                        ),
                        RadioListTile<bool>(
                          key: const ValueKey('batch_remove_library_option'),
                          value: true,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Delete from entire Library'),
                          subtitle: const Text(
                            'Removes from All Books and every shelf',
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else
                  Text(
                    'Remove the selected $noun from your LunarLeaf library?',
                  ),
                if (removeFromLibrary)
                  CheckboxListTile(
                    value: deleteOnDisk,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text('Also delete files from storage'),
                    onChanged: (v) =>
                        setDialogState(() => deleteOnDisk = v ?? false),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                key: const ValueKey('batch_remove_confirm_button'),
                style: removeFromLibrary
                    ? FilledButton.styleFrom(
                        backgroundColor: scheme.error,
                        foregroundColor: scheme.onError,
                      )
                    : null,
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(
                  removeFromLibrary ? 'Delete from Library' : 'Remove from Shelf',
                ),
              ),
            ],
          );
        },
      ),
    );
    if (confirmed != true) return;

    if (!removeFromLibrary && activeShelf != null) {
      await _ctrl.batchRemoveFromShelf(activeShelf.id);
    } else {
      await _ctrl.batchDeleteSelected(deleteFilesOnDisk: deleteOnDisk);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _ctrl,
      builder: (context, _) {
        final books = _ctrl.books;
        final continueBook = _ctrl.continueReadingBook;

        return Scaffold(
          body: Column(
            children: [
              if (_importing) const LinearProgressIndicator(minHeight: 3),

              // Contextual batch action bar when multi-select is active
              if (_ctrl.isSelectionMode)
                _BatchActionBar(
                  selectedCount: _ctrl.selectedBookIds.length,
                  activeShelfName: _ctrl.selectedShelf?.name,
                  onSelectAll: _ctrl.selectAllVisible,
                  onClear: _ctrl.clearSelection,
                  onAddToShelf: _showBatchShelfPicker,
                  onMarkFinished: () =>
                      _ctrl.batchMarkStatus(ReadingStatus.finished),
                  onMarkUnread: () =>
                      _ctrl.batchMarkStatus(ReadingStatus.unread),
                  onDelete: _confirmBatchDelete,
                )
              else
                _SearchAndToolsBar(
                  searchController: _searchController,
                  viewMode: _ctrl.viewMode,
                  onSearchChanged: _ctrl.setSearchQuery,
                  onClearSearch: () {
                    _searchController.clear();
                    _ctrl.setSearchQuery('');
                  },
                  onSortTap: _showSortSheet,
                  onLayoutTap: _showLayoutStyleSheet,
                  onNotesTap: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(builder: (_) => const AllNotesScreen()),
                  ),
                ),

              // Filter, Shelf & Tag chip ribbon
              _FilterChipRibbon(
                controller: _ctrl,
                onCreateShelf: () => _showCreateShelfDialog(),
                onLongPressShelf: (shelf) =>
                    _showCreateShelfDialog(existing: shelf),
              ),

              Expanded(
                child: RefreshIndicator(
                  onRefresh: _ctrl.refresh,
                  child: books.isEmpty && !_ctrl.isLoading
                      ? _EmptyShelfState(
                          hasActiveFilters: _ctrl.hasActiveFilters,
                          selectedShelf: _ctrl.searchQuery.trim().isEmpty
                              ? _ctrl.selectedShelf
                              : null,
                          onAddBooksToShelf: _ctrl.selectedShelf != null
                              ? () => _showAddBooksToShelfSheet(
                                    _ctrl.selectedShelf!,
                                  )
                              : null,
                          onClearFilters: () {
                            _searchController.clear();
                            _ctrl.setSearchQuery('');
                            _ctrl.selectAllBooksFilter();
                          },
                          onImportFiles: _importFiles,
                          onScanFolder: _scanFolder,
                        )
                      : CustomScrollView(
                          slivers: [
                            if (continueBook != null &&
                                !_ctrl.hasActiveFilters &&
                                !_ctrl.isSelectionMode)
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    8,
                                    16,
                                    12,
                                  ),
                                  child: _ContinueReadingBanner(
                                    book: continueBook,
                                    onTap: () => _openBookDetails(continueBook),
                                    onResume: () async {
                                      await ReaderLauncher.openBook(
                                        context,
                                        continueBook,
                                      );
                                      await _ctrl.refresh();
                                    },
                                  ),
                                ),
                              ),

                            if (_ctrl.viewMode == BookshelfViewMode.list)
                              SliverPadding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  4,
                                  16,
                                  96,
                                ),
                                sliver: SliverList.separated(
                                  itemCount: books.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(height: 10),
                                  itemBuilder: (context, index) {
                                    final book = books[index];
                                    return _BookListTile(
                                      book: book,
                                      selected: _ctrl.selectedBookIds
                                          .contains(book.id),
                                      selectionMode: _ctrl.isSelectionMode,
                                      onTap: () => _ctrl.isSelectionMode
                                          ? _ctrl.toggleBookSelection(book.id)
                                          : _openBookDetails(book),
                                      onLongPress: () =>
                                          _ctrl.toggleBookSelection(book.id),
                                      onFavoriteTap: () =>
                                          _ctrl.toggleFavorite(book),
                                    );
                                  },
                                ),
                              )
                            else if (_ctrl.shelfStyle == BookshelfStyle.wood ||
                                _ctrl.shelfStyle == BookshelfStyle.floating)
                              ArchitecturalBookshelfSliver(
                                books: books,
                                materialStyle:
                                    _ctrl.shelfStyle == BookshelfStyle.floating
                                        ? ShelfMaterialStyle.floatingGlow
                                        : ShelfMaterialStyle.studioTimber,
                                selectedIds: _ctrl.selectedBookIds,
                                selectionMode: _ctrl.isSelectionMode,
                                onTap: (book) => _ctrl.isSelectionMode
                                    ? _ctrl.toggleBookSelection(book.id)
                                    : _openBookDetails(book),
                                onLongPress: (book) =>
                                    _ctrl.toggleBookSelection(book.id),
                              )
                            else
                              SliverPadding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  6,
                                  16,
                                  96,
                                ),
                                sliver: SliverGrid.builder(
                                  itemCount: books.length,
                                  gridDelegate:
                                      SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 3,
                                    mainAxisSpacing: 14,
                                    crossAxisSpacing: 12,
                                    childAspectRatio:
                                        _ctrl.shelfStyle == BookshelfStyle.card
                                            ? 0.54
                                            : 0.58,
                                  ),
                                  itemBuilder: (context, index) {
                                    final book = books[index];
                                    return _BookGridItem(
                                      book: book,
                                      cardStyle: _ctrl.shelfStyle ==
                                          BookshelfStyle.card,
                                      selected: _ctrl.selectedBookIds
                                          .contains(book.id),
                                      selectionMode: _ctrl.isSelectionMode,
                                      onTap: () => _ctrl.isSelectionMode
                                          ? _ctrl.toggleBookSelection(book.id)
                                          : _openBookDetails(book),
                                      onLongPress: () =>
                                          _ctrl.toggleBookSelection(book.id),
                                    );
                                  },
                                ),
                              ),
                          ],
                        ),
                ),
              ),
            ],
          ),
          floatingActionButton: _ctrl.isSelectionMode
              ? null
              : FloatingActionButton.extended(
                  key: const ValueKey('import_books_fab'),
                  onPressed: _showImportOptionsSheet,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Import'),
                ),
        );
      },
    );
  }
}

class _SearchAndToolsBar extends StatelessWidget {
  const _SearchAndToolsBar({
    required this.searchController,
    required this.viewMode,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.onSortTap,
    required this.onLayoutTap,
    required this.onNotesTap,
  });

  final TextEditingController searchController;
  final BookshelfViewMode viewMode;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final VoidCallback onSortTap;
  final VoidCallback onLayoutTap;
  final VoidCallback onNotesTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 12, 4),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('library_search_field'),
              controller: searchController,
              onChanged: onSearchChanged,
              decoration: InputDecoration(
                hintText: 'Search title, author, series...',
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: onClearSearch,
                      )
                    : null,
                isDense: true,
                filled: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            key: const ValueKey('open_all_notes_button'),
            tooltip: 'All Notes & Highlights',
            onPressed: onNotesTap,
            icon: const Icon(Icons.bookmarks_outlined),
          ),
          IconButton(
            key: const ValueKey('library_sort_button'),
            tooltip: 'Sort books',
            onPressed: onSortTap,
            icon: const Icon(Icons.sort_rounded),
          ),
          IconButton(
            key: const ValueKey('library_layout_button'),
            tooltip: 'Bookshelf layout & style',
            onPressed: onLayoutTap,
            icon: Icon(
              viewMode == BookshelfViewMode.grid
                  ? Icons.view_list_outlined
                  : Icons.grid_view_outlined,
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterChipRibbon extends StatelessWidget {
  const _FilterChipRibbon({
    required this.controller,
    required this.onCreateShelf,
    required this.onLongPressShelf,
  });

  final LibraryController controller;
  final VoidCallback onCreateShelf;
  final ValueChanged<Shelf> onLongPressShelf;

  @override
  Widget build(BuildContext context) {
    final isAllSelected = !controller.favoritesOnly &&
        controller.statusFilter == null &&
        controller.selectedShelfId == null &&
        controller.selectedTagId == null;

    return SizedBox(
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilterChip(
              label: const Text('All'),
              selected: isAllSelected,
              onSelected: (_) => controller.selectAllBooksFilter(),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilterChip(
              avatar: const Icon(Icons.favorite, size: 15),
              label: const Text('Favorites'),
              selected: controller.favoritesOnly,
              onSelected: (v) => controller.setFavoritesOnly(v),
            ),
          ),
          for (final status in ReadingStatus.values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                label: Text(_statusLabel(status)),
                selected: controller.statusFilter == status,
                onSelected: (_) => controller.setStatusFilter(status),
              ),
            ),
          for (final shelf in controller.shelves)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: GestureDetector(
                onLongPress: () => onLongPressShelf(shelf),
                child: FilterChip(
                  avatar: const Icon(Icons.shelves, size: 15),
                  label: Text(
                    '${shelf.name} (${controller.shelfBookCounts[shelf.id] ?? 0})',
                  ),
                  selected: controller.selectedShelfId == shelf.id,
                  onSelected: (_) => controller.setShelfFilter(shelf.id),
                ),
              ),
            ),
          for (final tag in controller.tags)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                label: Text('#${tag.name}'),
                selected: controller.selectedTagId == tag.id,
                onSelected: (_) => controller.setTagFilter(tag.id),
              ),
            ),
          ActionChip(
            key: const ValueKey('add_shelf_chip'),
            avatar: const Icon(Icons.add, size: 16),
            label: const Text('Shelf'),
            onPressed: onCreateShelf,
          ),
        ],
      ),
    );
  }

  static String _statusLabel(ReadingStatus status) => switch (status) {
        ReadingStatus.reading => 'Reading',
        ReadingStatus.unread => 'Unread',
        ReadingStatus.finished => 'Finished',
      };
}

class _ContinueReadingBanner extends StatelessWidget {
  const _ContinueReadingBanner({
    required this.book,
    required this.onTap,
    required this.onResume,
  });

  final Book book;
  final VoidCallback onTap;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final percent = (book.progress * 100).round();

    return Card(
      key: const ValueKey('continue_reading_banner'),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              BookCoverWidget(
                book: book,
                width: 60,
                height: 86,
                borderRadius: 8,
                showFormatBadge: false,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'CONTINUE READING',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.7,
                          ),
                        ),
                        if (book.lastReadAt != null) ...[
                          const SizedBox(width: 8),
                          Text(
                            '· ${_formatRelativeTime(book.lastReadAt!)}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      book.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      book.currentChapterTitle?.isNotEmpty == true
                          ? '${book.currentChapterTitle} · $percent%'
                          : '${book.author.isEmpty ? book.fileFormat.name.toUpperCase() : book.author} · $percent%',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: book.progress.clamp(0.0, 1.0),
                        minHeight: 6,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              FilledButton.tonal(
                onPressed: onResume,
                child: const Text('Resume'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _formatRelativeTime(DateTime dateTime) {
    final diff = DateTime.now().difference(dateTime);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    if (diff.inDays < 1) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${dateTime.month}/${dateTime.day}';
  }
}

class _BookGridItem extends StatelessWidget {
  const _BookGridItem({
    required this.book,
    required this.cardStyle,
    required this.selected,
    required this.selectionMode,
    required this.onTap,
    required this.onLongPress,
  });

  final Book book;
  final bool cardStyle;
  final bool selected;
  final bool selectionMode;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final percent = (book.progress * 100).round();

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              BookCoverWidget(
                book: book,
                showProgressBar: true,
              ),
              if (selectionMode)
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      color: selected
                          ? theme.colorScheme.primary.withValues(alpha: 0.25)
                          : Colors.black.withValues(alpha: 0.12),
                      border: selected
                          ? Border.all(
                              color: theme.colorScheme.primary,
                              width: 2.5,
                            )
                          : null,
                    ),
                    alignment: Alignment.bottomRight,
                    padding: const EdgeInsets.all(6),
                    child: Icon(
                      selected
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      color: selected ? theme.colorScheme.primary : Colors.white,
                      size: 20,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          book.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w600,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          book.progress > 0
              ? '$percent% · ${book.author.isEmpty ? book.fileFormat.name.toUpperCase() : book.author}'
              : (book.author.isEmpty
                  ? book.fileFormat.name.toUpperCase()
                  : book.author),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );

    if (cardStyle) {
      return Card(
        margin: EdgeInsets.zero,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(16),
          child: Padding(padding: const EdgeInsets.all(8), child: content),
        ),
      );
    }

    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(10),
      child: content,
    );
  }
}

class _BookListTile extends StatelessWidget {
  const _BookListTile({
    required this.book,
    required this.selected,
    required this.selectionMode,
    required this.onTap,
    required this.onLongPress,
    required this.onFavoriteTap,
  });

  final Book book;
  final bool selected;
  final bool selectionMode;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onFavoriteTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final percent = (book.progress * 100).round();

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected
              ? theme.colorScheme.primary
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.45),
          width: selected ? 2 : 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              if (selectionMode) ...[
                Icon(
                  selected
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                  color: selected
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
              ],
              BookCoverWidget(
                book: book,
                width: 52,
                height: 74,
                borderRadius: 7,
                showFormatBadge: false,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      book.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      book.author.isEmpty ? 'Unknown Author' : book.author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: book.progress.clamp(0.0, 1.0),
                              minHeight: 5,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '$percent% · ${book.fileFormat.name.toUpperCase()}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (!selectionMode)
                IconButton(
                  onPressed: onFavoriteTap,
                  icon: Icon(
                    book.isFavorite ? Icons.favorite : Icons.favorite_border,
                    size: 20,
                    color: book.isFavorite ? const Color(0xFFF43F5E) : null,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BatchActionBar extends StatelessWidget {
  const _BatchActionBar({
    required this.selectedCount,
    this.activeShelfName,
    required this.onSelectAll,
    required this.onClear,
    required this.onAddToShelf,
    required this.onMarkFinished,
    required this.onMarkUnread,
    required this.onDelete,
  });

  final int selectedCount;
  final String? activeShelfName;
  final VoidCallback onSelectAll;
  final VoidCallback onClear;
  final VoidCallback onAddToShelf;
  final VoidCallback onMarkFinished;
  final VoidCallback onMarkUnread;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          children: [
            IconButton(
              tooltip: 'Cancel selection',
              onPressed: onClear,
              icon: const Icon(Icons.close),
            ),
            Text(
              '$selectedCount selected',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const Spacer(),
            IconButton(
              tooltip: 'Select all',
              onPressed: onSelectAll,
              icon: const Icon(Icons.select_all),
            ),
            IconButton(
              tooltip: 'Add to shelf',
              onPressed: onAddToShelf,
              icon: const Icon(Icons.shelves),
            ),
            PopupMenuButton<String>(
              tooltip: 'Mark reading status',
              icon: const Icon(Icons.done_all),
              onSelected: (value) {
                if (value == 'finished') onMarkFinished();
                if (value == 'unread') onMarkUnread();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'finished', child: Text('Mark Finished')),
                PopupMenuItem(value: 'unread', child: Text('Mark Unread')),
              ],
            ),
            IconButton(
              key: const ValueKey('batch_delete_button'),
              tooltip: activeShelfName != null
                  ? 'Remove from "$activeShelfName"'
                  : 'Remove selected',
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyShelfState extends StatelessWidget {
  const _EmptyShelfState({
    required this.hasActiveFilters,
    required this.onClearFilters,
    required this.onImportFiles,
    required this.onScanFolder,
    this.selectedShelf,
    this.onAddBooksToShelf,
  });

  final bool hasActiveFilters;
  final Shelf? selectedShelf;
  final VoidCallback? onAddBooksToShelf;
  final VoidCallback onClearFilters;
  final VoidCallback onImportFiles;
  final VoidCallback onScanFolder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shelf = selectedShelf;
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 64),
      children: [
        Icon(
          shelf != null
              ? Icons.shelves
              : (hasActiveFilters
                  ? Icons.search_off_rounded
                  : Icons.auto_stories_outlined),
          size: 56,
          color: theme.colorScheme.primary.withValues(alpha: 0.7),
        ),
        const SizedBox(height: 16),
        Text(
          shelf != null
              ? '"${shelf.name}" shelf is empty'
              : (hasActiveFilters
                  ? 'No matching books'
                  : 'Your bookshelf is empty'),
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          shelf != null
              ? 'Add books from your library to this shelf, or long-press the shelf chip anytime to rename or delete it.'
              : (hasActiveFilters
                  ? 'Try clearing your search or filter selection.'
                  : 'Import EPUB, PDF, TXT, CBZ, FB2, or scan a local folder of e-books to build your LunarLeaf library.'),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 24),
        if (shelf != null && onAddBooksToShelf != null)
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              FilledButton.icon(
                key: const ValueKey('empty_shelf_add_books_button'),
                onPressed: onAddBooksToShelf,
                icon: const Icon(Icons.library_add_outlined),
                label: const Text('Add Books'),
              ),
              OutlinedButton(
                onPressed: onClearFilters,
                child: const Text('All Books'),
              ),
            ],
          )
        else if (hasActiveFilters)
          Center(
            child: FilledButton.tonal(
              onPressed: onClearFilters,
              child: const Text('Clear Filters'),
            ),
          )
        else
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              FilledButton.icon(
                onPressed: onImportFiles,
                icon: const Icon(Icons.note_add_outlined),
                label: const Text('Import Files'),
              ),
              OutlinedButton.icon(
                onPressed: onScanFolder,
                icon: const Icon(Icons.folder_copy_outlined),
                label: const Text('Scan Folder'),
              ),
            ],
          ),
      ],
    );
  }
}

class _ShelfDialogResult {
  const _ShelfDialogResult({this.name, this.delete = false});

  final String? name;
  final bool delete;
}

class _ShelfNameDialog extends StatefulWidget {
  const _ShelfNameDialog({
    this.existing,
    this.existingNames = const [],
  });

  final Shelf? existing;
  final List<String> existingNames;

  @override
  State<_ShelfNameDialog> createState() => _ShelfNameDialogState();
}

class _ShelfNameDialogState extends State<_ShelfNameDialog> {
  late final TextEditingController _ctrl;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.existing?.name ?? '');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _ctrl.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _errorText = 'Please enter a shelf name');
      return;
    }
    final duplicate = widget.existingNames.any(
      (n) => n.trim().toLowerCase() == trimmed.toLowerCase(),
    );
    if (duplicate) {
      setState(() => _errorText = 'A shelf named "$trimmed" already exists');
      return;
    }
    Navigator.of(context).pop(_ShelfDialogResult(name: trimmed));
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(existing == null ? 'New Shelf' : 'Rename Shelf'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            existing == null
                ? 'Group books into custom collections. Long-press any shelf chip later to rename or delete it.'
                : 'Books currently on this shelf will stay assigned after renaming.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('shelf_name_input'),
            controller: _ctrl,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) {
              if (_errorText != null) setState(() => _errorText = null);
            },
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              hintText: 'e.g. Sci-Fi, Study, Manga',
              errorText: _errorText,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        if (existing != null)
          TextButton(
            onPressed: () => Navigator.of(context).pop(
              const _ShelfDialogResult(delete: true),
            ),
            child: Text(
              'Delete',
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('confirm_shelf_button'),
          onPressed: _submit,
          child: Text(existing == null ? 'Create' : 'Save'),
        ),
      ],
    );
  }
}
