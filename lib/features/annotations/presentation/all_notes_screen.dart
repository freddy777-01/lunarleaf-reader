import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/database/database.dart';
import '../../../core/models/models.dart';
import '../services/annotation_exporter.dart';
import 'widgets/quote_card_sheet.dart';
import 'widgets/text_action_sheet.dart';

/// Library-wide Notes, Highlights & Bookmarks browser across all books.
class AllNotesScreen extends StatefulWidget {
  const AllNotesScreen({super.key});

  @override
  State<AllNotesScreen> createState() => _AllNotesScreenState();
}

class _AllNotesScreenState extends State<AllNotesScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  Map<String, Book> _booksById = const {};
  List<Highlight> _highlights = const [];
  List<Bookmark> _bookmarks = const [];
  int? _colorFilter;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final db = AppDatabaseScope.maybeOf(context);
    if (db == null) {
      setState(() => _loading = false);
      return;
    }
    final allBooks = await db.books.query(
      const BookQueryFilter(includeHidden: true),
    );
    final highlights = await db.annotations.getAllHighlights(
      searchQuery: _searchCtrl.text,
    );
    final bookmarks = await db.annotations.getAllBookmarks();
    if (!mounted) return;
    setState(() {
      _booksById = {for (final b in allBooks) b.id: b};
      _highlights = highlights;
      _bookmarks = bookmarks;
      _loading = false;
    });
  }

  Future<void> _exportAll(AnnotationExportFormat format) async {
    final content = AnnotationExporter.export(
      format: format,
      title: 'LunarLeaf Library Notes',
      highlights: _highlights,
      bookmarks: _bookmarks,
    );
    try {
      final dir = await getTemporaryDirectory();
      final file = await AnnotationExporter.writeExportFile(
        targetDir: dir,
        baseFileName: 'lunarleaf_all_notes',
        format: format,
        content: content,
      );
      await Share.shareXFiles([XFile(file.path)], subject: 'LunarLeaf Notes');
    } catch (_) {
      await Share.share(content, subject: 'LunarLeaf Notes');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final visibleHighlights = _colorFilter == null
        ? _highlights
        : _highlights.where((h) => h.colorValue == _colorFilter).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('All Notes & Highlights'),
        actions: [
          PopupMenuButton<AnnotationExportFormat>(
            tooltip: 'Export all notes',
            icon: const Icon(Icons.ios_share_rounded),
            onSelected: _exportAll,
            itemBuilder: (_) => [
              for (final fmt in AnnotationExportFormat.values)
                PopupMenuItem(value: fmt, child: Text('Export ${fmt.label}')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
            child: TextField(
              key: const ValueKey('all_notes_search_field'),
              controller: _searchCtrl,
              onChanged: (_) => _load(),
              decoration: const InputDecoration(
                hintText: 'Search all highlights and notes...',
                prefixIcon: Icon(Icons.search, size: 20),
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
          ),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: const Text('All Colors'),
                    selected: _colorFilter == null,
                    onSelected: (_) => setState(() => _colorFilter = null),
                  ),
                ),
                for (final (name, value) in HighlightPalette.colors)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      avatar: CircleAvatar(
                        backgroundColor: Color(value),
                        radius: 7,
                      ),
                      label: Text(name),
                      selected: _colorFilter == value,
                      onSelected: (_) => setState(
                        () => _colorFilter =
                            _colorFilter == value ? null : value,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : visibleHighlights.isEmpty
                    ? const Center(
                        child: Text('No highlights found across your library.'),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                        itemCount: visibleHighlights.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (_, idx) {
                          final hl = visibleHighlights[idx];
                          final book = _booksById[hl.bookId];
                          return Card(
                            margin: EdgeInsets.zero,
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          book?.title ?? 'Book',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.labelLarge
                                              ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                            color: theme.colorScheme.primary,
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Share Quote Card',
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () => QuoteCardSheet.show(
                                          context,
                                          quoteText: hl.selectedText,
                                          bookTitle: book?.title ?? 'LunarLeaf',
                                          author: book?.author ?? '',
                                          note: hl.note,
                                        ),
                                        icon: const Icon(
                                          Icons.auto_awesome_outlined,
                                          size: 18,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Container(
                                    padding: const EdgeInsets.only(left: 10),
                                    decoration: BoxDecoration(
                                      border: Border(
                                        left: BorderSide(
                                          color: Color(hl.colorValue),
                                          width: 4,
                                        ),
                                      ),
                                    ),
                                    child: Text(hl.selectedText),
                                  ),
                                  if (hl.note != null &&
                                      hl.note!.isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    Text(
                                      hl.note!,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        fontStyle: FontStyle.italic,
                                        color:
                                            theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
