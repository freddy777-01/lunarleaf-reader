import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/models/models.dart';
import '../../services/annotation_exporter.dart';
import 'quote_card_sheet.dart';
import 'text_action_sheet.dart';

/// Per-book Bookmarks, Highlights & Notes Drawer with search, color filtering,
/// bookmark renaming, jump-to-location, Quote Card sharing, and multi-format Export.
class AnnotationsDrawerSheet extends StatefulWidget {
  const AnnotationsDrawerSheet({
    super.key,
    required this.book,
    required this.bookmarks,
    required this.highlights,
    required this.onJumpToLocation,
    required this.onRenameBookmark,
    required this.onDeleteBookmark,
    required this.onEditHighlight,
    required this.onDeleteHighlight,
  });

  final Book book;
  final List<Bookmark> bookmarks;
  final List<Highlight> highlights;
  /// Callback invoked when the user taps a highlight or bookmark to jump to it.
  /// Receives `(chapterIndex, pageNumber)` where `pageNumber` is 1-based.
  final void Function(int chapterIndex, int pageNumber) onJumpToLocation;
  final Future<void> Function(Bookmark updated) onRenameBookmark;
  final Future<void> Function(String bookmarkId) onDeleteBookmark;
  final Future<void> Function(Highlight highlight) onEditHighlight;
  final Future<void> Function(String highlightId) onDeleteHighlight;

  @override
  State<AnnotationsDrawerSheet> createState() => _AnnotationsDrawerSheetState();
}

