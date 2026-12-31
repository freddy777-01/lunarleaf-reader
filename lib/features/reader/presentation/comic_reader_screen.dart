import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/database/database.dart';
import '../../../core/models/book.dart';
import '../../stats/services/reading_session_tracker.dart';
import '../engines/comic_archive_engine.dart';
import '../services/quick_read_service.dart';
import 'widgets/reader_image_viewer.dart';

enum ComicFitMode {
  contain('Fit Page', BoxFit.contain),
  fitWidth('Fit Width', BoxFit.fitWidth),
  fitHeight('Fit Height', BoxFit.fitHeight);

  const ComicFitMode(this.label, this.boxFit);
  final String label;
  final BoxFit boxFit;
}

/// Comic & Manga reader supporting CBZ (and ZIP-based CBR) with Manga RTL mode,
/// Double-Page Spread mode, Fit-Width/Fit-Height/Contain zoom, and thumbnails.
class ComicReaderScreen extends StatefulWidget {
  const ComicReaderScreen({
    super.key,
    required this.book,
    this.preloadedArchive,
    this.isQuickRead = false,
  });

  final Book book;
  final ComicArchiveDocument? preloadedArchive;
  final bool isQuickRead;

  @override
  State<ComicReaderScreen> createState() => _ComicReaderScreenState();
}

class _ComicReaderScreenState extends State<ComicReaderScreen> {
  late Book _book;
  late bool _isQuickRead;
  bool _promotingToShelf = false;

  late PageController _pageController;
  late ReadingSessionTracker _sessionTracker;
  Timer? _sessionFlushTimer;
  AppDatabase? _db;
  ComicArchiveDocument? _archive;
  String? _error;
  bool _loading = true;
  bool _showControls = true;

  bool _mangaRtl = false;
  bool _doublePageSpread = false;
  ComicFitMode _fitMode = ComicFitMode.contain;
  int _currentPageIndex = 0;

