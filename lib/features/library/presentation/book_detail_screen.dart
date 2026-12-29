import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/database/database.dart';
import '../../../core/models/models.dart';
import '../../../core/utils/html_text_formatter.dart';
import '../../reader/presentation/reader_launcher.dart';
import '../data/book_import_service.dart';
import 'library_controller.dart';
import 'widgets/book_cover_widget.dart';

/// Displays full book metadata, cover customization, shelf/tag assignments,
/// rating, reading status, and an inline metadata editor.
class BookDetailScreen extends StatefulWidget {
  const BookDetailScreen({
    super.key,
    required this.book,
    required this.controller,
  });

  final Book book;
  final LibraryController controller;

  @override
  State<BookDetailScreen> createState() => _BookDetailScreenState();
}

class _BookDetailScreenState extends State<BookDetailScreen> {
  late Book _book;
  List<Shelf> _assignedShelves = const [];
  List<BookTag> _assignedTags = const [];
  List<ReadingSession> _sessions = const [];

  @override
  void initState() {
    super.initState();
    _book = widget.book;
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadRelations());
  }

  Future<void> _loadRelations() async {
    final db = AppDatabaseScope.maybeOf(context);
    if (db == null) return;
    final freshBook = await db.books.findById(_book.id);
    final shelves = await db.shelves.getShelvesForBook(_book.id);
    final tags = await db.shelves.getTagsForBook(_book.id);
    final sessions = await db.stats.getSessionsForBook(_book.id);
    if (!mounted) return;
    setState(() {
      if (freshBook != null) _book = freshBook;
      _assignedShelves = shelves;
      _assignedTags = tags;
      _sessions = sessions;
    });
  }

  Future<void> _saveBook(Book updated) async {
    await widget.controller.updateBook(updated);
    if (!mounted) return;
    setState(() => _book = updated);
  }

  Future<void> _pickCustomCover() async {
    final db = AppDatabaseScope.maybeOf(context);
    if (db == null) return;

    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      allowMultiple: false,
    );
    final path = result?.files.single.path;
    if (path == null) return;

    final importer = BookImportService(
      database: db,
      coversDirectoryProvider: () async {
        final docs = await getApplicationDocumentsDirectory();
        return Directory(p.join(docs.path, 'covers'));
      },
    );
    final savedPath = await importer.saveCustomCover(
      bookId: _book.id,
      sourceImagePath: path,
    );
    await _saveBook(_book.copyWith(coverPath: savedPath));
  }

  Future<void> _showMetadataEditor() async {
    final updated = await showModalBottomSheet<Book>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _MetadataEditorSheet(book: _book),
    );
    if (updated != null && mounted) {
      await _saveBook(updated);
    }
  }

  Future<void> _toggleShelfMembership(Shelf shelf) async {
    final db = AppDatabaseScope.maybeOf(context);
    if (db == null) return;
    final assigned = _assignedShelves.any((s) => s.id == shelf.id);
    if (assigned) {
      await db.shelves.removeBookFromShelf(bookId: _book.id, shelfId: shelf.id);
    } else {
      await db.shelves.addBookToShelf(bookId: _book.id, shelfId: shelf.id);
    }
    await widget.controller.refresh();
    await _loadRelations();
  }

  Future<void> _toggleTagMembership(BookTag tag) async {
    final db = AppDatabaseScope.maybeOf(context);
    if (db == null) return;
    final assigned = _assignedTags.any((t) => t.id == tag.id);
    if (assigned) {
      await db.shelves.removeTagFromBook(bookId: _book.id, tagId: tag.id);
    } else {
      await db.shelves.addTagToBook(bookId: _book.id, tagId: tag.id);
    }
    await widget.controller.refresh();
    await _loadRelations();
  }

  Future<void> _promptNewTag() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _NewTagDialog(),
    );
    final trimmed = name?.trim() ?? '';
    if (trimmed.isNotEmpty && mounted) {
      final created = await widget.controller.createTag(trimmed);
      if (created != null && mounted) {
        await _toggleTagMembership(created);
      }
    }
  }

  Future<void> _confirmDelete() async {
    var deleteOnDisk = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Remove Book?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Remove "${_book.title}" from your LunarLeaf library?'),
              const SizedBox(height: 12),
              CheckboxListTile(
                value: deleteOnDisk,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Also delete file from device storage'),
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
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Remove'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) {
      await widget.controller.deleteBook(
        _book,
        deleteFileOnDisk: deleteOnDisk,
      );
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final allShelves = widget.controller.shelves;
    final allTags = widget.controller.tags;
    final percent = (_book.progress * 100).round();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Book Details'),
        actions: [
          IconButton(
            tooltip: _book.isFavorite ? 'Remove favorite' : 'Mark favorite',
            onPressed: () async {
              await widget.controller.toggleFavorite(_book);
              if (!mounted) return;
              setState(
                () => _book = _book.copyWith(isFavorite: !_book.isFavorite),
              );
            },
            icon: Icon(
              _book.isFavorite ? Icons.favorite : Icons.favorite_border,
              color: _book.isFavorite ? const Color(0xFFF43F5E) : null,
            ),
          ),
          IconButton(
            key: const ValueKey('hide_book_private_shelf_button'),
            tooltip: _book.isHidden
                ? 'Restore to main Shelf'
                : 'Hide in Private Shelf',
            onPressed: () async {
              final nextHidden = !_book.isHidden;
              final messenger = ScaffoldMessenger.of(context);
              final navigator = Navigator.of(context);
              await widget.controller.setBookHidden(
                _book.id,
                isHidden: nextHidden,
              );
              if (!mounted) return;
              if (nextHidden) {
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(
                      'Moved "${_book.title}" to Private Shelf Vault.',
                    ),
                  ),
                );
                navigator.pop();
              } else {
                setState(() => _book = _book.copyWith(isHidden: false));
              }
            },
            icon: Icon(
              _book.isHidden
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
            ),
          ),
          IconButton(
            key: const ValueKey('open_metadata_editor_button'),
            tooltip: 'Edit metadata',
            onPressed: _showMetadataEditor,
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            tooltip: 'Remove book',
            onPressed: _confirmDelete,
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          // Top hero card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Column(
                    children: [
                      BookCoverWidget(
                        book: _book,
                        width: 112,
                        height: 162,
                        showProgressBar: true,
                      ),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: _pickCustomCover,
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const Icon(Icons.image_outlined, size: 16),
                        label: const Text('Cover'),
                      ),
                    ],
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _book.title,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _book.author.isEmpty ? 'Unknown Author' : _book.author,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (_book.series != null && _book.series!.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            _book.seriesIndex != null
                                ? '${_book.series} #${_book.seriesIndex!.toStringAsFixed(_book.seriesIndex! % 1 == 0 ? 0 : 1)}'
                                : _book.series!,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            _InfoPill(
                              label: _book.fileFormat.name.toUpperCase(),
                            ),
                            _InfoPill(
                              label: _formatFileSize(_book.fileSizeBytes),
                            ),
                            _InfoPill(label: '$percent% read'),
                          ],
                        ),
                        const SizedBox(height: 12),
                        // Interactive star rating
                        Row(
                          children: [
                            for (var star = 1; star <= 5; star++)
                              InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: () => _saveBook(
                                  _book.copyWith(
                                    rating: _book.rating == star.toDouble()
                                        ? 0.0
                                        : star.toDouble(),
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: Icon(
                                    _book.rating >= star
                                        ? Icons.star_rounded
                                        : Icons.star_outline_rounded,
                                    color: const Color(0xFFF59E0B),
                                    size: 24,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 14),

          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const ValueKey('read_book_now_button'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              onPressed: () async {
                await ReaderLauncher.openBook(context, _book);
                if (!mounted) return;
                await widget.controller.refresh();
                await _loadRelations();
              },
              icon: const Icon(Icons.auto_stories_rounded),
              label: Text(
                _book.progress > 0 ? 'Continue Reading ($percent%)' : 'Read Now',
              ),
            ),
          ),

          const SizedBox(height: 14),

          // Reading Status selector
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Reading Status',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SegmentedButton<ReadingStatus>(
                    segments: const [
                      ButtonSegment(
                        value: ReadingStatus.unread,
                        label: Text('Unread'),
                      ),
                      ButtonSegment(
                        value: ReadingStatus.reading,
                        label: Text('Reading'),
                      ),
                      ButtonSegment(
                        value: ReadingStatus.finished,
                        label: Text('Finished'),
                      ),
                    ],
                    selected: {_book.readingStatus},
                    onSelectionChanged: (set) {
                      final next = set.first;
                      final nextProgress = switch (next) {
                        ReadingStatus.unread => 0.0,
                        ReadingStatus.finished => 1.0,
                        ReadingStatus.reading =>
                          _book.progress == 0 ? 0.05 : _book.progress,
                      };
                      _saveBook(
                        _book.copyWith(
                          readingStatus: next,
                          progress: nextProgress,
                          finishedAt: next == ReadingStatus.finished
                              ? (_book.finishedAt ?? DateTime.now())
                              : _book.finishedAt,
                          clearFinishedAt: next != ReadingStatus.finished,
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 14),

          // Per-Book Reading Statistics card
          _PerBookStatsCard(book: _book, sessions: _sessions),

          const SizedBox(height: 14),

          // Shelves & Tags
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Shelves',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (allShelves.isEmpty)
                    Text(
                      'No shelves created yet. Create one from the Shelf tab.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final shelf in allShelves)
                          FilterChip(
                            label: Text(shelf.name),
                            selected:
                                _assignedShelves.any((s) => s.id == shelf.id),
                            onSelected: (_) => _toggleShelfMembership(shelf),
                          ),
                      ],
                    ),
                  const Divider(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Tags',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _promptNewTag,
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('New Tag'),
                      ),
                    ],
                  ),
                  if (allTags.isEmpty)
                    Text(
                      'Add tags to organize books across genres or moods.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final tag in allTags)
                          FilterChip(
                            label: Text('#${tag.name}'),
                            selected: _assignedTags.any((t) => t.id == tag.id),
                            onSelected: (_) => _toggleTagMembership(tag),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),

          if (_book.description != null &&
              HtmlTextFormatter.toPlainText(_book.description!).isNotEmpty) ...[
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Synopsis',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text.rich(
                      HtmlTextFormatter.toRichTextSpan(
                        _book.description!,
                        baseStyle: theme.textTheme.bodyMedium?.copyWith(
                          height: 1.48,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],

          const SizedBox(height: 14),

          // File info card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'File Information',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _KeyValueRow(label: 'File Name', value: _book.fileName),
                  _KeyValueRow(label: 'Path', value: _book.filePath),
                  if (_book.publisher != null && _book.publisher!.isNotEmpty)
                    _KeyValueRow(label: 'Publisher', value: _book.publisher!),
                  if (_book.language != null && _book.language!.isNotEmpty)
                    _KeyValueRow(label: 'Language', value: _book.language!),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

class _PerBookStatsCard extends StatelessWidget {
  const _PerBookStatsCard({
    required this.book,
    required this.sessions,
  });

  final Book book;
  final List<ReadingSession> sessions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sessionSeconds =
        sessions.fold<int>(0, (sum, s) => sum + s.durationSeconds);
    final totalSeconds =
        book.totalReadingSeconds > sessionSeconds
            ? book.totalReadingSeconds
            : sessionSeconds;
    final totalPagesRead =
        sessions.fold<int>(0, (sum, s) => sum + s.pagesRead);
    final totalWordsRead =
        sessions.fold<int>(0, (sum, s) => sum + s.wordsRead);

    final avgWpm = (totalSeconds > 0 && totalWordsRead > 0)
        ? (totalWordsRead / (totalSeconds / 60.0)).round()
        : 0;

    final String timeLeftLabel;
    if (book.readingStatus == ReadingStatus.finished || book.progress >= 0.995) {
      timeLeftLabel = 'Completed';
    } else if (book.progress >= 0.02 && totalSeconds > 0) {
      final estRemainingSecs =
          (totalSeconds * (1.0 - book.progress) / book.progress).round();
      timeLeftLabel = '~${_formatDuration(estRemainingSecs)}';
    } else if (book.totalPages > 0 && book.currentPage < book.totalPages) {
      final remainingPages = book.totalPages - book.currentPage;
      final secsPerPage = totalPagesRead > 0 && totalSeconds > 0
          ? (totalSeconds / totalPagesRead)
          : 65.0;
      timeLeftLabel = '~${_formatDuration((remainingPages * secsPerPage).round())}';
    } else {
      timeLeftLabel = '—';
    }

    final finishedDate = book.finishedAt != null
        ? ReadingSession.formatSessionDate(book.finishedAt!)
        : null;

    return Card(
      key: const ValueKey('book_detail_stats_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.insights_rounded,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'Reading Statistics',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _BookStatTile(
                    label: 'Time Invested',
                    value: totalSeconds > 0 ? _formatDuration(totalSeconds) : '0m',
                  ),
                ),
                Expanded(
                  child: _BookStatTile(
                    label: 'Average Speed',
                    value: avgWpm > 0 ? '$avgWpm WPM' : '—',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _BookStatTile(
                    label: 'Sessions',
                    value: '${sessions.length} ($totalPagesRead pg)',
                  ),
                ),
                Expanded(
                  child: _BookStatTile(
                    label: book.readingStatus == ReadingStatus.finished
                        ? 'Finished On'
                        : 'Est. Time Left',
                    value: book.readingStatus == ReadingStatus.finished &&
                            finishedDate != null
                        ? finishedDate
                        : timeLeftLabel,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _formatDuration(int totalSeconds) {
    if (totalSeconds < 60) return '${totalSeconds}s';
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    if (hours == 0) return '${minutes}m';
    return '${hours}h ${minutes}m';
  }
}

class _BookStatTile extends StatelessWidget {
  const _BookStatTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _InfoPill extends StatelessWidget {
  const _InfoPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _KeyValueRow extends StatelessWidget {
  const _KeyValueRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 84,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetadataEditorSheet extends StatefulWidget {
  const _MetadataEditorSheet({required this.book});

  final Book book;

  @override
  State<_MetadataEditorSheet> createState() => _MetadataEditorSheetState();
}

class _MetadataEditorSheetState extends State<_MetadataEditorSheet> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _authorCtrl;
  late final TextEditingController _seriesCtrl;
  late final TextEditingController _seriesIdxCtrl;
  late final TextEditingController _publisherCtrl;
  late final TextEditingController _languageCtrl;
  late final TextEditingController _descCtrl;

  @override
  void initState() {
    super.initState();
    final b = widget.book;
    _titleCtrl = TextEditingController(text: b.title);
    _authorCtrl = TextEditingController(text: b.author);
    _seriesCtrl = TextEditingController(text: b.series ?? '');
    _seriesIdxCtrl = TextEditingController(
      text: b.seriesIndex?.toString() ?? '',
    );
    _publisherCtrl = TextEditingController(text: b.publisher ?? '');
    _languageCtrl = TextEditingController(text: b.language ?? '');
    _descCtrl = TextEditingController(
      text: b.description != null
          ? HtmlTextFormatter.toPlainText(b.description!)
          : '',
    );
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _authorCtrl.dispose();
    _seriesCtrl.dispose();
    _seriesIdxCtrl.dispose();
    _publisherCtrl.dispose();
    _languageCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final newTitle = _titleCtrl.text.trim();
    final updated = widget.book.copyWith(
      title: newTitle.isEmpty ? widget.book.title : newTitle,
      author: _authorCtrl.text.trim(),
      series: _seriesCtrl.text.trim().isEmpty ? null : _seriesCtrl.text.trim(),
      seriesIndex: double.tryParse(_seriesIdxCtrl.text.trim()),
      publisher: _publisherCtrl.text.trim().isEmpty
          ? null
          : _publisherCtrl.text.trim(),
      language:
          _languageCtrl.text.trim().isEmpty ? null : _languageCtrl.text.trim(),
      description: _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim(),
    );
    Navigator.of(context).pop(updated);
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Edit Book Metadata',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('edit_book_title'),
              controller: _titleCtrl,
              decoration: const InputDecoration(
                labelText: 'Title',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('edit_book_author'),
              controller: _authorCtrl,
              decoration: const InputDecoration(
                labelText: 'Author',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _seriesCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Series',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _seriesIdxCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Book #',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _publisherCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Publisher',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _languageCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Language',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _descCtrl,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Description / Synopsis',
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    key: const ValueKey('save_metadata_button'),
                    onPressed: _submit,
                    child: const Text('Save Changes'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _NewTagDialog extends StatefulWidget {
  const _NewTagDialog();

  @override
  State<_NewTagDialog> createState() => _NewTagDialogState();
}

class _NewTagDialogState extends State<_NewTagDialog> {
  final TextEditingController _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.of(context).pop(_ctrl.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New Tag'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        onSubmitted: (_) => _submit(),
        decoration: const InputDecoration(
          hintText: 'e.g. Sci-Fi, Classics, Must Read',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Create'),
        ),
      ],
    );
  }
}