class _AnnotationsDrawerSheetState extends State<AnnotationsDrawerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  int? _colorFilter;
  late List<Bookmark> _bookmarks;
  late List<Highlight> _highlights;

  @override
  void initState() {
    super.initState();
    _bookmarks = List<Bookmark>.from(widget.bookmarks);
    _highlights = List<Highlight>.from(widget.highlights);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<Highlight> get _filteredHighlights {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _highlights.where((h) {
      if (_colorFilter != null && h.colorValue != _colorFilter) return false;
      if (q.isEmpty) return true;
      return h.selectedText.toLowerCase().contains(q) ||
          (h.note?.toLowerCase().contains(q) ?? false);
    }).toList();
  }

  Future<void> _exportAnnotations(AnnotationExportFormat format) async {
    final content = AnnotationExporter.export(
      format: format,
      title: widget.book.title,
      author: widget.book.author,
      highlights: _highlights,
      bookmarks: _bookmarks,
    );
    try {
      final dir = await getTemporaryDirectory();
      final file = await AnnotationExporter.writeExportFile(
        targetDir: dir,
        baseFileName: '${widget.book.title}_notes',
        format: format,
        content: content,
      );
      await Share.shareXFiles(
        [XFile(file.path)],
        subject: '${widget.book.title} — Notes',
      );
    } catch (_) {
      await Share.share(content, subject: '${widget.book.title} — Notes');
    }
  }

  Future<void> _promptRenameBookmark(Bookmark bm) async {
    final titleCtrl = TextEditingController(text: bm.title);
    final noteCtrl = TextEditingController(text: bm.note ?? '');
    final updated = await showDialog<Bookmark>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit Bookmark'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleCtrl,
              decoration: const InputDecoration(
                labelText: 'Title',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: noteCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(
              bm.copyWith(
                title: titleCtrl.text.trim().isEmpty
                    ? bm.title
                    : titleCtrl.text.trim(),
                note: noteCtrl.text.trim().isEmpty ? null : noteCtrl.text.trim(),
              ),
            ),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (updated != null) {
      await widget.onRenameBookmark(updated);
      if (!mounted) return;
      setState(() {
        final idx = _bookmarks.indexWhere((b) => b.id == updated.id);
        if (idx >= 0) _bookmarks[idx] = updated;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filtered = _filteredHighlights;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.94,
      builder: (_, scrollCtrl) => DefaultTabController(
        length: 2,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Bookmarks & Notes',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  PopupMenuButton<AnnotationExportFormat>(
                    key: const ValueKey('export_annotations_menu'),
                    tooltip: 'Export highlights & bookmarks',
                    icon: const Icon(Icons.ios_share_rounded),
                    onSelected: _exportAnnotations,
                    itemBuilder: (_) => [
                      for (final fmt in AnnotationExportFormat.values)
                        PopupMenuItem(value: fmt, child: Text('Export ${fmt.label}')),
                    ],
                  ),
                ],
              ),
            ),
            TabBar(
              tabs: [
                Tab(text: 'Highlights (${_highlights.length})'),
                Tab(text: 'Bookmarks (${_bookmarks.length})'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  // Tab 1: Highlights & Notes
                  Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            hintText: 'Filter highlights or notes...',
                            prefixIcon: Icon(Icons.search, size: 18),
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      SizedBox(
                        height: 38,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: const Text('All'),
                                selected: _colorFilter == null,
                                onSelected: (_) =>
                                    setState(() => _colorFilter = null),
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
                        child: filtered.isEmpty
                            ? const Center(
                                child: Text(
                                  'No highlights yet. Select text while reading to highlight or add notes.',
                                  textAlign: TextAlign.center,
                                ),
                              )
                            : ListView.separated(
                                controller: scrollCtrl,
                                padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                                itemCount: filtered.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 10),
                                itemBuilder: (_, idx) {
                                  final hl = filtered[idx];
                                  return Card(
                                    margin: EdgeInsets.zero,
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(16),
                                      onTap: () {
                                        Navigator.of(context).pop();
                                        widget.onJumpToLocation(
                                          hl.chapterIndex,
                                          hl.pageNumber > 0 ? hl.pageNumber : 1,
                                        );
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Container(
                                              padding: const EdgeInsets.only(
                                                left: 10,
                                              ),
                                              decoration: BoxDecoration(
                                                border: Border(
                                                  left: BorderSide(
                                                    color: Color(hl.colorValue),
                                                    width: 4,
                                                  ),
                                                ),
                                              ),
                                              child: Text(
                                                hl.selectedText,
                                                maxLines: 4,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            if (hl.note != null &&
                                                hl.note!.isNotEmpty) ...[
                                              const SizedBox(height: 8),
                                              Text(
                                                hl.note!,
                                                style: theme.textTheme.bodySmall
                                                    ?.copyWith(
                                                  fontStyle: FontStyle.italic,
                                                  color: theme.colorScheme
                                                      .onSurfaceVariant,
                                                ),
                                              ),
                                            ],
                                            const SizedBox(height: 8),
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    '${hl.chapterTitle ?? 'Ch ${hl.chapterIndex + 1}'} · P.${hl.pageNumber}',
                                                    style: theme
                                                        .textTheme.labelSmall
                                                        ?.copyWith(
                                                      color: theme.colorScheme
                                                          .onSurfaceVariant,
                                                    ),
                                                  ),
                                                ),
                                                IconButton(
                                                  tooltip: 'Quote Card',
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  onPressed: () =>
                                                      QuoteCardSheet.show(
                                                    context,
                                                    quoteText: hl.selectedText,
                                                    bookTitle: widget.book.title,
                                                    author: widget.book.author,
                                                    note: hl.note,
                                                  ),
                                                  icon: const Icon(
                                                    Icons.auto_awesome_outlined,
                                                    size: 18,
                                                  ),
                                                ),
                                                IconButton(
                                                  tooltip: 'Edit highlight',
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  onPressed: () {
                                                    Navigator.of(context).pop();
                                                    widget.onEditHighlight(hl);
                                                  },
                                                  icon: const Icon(
                                                    Icons.edit_outlined,
                                                    size: 18,
                                                  ),
                                                ),
                                                IconButton(
                                                  tooltip: 'Delete highlight',
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  onPressed: () async {
                                                    await widget
                                                        .onDeleteHighlight(
                                                            hl.id);
                                                    if (!mounted) return;
                                                    setState(() => _highlights
                                                        .removeWhere((x) =>
                                                            x.id == hl.id));
                                                  },
                                                  icon: const Icon(
                                                    Icons.delete_outline,
                                                    size: 18,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),

                  // Tab 2: Bookmarks
                  _bookmarks.isEmpty
                      ? const Center(
                          child: Text(
                            'No bookmarks yet. Tap the bookmark ribbon while reading.',
                            textAlign: TextAlign.center,
                          ),
                        )
                      : ListView.separated(
                          controller: scrollCtrl,
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                          itemCount: _bookmarks.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 8),
                          itemBuilder: (_, idx) {
                            final bm = _bookmarks[idx];
                            return Card(
                              margin: EdgeInsets.zero,
                              child: ListTile(
                                leading: Icon(
                                  Icons.bookmark_rounded,
                                  color: theme.colorScheme.primary,
                                ),
                                title: Text(
                                  bm.title,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (bm.snippet != null &&
                                        bm.snippet!.isNotEmpty)
                                      Text(
                                        bm.snippet!,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    if (bm.note != null && bm.note!.isNotEmpty)
                                      Text(
                                        'Note: ${bm.note!}',
                                        style: const TextStyle(
                                          fontStyle: FontStyle.italic,
                                        ),
                                      ),
                                  ],
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'Edit bookmark',
                                      onPressed: () =>
                                          _promptRenameBookmark(bm),
                                      icon: const Icon(Icons.edit_outlined,
                                          size: 18),
                                    ),
                                    IconButton(
                                      tooltip: 'Delete bookmark',
                                      onPressed: () async {
                                        await widget.onDeleteBookmark(bm.id);
                                        if (!mounted) return;
                                        setState(() => _bookmarks.removeWhere(
                                            (x) => x.id == bm.id));
                                      },
                                      icon: const Icon(Icons.delete_outline,
                                          size: 18),
                                    ),
                                  ],
                                ),
                                onTap: () {
                                  Navigator.of(context).pop();
                                  widget.onJumpToLocation(
                                    bm.chapterIndex,
                                    bm.pageNumber > 0 ? bm.pageNumber : 1,
                                  );
                                },
                              ),
                            );
                          },
                        ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