  @override
  void initState() {
    super.initState();
    _book = widget.book;
    _isQuickRead = widget.isQuickRead;
    _currentPageIndex =
        _book.currentPage > 0 ? _book.currentPage - 1 : 0;
    _pageController = PageController(initialPage: _currentPageIndex);
    _sessionTracker = ReadingSessionTracker(bookId: _book.id);
    _sessionFlushTimer = Timer.periodic(
      const Duration(minutes: 5),
      (_) {
        if (!_isQuickRead) {
          unawaited(_sessionTracker.flushToDatabase(_db));
        }
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadArchive());
  }

  @override
  void dispose() {
    _sessionFlushTimer?.cancel();
    if (!_isQuickRead) {
      unawaited(_sessionTracker.flushToDatabase(_db));
    }
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _loadArchive() async {
    _db = AppDatabaseScope.maybeOf(context);
    try {
      final doc = widget.preloadedArchive ??
          await ComicArchiveEngine.openFile(widget.book.filePath);
      if (!mounted) return;
      final safeIdx = _currentPageIndex.clamp(0, doc.pages.length - 1);
      setState(() {
        _archive = doc;
        _currentPageIndex = safeIdx;
        _loading = false;
      });
      if (_pageController.hasClients) {
        _pageController.jumpToPage(_slotForPage(safeIdx));
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _pageController.hasClients) {
            _pageController.jumpToPage(_slotForPage(safeIdx));
          }
        });
      }
      await _persistProgress();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  int get _slotCount {
    final total = _archive?.pages.length ?? 0;
    if (total == 0) return 0;
    return _doublePageSpread ? (total / 2).ceil() : total;
  }

  int _slotForPage(int pageIndex) =>
      _doublePageSpread ? (pageIndex ~/ 2) : pageIndex;

  Future<void> _persistProgress() async {
    if (_isQuickRead) return;
    final db = AppDatabaseScope.maybeOf(context);
    final total = _archive?.pages.length ?? 0;
    if (db == null || total == 0) return;

    final pageNum = (_currentPageIndex + 1).clamp(1, total);
    await db.books.updateProgress(
      bookId: _book.id,
      progress: (pageNum / total).clamp(0.0, 1.0),
      currentChapterIndex: 0,
      currentChapterTitle: 'Page $pageNum of $total',
      currentPage: pageNum,
      totalPages: total,
    );
  }

  Future<void> _promoteQuickReadToShelf() async {
    final db = _db ?? AppDatabaseScope.maybeOf(context);
    if (db == null || _promotingToShelf || !_isQuickRead) return;
    setState(() => _promotingToShelf = true);
    try {
      final total = _archive?.pages.length ?? 0;
      final pageNum = total > 0 ? (_currentPageIndex + 1).clamp(1, total) : 0;
      final promoted = await QuickReadService.promoteToShelf(
        db: db,
        ephemeralBook: _book,
        progress: total > 0 ? (pageNum / total).clamp(0.0, 1.0) : 0.0,
        currentPage: pageNum,
        totalPages: total,
        currentChapterTitle: total > 0 ? 'Page $pageNum of $total' : null,
      );
      if (!mounted) return;
      if (promoted != null) {
        setState(() {
          _book = promoted;
          _isQuickRead = false;
          _sessionTracker = ReadingSessionTracker(bookId: promoted.id);
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Added "${promoted.title}" to Shelf')),
        );
      }
    } finally {
      if (mounted) setState(() => _promotingToShelf = false);
    }
  }

  void _jumpToPage(int pageIndex) {
    final total = _archive?.pages.length ?? 0;
    if (total == 0) return;
    final clamped = pageIndex.clamp(0, total - 1);
    if (clamped != _currentPageIndex) {
      _sessionTracker.recordPageTurn(wordsOnPage: 45);
    }
    setState(() => _currentPageIndex = clamped);
    final slot = _slotForPage(clamped);
    if (_pageController.hasClients) {
      _pageController.jumpToPage(slot);
    }
    _persistProgress();
  }

  void _toggleSpreadMode() {
    final nextSpread = !_doublePageSpread;
    final nextSlot = nextSpread ? (_currentPageIndex ~/ 2) : _currentPageIndex;
    setState(() => _doublePageSpread = nextSpread);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pageController.hasClients) {
        _pageController.jumpToPage(nextSlot);
      }
    });
  }

  void _cycleFitMode() {
    final nextIdx = (_fitMode.index + 1) % ComicFitMode.values.length;
    setState(() => _fitMode = ComicFitMode.values[nextIdx]);
  }

  Future<void> _showThumbnailsSheet() async {
    final pages = _archive?.pages ?? const [];
    if (pages.isEmpty) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        builder: (_, scrollCtrl) => GridView.builder(
          controller: scrollCtrl,
          padding: const EdgeInsets.all(14),
          itemCount: pages.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 0.68,
          ),
          itemBuilder: (_, idx) {
            final page = pages[idx];
            final active = idx == _currentPageIndex;
            return InkWell(
              onTap: () {
                Navigator.of(ctx).pop();
                _jumpToPage(idx);
              },
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: active
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(context).colorScheme.outlineVariant,
                    width: active ? 2.5 : 1,
                  ),
                ),
                child: Column(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(6),
                        ),
                        child: Image.memory(page.bytes, fit: BoxFit.cover),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        '${idx + 1}',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = _archive?.pages ?? const <ComicPageEntry>[];
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            if (_loading)
              const Center(child: CircularProgressIndicator())
            else if (_error != null)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.broken_image_outlined,
                          color: Colors.white70, size: 48),
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white),
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Back'),
                      ),
                    ],
                  ),
                ),
              )
            else
              GestureDetector(
                onTap: () => setState(() => _showControls = !_showControls),
                child: PageView.builder(
                  controller: _pageController,
                  reverse: _mangaRtl,
                  itemCount: _slotCount,
                  onPageChanged: (slot) {
                    _sessionTracker.recordPageTurn(wordsOnPage: 45);
                    setState(() {
                      _currentPageIndex =
                          _doublePageSpread ? slot * 2 : slot;
                    });
                    _persistProgress();
                  },
                  itemBuilder: (_, slot) {
                    if (!_doublePageSpread) {
                      final page = pages[slot];
                      return GestureDetector(
                        onLongPress: () {
                          HapticFeedback.mediumImpact();
                          showReaderImageViewer(
                            context,
                            imageBytes: page.bytes,
                            title:
                                '${_archive?.title ?? widget.book.title} · Page ${slot + 1}',
                          );
                        },
                        child: InteractiveViewer(
                          minScale: 1.0,
                          maxScale: 4.5,
                          child: Center(
                            child: Image.memory(
                              page.bytes,
                              fit: _fitMode.boxFit,
                            ),
                          ),
                        ),
                      );
                    }

                    final firstIdx = slot * 2;
                    final secondIdx = firstIdx + 1;
                    final leftIdx = _mangaRtl ? secondIdx : firstIdx;
                    final rightIdx = _mangaRtl ? firstIdx : secondIdx;

                    return InteractiveViewer(
                      minScale: 1.0,
                      maxScale: 4.5,
                      child: Row(
                        children: [
                          Expanded(
                            child: leftIdx < pages.length
                                ? GestureDetector(
                                    onLongPress: () {
                                      HapticFeedback.mediumImpact();
                                      showReaderImageViewer(
                                        context,
                                        imageBytes: pages[leftIdx].bytes,
                                        title:
                                            '${_archive?.title ?? widget.book.title} · Page ${leftIdx + 1}',
                                      );
                                    },
                                    child: Image.memory(
                                      pages[leftIdx].bytes,
                                      fit: BoxFit.contain,
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                          Expanded(
                            child: rightIdx < pages.length
                                ? GestureDetector(
                                    onLongPress: () {
                                      HapticFeedback.mediumImpact();
                                      showReaderImageViewer(
                                        context,
                                        imageBytes: pages[rightIdx].bytes,
                                        title:
                                            '${_archive?.title ?? widget.book.title} · Page ${rightIdx + 1}',
                                      );
                                    },
                                    child: Image.memory(
                                      pages[rightIdx].bytes,
                                      fit: BoxFit.contain,
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),

            if (_showControls && !_loading && _error == null)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Material(
                  color: Colors.black.withValues(alpha: 0.78),
                  child: Row(
                    children: [
                      IconButton(
                        color: Colors.white,
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.arrow_back),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _archive?.title ?? _book.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 16,
                              ),
                            ),
                            if (_isQuickRead)
                              const Text(
                                'Quick Read · Not on Shelf',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 11,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (_isQuickRead)
                        TextButton.icon(
                          key: const ValueKey('quick_read_add_to_shelf_button'),
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.amberAccent,
                          ),
                          onPressed: _promotingToShelf
                              ? null
                              : _promoteQuickReadToShelf,
                          icon: const Icon(
                            Icons.library_add_outlined,
                            size: 18,
                          ),
                          label: const Text('Add to Shelf'),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(right: 14),
                        child: Text(
                          _mangaRtl ? 'RTL' : 'LTR',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            if (_showControls && pages.isNotEmpty)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Material(
                  color: Colors.black.withValues(alpha: 0.84),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                        child: Row(
                          children: [
                            Text(
                              '${_currentPageIndex + 1} / ${pages.length}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                              ),
                            ),
                            Expanded(
                              child: Slider(
                                value: _currentPageIndex.toDouble().clamp(
                                  0,
                                  (pages.length - 1).toDouble(),
                                ),
                                min: 0,
                                max: (pages.length - 1).toDouble(),
                                onChanged: (v) => _jumpToPage(v.round()),
                              ),
                            ),
                            Text(
                              '${(((_currentPageIndex + 1) / pages.length) * 100).round()}%',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Divider(height: 1, color: Colors.white24),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            IconButton(
                              key: const ValueKey('comic_rtl_toggle'),
                              tooltip:
                                  _mangaRtl ? 'Manga RTL: ON' : 'Manga RTL: OFF',
                              color: _mangaRtl
                                  ? theme.colorScheme.primary
                                  : Colors.white,
                              onPressed: () =>
                                  setState(() => _mangaRtl = !_mangaRtl),
                              icon: const Icon(
                                Icons.format_textdirection_r_to_l,
                              ),
                            ),
                            IconButton(
                              key: const ValueKey('comic_spread_toggle'),
                              tooltip: _doublePageSpread
                                  ? 'Double-page spread: ON'
                                  : 'Single page',
                              color: _doublePageSpread
                                  ? theme.colorScheme.primary
                                  : Colors.white,
                              onPressed: _toggleSpreadMode,
                              icon: const Icon(Icons.menu_book_outlined),
                            ),
                            IconButton(
                              tooltip: 'Zoom fit: ${_fitMode.label}',
                              color: Colors.white,
                              onPressed: _cycleFitMode,
                              icon: const Icon(Icons.fit_screen_outlined),
                            ),
                            IconButton(
                              tooltip: 'Thumbnails',
                              color: Colors.white,
                              onPressed: _showThumbnailsSheet,
                              icon: const Icon(Icons.grid_view_rounded),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
