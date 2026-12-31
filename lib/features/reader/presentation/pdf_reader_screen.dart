import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/database/database.dart';
import '../../../core/models/models.dart';
import '../../annotations/presentation/widgets/annotations_drawer_sheet.dart';
import '../../annotations/presentation/widgets/dictionary_lookup_sheet.dart';
import '../../annotations/presentation/widgets/inline_highlight_toolbar.dart';
import '../../annotations/presentation/widgets/quote_card_sheet.dart';
import '../../annotations/presentation/widgets/text_action_sheet.dart';
import '../../onboarding/presentation/reader_tap_zone_overlay.dart';
import '../../onboarding/services/onboarding_service.dart';
import '../../stats/services/reading_session_tracker.dart';
import '../models/reader_controls_config.dart';
import '../models/tts_autoscroll_models.dart';
import '../pdf/pdf_annotation_overlay.dart';
import '../pdf/pdf_margin_crop_sheet.dart';
import '../pdf/pdf_pro_models.dart';
import '../pdf/pdf_reflow_view.dart';
import '../pdf/pdf_text_highlight_helper.dart';
import '../pdf/pdf_toc_detector.dart';
import '../services/quick_read_service.dart';
import '../services/tts_controller.dart';
import 'widgets/reader_chrome_theme.dart';
import 'widgets/reader_controls_sheet.dart';
import 'widgets/reader_gesture_layer.dart';
import 'widgets/reader_image_viewer.dart';
import 'widgets/tts_controls_sheet.dart';

/// Moon+ Reader style PDF Reader backed by PDFium (`pdfrx`):
/// - Smooth native vertical scrolling & pinch-to-zoom (text selection opt-in so
///   scroll gestures are never intercepted)
/// - Unified Moon+ Reader top/bottom overlay bars matching the EPUB reader
///   (Display Options, Day/Night, Read Aloud TTS, Auto-Scroll, TOC, Bookmark, Notes)
/// - 1-tap full-screen reading view with bottom progress mini-bar & folded dog-ear bookmark
/// - Reflow Mode, Smart Whitespace Auto-Crop, Dark/AMOLED/Sepia/Green filters,
///   Full-Text Search, Outline/TOC, and Multi-Page Thumbnail Grid.
class PdfReaderScreen extends StatefulWidget {
  const PdfReaderScreen({
    super.key,
    required this.book,
    this.isQuickRead = false,
    this.pdfViewerOverride,
  });

  final Book book;
  final bool isQuickRead;

  /// Optional test double replacing the native PDFium [PdfViewer.file] widget
  /// while keeping all outer wrappers (`ColorFiltered`, `ClipRect`,
  /// `Transform.scale`, `IndexedStack`) identical to production.
  @visibleForTesting
  final Widget? pdfViewerOverride;

  @override
  State<PdfReaderScreen> createState() => _PdfReaderScreenState();
}

class _PdfReaderScreenState extends State<PdfReaderScreen> {
  late Book _book;
  late bool _isQuickRead;
  bool _promotingToShelf = false;

  final PdfViewerController _controller = PdfViewerController();
  final TextEditingController _searchController = TextEditingController();
  late ReadingSessionTracker _sessionTracker;
  late final ReaderTtsController _ttsController;
  Timer? _sessionFlushTimer;
  Timer? _autoScrollTimer;
  AppDatabase? _db;

  PdfTextSearcher? _textSearcher;
  List<PdfOutlineNode> _outline = const [];
  bool _outlineAutoDetected = false;
  PdfDocument? _document;
  PdfDocumentRef? _documentRef;

  List<Bookmark> _bookmarks = const [];
  List<Highlight> _highlights = const [];
  final Map<int, PdfPageText> _pageTextCache = {};
  final Map<int, Future<PdfPageText?>> _loadingPageTextFutures = {};
  final Map<String, List<PdfRect>> _highlightRectsCache = {};

  // Active Moon+ Reader style inline selection & draggable handle state
  int? _selPageNumber;
  int _selStart = 0;
  int _selEnd = 0;
  Highlight? _selExistingHighlight;
  int _selColorValue = HighlightPalette.colors[1].$2; // Green default
  HighlightStyle _selStyle = HighlightStyle.highlight;
  Rect? _selViewportBounds;
  Offset? _activeHandleDragPos;

  int _currentPage = 1;
  int _initialPageNumber = 1;
  int _totalPages = 0;
  bool _viewerReady = false;
  bool _showControls = true;
  bool _showGestureGuide = false;
  bool _showSearchBar = false;
  bool _reflowMode = false;
  bool _loadingReflowText = false;
  String _reflowText = '';
  bool _textSelectionMode = false;

  bool _autoScrollActive = false;
  bool _autoScrollPaused = false;
  double _autoScrollIntervalSecs = 6.0;

  PdfBookProState _proState = const PdfBookProState();
  ReaderControlsConfig _controlsConfig = const ReaderControlsConfig();

  @override
  void initState() {
    super.initState();
    _book = widget.book;
    _isQuickRead = widget.isQuickRead;
    _currentPage = _book.currentPage > 0 ? _book.currentPage : 1;
    _initialPageNumber = _currentPage;
    _totalPages = _book.totalPages > 0 ? _book.totalPages : 0;
    _sessionTracker = ReadingSessionTracker(bookId: _book.id);
    _ttsController = ReaderTtsController();
    _ttsController.onRequestNextPageSentences = _advancePageForTts;
    _ttsController.addListener(_onTtsChanged);
    _sessionFlushTimer = Timer.periodic(
      const Duration(minutes: 5),
      (_) {
        if (!_isQuickRead) {
          unawaited(_sessionTracker.flushToDatabase(_db));
        }
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadInitialState());
  }

  @override
  void dispose() {
    _autoScrollTimer?.cancel();
    _sessionFlushTimer?.cancel();
    if (!_isQuickRead) {
      unawaited(_sessionTracker.flushToDatabase(_db));
    }
    _ttsController.removeListener(_onTtsChanged);
    _ttsController.dispose();
    _textSearcher?.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onTtsChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadInitialState() async {
    final db = AppDatabaseScope.maybeOf(context);
    final shouldAutoGuide = OnboardingScope.shouldAutoTrigger(context);
    _db = db;
    if (db == null) return;
    final showGuideAfterLoad = shouldAutoGuide &&
        !(await OnboardingService(db).hasSeenReaderGuide());
    final map = _isQuickRead
        ? null
        : await db.settings.getJsonMap(
            PdfBookProState.storageKeyForBook(_book.id),
          );
    final savedTtsMap = await db.settings.getJsonMap(TtsSettings.storageKey);
    if (savedTtsMap != null) {
      await _ttsController.updateSettings(TtsSettings.fromJson(savedTtsMap));
    }
    final savedControlsMap =
        await db.settings.getJsonMap(ReaderControlsConfig.storageKey);
    final bms = _isQuickRead
        ? const <Bookmark>[]
        : await db.annotations.getBookmarksForBook(_book.id);
    final hls = _isQuickRead
        ? const <Highlight>[]
        : await db.annotations.getHighlightsForBook(_book.id);
    if (!mounted) return;
    setState(() {
      if (map != null) _proState = PdfBookProState.fromJson(map);
      if (savedControlsMap != null) {
        _controlsConfig = ReaderControlsConfig.fromJson(savedControlsMap);
      }
      _bookmarks = bms;
      _highlights = hls;
      if (showGuideAfterLoad) {
        _showGestureGuide = true;
      }
    });
  }

  void _updateSoftwareBrightness(double brightness) {
    final next = _controlsConfig.copyWith(softwareBrightness: brightness);
    setState(() => _controlsConfig = next);
    unawaited(
      _db?.settings.setJsonMap(ReaderControlsConfig.storageKey, next.toJson()),
    );
  }

  void _dismissGestureGuide() {
    setState(() => _showGestureGuide = false);
    unawaited(OnboardingService(_db).markReaderGuideSeen());
  }

  Future<void> _showControlsSheet() async {
    await _showThemedSheet<void>(
      builder: (_) => ReaderControlsSheet(
        config: _controlsConfig,
        onChanged: (next) {
          setState(() => _controlsConfig = next);
          unawaited(
            _db?.settings.setJsonMap(
              ReaderControlsConfig.storageKey,
              next.toJson(),
            ),
          );
        },
        onPreviewEyeRest: () {
          Navigator.of(context).pop();
          _showReaderSnackBar(
            '20-20-20 Eye Rest: look 20 ft away for 20 seconds.',
          );
        },
        onShowGestureGuide: () {
          setState(() {
            _showControls = false;
            _showGestureGuide = true;
          });
        },
      ),
    );
  }

  Future<void> _reloadAnnotations() async {
    if (_isQuickRead) return;
    final db = _db ?? AppDatabaseScope.maybeOf(context);
    if (db == null) return;
    final bms = await db.annotations.getBookmarksForBook(_book.id);
    final hls = await db.annotations.getHighlightsForBook(_book.id);
    if (!mounted) return;
    _highlightRectsCache.clear();
    setState(() {
      _bookmarks = bms;
      _highlights = hls;
    });
    if (_controller.isReady) {
      _controller.invalidate();
    }
  }

  Future<PdfPageText?> _loadOrGetPageText(PdfPage page) {
    final cached = _pageTextCache[page.pageNumber];
    if (cached != null) return Future.value(cached);
    final inFlight = _loadingPageTextFutures[page.pageNumber];
    if (inFlight != null) return inFlight;

    final future = () async {
      try {
        final text = await page.loadText();
        _pageTextCache[page.pageNumber] = text;
        _highlightRectsCache.clear();
        if (mounted && _controller.isReady) {
          _controller.invalidate();
        }
        return text;
      } catch (_) {
        return null;
      } finally {
        _loadingPageTextFutures.remove(page.pageNumber);
      }
    }();
    _loadingPageTextFutures[page.pageNumber] = future;
    return future;
  }

  List<PdfRect> _cachedRectsForHighlight(PdfPageText pageText, Highlight hl) {
    final key = '${hl.id}|${hl.pageNumber}|${hl.startOffset}|${hl.endOffset}|${hl.selectedText}';
    return _highlightRectsCache.putIfAbsent(
      key,
      () => PdfTextHighlightHelper.resolveHighlightRects(pageText, hl),
    );
  }

  void _clearInlineSelection() {
    if (_selPageNumber == null) return;
    setState(() {
      _selPageNumber = null;
      _selStart = 0;
      _selEnd = 0;
      _selExistingHighlight = null;
      _selViewportBounds = null;
      _activeHandleDragPos = null;
    });
    if (_controller.isReady) {
      _controller.invalidate();
    }
  }

  String _currentSelectedText() {
    final pageNum = _selPageNumber;
    if (pageNum == null) return '';
    final pageText = _pageTextCache[pageNum];
    if (pageText == null || pageText.fullText.isEmpty) return '';
    final s = _selStart.clamp(0, pageText.fullText.length);
    final e = _selEnd.clamp(s, pageText.fullText.length);
    if (e <= s) return '';
    return pageText.fullText
        .substring(s, e)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  List<PdfRect> _liveSelectionRects(PdfPageText pageText) {
    if (_selEnd <= _selStart || pageText.fullText.isEmpty) return const [];
    final s = _selStart.clamp(0, pageText.fullText.length);
    final e = _selEnd.clamp(s, pageText.fullText.length);
    if (e <= s) return const [];
    final withFrags = PdfTextRangeWithFragments.fromTextRange(pageText, s, e);
    if (withFrags == null) return const [];
    final raw = withFrags
        .enumerateRectsForRange()
        .where((r) => r.isNotEmpty)
        .toList();
    return PdfTextHighlightHelper.mergeLineRects(raw);
  }

  void _paintPdfHighlights(ui.Canvas canvas, Rect pageRect, PdfPage page) {
    final pageHighlights =
        _highlights.where((h) => h.pageNumber == page.pageNumber).toList();
    final hasLiveSel = _selPageNumber == page.pageNumber;
    if (pageHighlights.isEmpty && !hasLiveSel) return;

    final pageText = _pageTextCache[page.pageNumber];
    if (pageText == null) {
      unawaited(_loadOrGetPageText(page));
      return;
    }

    for (final hl in pageHighlights) {
      // Skip painting the old version while actively editing it inline.
      if (_selExistingHighlight?.id == hl.id) continue;
      final rects = _cachedRectsForHighlight(pageText, hl);
      if (rects.isEmpty) continue;
      PdfTextHighlightHelper.paintHighlight(
        canvas: canvas,
        pageRect: pageRect,
        page: page,
        rects: rects,
        highlight: hl,
        isDarkColorMode: _isDarkColorMode,
      );
    }

    if (hasLiveSel) {
      final liveRects = _liveSelectionRects(pageText);
      if (liveRects.isNotEmpty) {
        final now = DateTime.now();
        final previewHighlight = Highlight(
          id: '__live_sel__',
          bookId: widget.book.id,
          pageNumber: page.pageNumber,
          selectedText: _currentSelectedText(),
          colorValue: _selColorValue,
          style: _selStyle,
          startOffset: _selStart,
          endOffset: _selEnd,
          createdAt: now,
          updatedAt: now,
        );
        PdfTextHighlightHelper.paintHighlight(
          canvas: canvas,
          pageRect: pageRect,
          page: page,
          rects: liveRects,
          highlight: previewHighlight,
          isDarkColorMode: _isDarkColorMode,
        );
      }
    }
  }

  Future<void> _openPdfPageImageViewer(PdfPage page) async {
    try {
      final targetW = 1600.0;
      final aspect = page.width > 0 ? (page.height / page.width) : 1.4;
      final rendered = await page.render(
        fullWidth: targetW,
        fullHeight: (targetW * aspect).roundToDouble(),
      );
      if (rendered == null) return;
      final uiImg = await rendered.createImage();
      final byteData = await uiImg.toByteData(format: ui.ImageByteFormat.png);
      rendered.dispose();
      uiImg.dispose();
      if (byteData == null || !mounted) return;
      await showReaderImageViewer(
        context,
        imageBytes: byteData.buffer.asUint8List(),
        title: '${widget.book.title} · Page ${page.pageNumber}',
      );
    } catch (_) {
      if (!mounted) return;
      _showReaderSnackBar('Could not open image zoom for Page ${page.pageNumber}');
    }
  }

  Future<void> _handlePdfPageLongPress(
    PdfPage page,
    Size pageRectSize,
    Offset localPos,
  ) async {
    final pageText = await _loadOrGetPageText(page);
    if (!mounted) return;
    if (pageText == null || pageText.fullText.trim().isEmpty) {
      HapticFeedback.mediumImpact();
      await _openPdfPageImageViewer(page);
      return;
    }

    final hit = PdfTextHighlightHelper.extractWordAtOffset(
      pageText: pageText,
      page: page,
      pageRectSize: pageRectSize,
      localTapPos: localPos,
    );
    if (hit == null) {
      // User long-pressed an illustration, chart, or non-text image region ->
      // open high-res fullscreen zoomable viewer!
      HapticFeedback.mediumImpact();
      await _openPdfPageImageViewer(page);
      return;
    }

    HapticFeedback.selectionClick();
    setState(() {
      _showControls = false;
      _selPageNumber = page.pageNumber;
      _selStart = hit.start;
      _selEnd = hit.end;
      _selExistingHighlight = null;
      _selViewportBounds = null;
    });
    if (_controller.isReady) {
      _controller.invalidate();
    }
  }

  Rect _docRectToViewerRect(Rect docRect) {
    final m = _controller.value;
    final zoom = m.zoom;
    final tx = m.xZoomed;
    final ty = m.yZoomed;
    return Rect.fromLTRB(
      docRect.left * zoom + tx,
      docRect.top * zoom + ty,
      docRect.right * zoom + tx,
      docRect.bottom * zoom + ty,
    );
  }

  ({PdfPage page, Rect pageRect})? _livePageEntry(int pageNumber) {
    final doc = _document;
    if (doc == null || !_controller.isReady) return null;
    final layouts = _controller.layout.pageLayouts;
    if (pageNumber < 1 ||
        pageNumber > layouts.length ||
        pageNumber > doc.pages.length) {
      return null;
    }
    return (
      page: doc.pages[pageNumber - 1],
      pageRect: _docRectToViewerRect(layouts[pageNumber - 1]),
    );
  }

  ({PdfPage page, Rect pageRect})? _findLivePageAt(Offset viewerPos) {
    final doc = _document;
    if (doc == null || !_controller.isReady) return null;
    final m = _controller.value;
    final zoom = m.zoom;
    if (zoom <= 0) return null;
    final docPos = Offset(
      (viewerPos.dx - m.xZoomed) / zoom,
      (viewerPos.dy - m.yZoomed) / zoom,
    );
    final layouts = _controller.layout.pageLayouts;
    for (var i = 0; i < layouts.length && i < doc.pages.length; i++) {
      if (layouts[i].contains(docPos)) {
        return (
          page: doc.pages[i],
          pageRect: _docRectToViewerRect(layouts[i]),
        );
      }
    }
    return null;
  }

  Future<void> _handleViewerTap(
    Offset viewerPos,
    bool Function(Offset position) handleLinkTap,
  ) async {
    // 1. If an inline selection is open, tapping outside commits any handle
    //    resize on an existing highlight and dismisses the selection cleanly.
    if (_selPageNumber != null) {
      final existing = _selExistingHighlight;
      if (existing != null &&
          (_selStart != existing.startOffset || _selEnd != existing.endOffset)) {
        await _commitInlineHighlight(clearAfter: true);
      } else {
        _clearInlineSelection();
      }
      return;
    }

    // 2. Check if the user tapped on an existing highlight on a visible page!
    final hitPage = _findLivePageAt(viewerPos);
    if (hitPage != null) {
      final page = hitPage.page;
      final pageRect = hitPage.pageRect;
      final localPos = viewerPos - pageRect.topLeft;
      final pageHighlights =
          _highlights.where((h) => h.pageNumber == page.pageNumber).toList();
      if (pageHighlights.isNotEmpty) {
        final pageText =
            _pageTextCache[page.pageNumber] ?? await _loadOrGetPageText(page);
        if (!mounted) return;
        if (pageText != null) {
          for (final hl in pageHighlights) {
            final rects = _cachedRectsForHighlight(pageText, hl);
            if (PdfTextHighlightHelper.hitTestRects(
              page: page,
              pageRectSize: pageRect.size,
              localTapPos: localPos,
              rects: rects,
            )) {
              final range = PdfTextHighlightHelper.findTextRange(
                pageText.fullText,
                hl.selectedText,
                hintStart: hl.startOffset > 0 ? hl.startOffset : null,
                hintEnd: hl.endOffset > hl.startOffset ? hl.endOffset : null,
              );
              if (range != null) {
                HapticFeedback.selectionClick();
                setState(() {
                  _showControls = false;
                  _selPageNumber = page.pageNumber;
                  _selStart = range.start;
                  _selEnd = range.end;
                  _selExistingHighlight = hl;
                  _selColorValue = hl.colorValue;
                  _selStyle = hl.style;
                  _selViewportBounds = null;
                });
                if (_controller.isReady) {
                  _controller.invalidate();
                }
              } else {
                await _openTextActionSheet(
                  pageNumber: page.pageNumber,
                  selectedText: hl.selectedText,
                  contextText: pageText.fullText,
                  existing: hl,
                );
              }
              return;
            }
          }
        }
      }
    }

    // 3. Check if the user tapped an embedded PDF hyperlink.
    if (handleLinkTap(viewerPos)) {
      return;
    }

    // 4. Otherwise, toggle full-screen reading view vs Moon+ Reader bars.
    setState(() => _showControls = !_showControls);
  }

  Future<void> _handleViewerLongPress(Offset viewerPos) async {
    final hitPage = _findLivePageAt(viewerPos);
    if (hitPage == null) return;
    await _handlePdfPageLongPress(
      hitPage.page,
      hitPage.pageRect.size,
      viewerPos - hitPage.pageRect.topLeft,
    );
  }

  void _dragPdfSelectionHandle({
    required PdfPage page,
    required Size pageRectSize,
    required bool isStart,
    required Offset delta,
  }) {
    final pageText = _pageTextCache[page.pageNumber];
    if (pageText == null || _activeHandleDragPos == null) return;
    _activeHandleDragPos = _activeHandleDragPos! + delta;

    // Aim ~14dp above the handle tip so the user's thumb doesn't cover the line.
    final targetPos = Offset(
      _activeHandleDragPos!.dx.clamp(0.0, pageRectSize.width),
      (_activeHandleDragPos!.dy - 14.0).clamp(0.0, pageRectSize.height),
    );
    final hit = PdfTextHighlightHelper.nearestWordRangeAtOffset(
      pageText: pageText,
      page: page,
      pageRectSize: pageRectSize,
      localPos: targetPos,
    );
    if (hit == null) return;

    var nextStart = _selStart;
    var nextEnd = _selEnd;
    if (isStart) {
      if (hit.wordStart < _selEnd) {
        nextStart = hit.wordStart;
      } else {
        nextStart = _selEnd;
        nextEnd = hit.wordEnd;
      }
    } else {
      if (hit.wordEnd > _selStart) {
        nextEnd = hit.wordEnd;
      } else {
        nextEnd = _selStart;
        nextStart = hit.wordStart;
      }
    }

    if (nextEnd <= nextStart) return;
    if (nextStart != _selStart || nextEnd != _selEnd) {
      HapticFeedback.selectionClick();
      setState(() {
        _selStart = nextStart;
        _selEnd = nextEnd;
      });
      if (_controller.isReady) {
        _controller.invalidate();
      }
    }
  }

  Future<void> _promoteQuickReadToShelf() async {
    final db = _db ?? AppDatabaseScope.maybeOf(context);
    if (db == null || _promotingToShelf || !_isQuickRead) return;
    setState(() => _promotingToShelf = true);
    try {
      final promoted = await QuickReadService.promoteToShelf(
        db: db,
        ephemeralBook: _book,
        progress: _totalPages > 0
            ? (_currentPage / _totalPages).clamp(0.0, 1.0)
            : 0.0,
        currentPage: _currentPage,
        totalPages: _totalPages,
        currentChapterTitle:
            _totalPages > 0 ? 'Page $_currentPage of $_totalPages' : null,
      );
      if (!mounted) return;
      if (promoted != null) {
        setState(() {
          _book = promoted;
          _isQuickRead = false;
          _sessionTracker = ReadingSessionTracker(bookId: promoted.id);
        });
        await _reloadAnnotations();
        _showReaderSnackBar('Added "${promoted.title}" to Shelf');
      }
    } finally {
      if (mounted) setState(() => _promotingToShelf = false);
    }
  }

  void _promptAddToShelfForAnnotations() {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: const Text(
          'Quick Read mode · Add to Shelf to save bookmarks & highlights',
        ),
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(16, 0, 16, _showControls ? 132 : 34),
        action: SnackBarAction(
          label: 'Add to Shelf',
          onPressed: _promoteQuickReadToShelf,
        ),
      ),
    );
  }

  Future<void> _commitInlineHighlight({bool clearAfter = true}) async {
    if (_isQuickRead) {
      _clearInlineSelection();
      _promptAddToShelfForAnnotations();
      return;
    }
    final pageNum = _selPageNumber;
    final db = _db ?? AppDatabaseScope.maybeOf(context);
    final text = _currentSelectedText();
    if (pageNum == null || db == null || text.isEmpty) return;

    final now = DateTime.now();
    final existing = _selExistingHighlight;
    final saved = Highlight(
      id: existing?.id ?? 'hl_${now.microsecondsSinceEpoch}',
      bookId: _book.id,
      chapterIndex: 0,
      chapterTitle: 'Page $pageNum',
      pageNumber: pageNum,
      selectedText: text,
      note: existing?.note,
      colorValue: _selColorValue,
      style: _selStyle,
      startOffset: _selStart,
      endOffset: _selEnd,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
    await db.annotations.upsertHighlight(saved);
    if (clearAfter) {
      _clearInlineSelection();
      _showReaderSnackBar(
        existing != null
            ? 'Updated highlight on Page $pageNum'
            : 'Highlighted on Page $pageNum',
      );
    } else {
      _selExistingHighlight = saved;
    }
    await _reloadAnnotations();
  }

  Future<void> _deleteInlineHighlight() async {
    final existing = _selExistingHighlight;
    final db = _db ?? AppDatabaseScope.maybeOf(context);
    if (existing == null || db == null) {
      _clearInlineSelection();
      return;
    }
    final pageNum = existing.pageNumber;
    await db.annotations.deleteHighlight(existing.id);
    _clearInlineSelection();
    await _reloadAnnotations();
    _showReaderSnackBar('Removed highlight on Page $pageNum');
  }

  Future<void> _showInlineDictionaryPopup(String text) async {
    if (text.trim().isEmpty) return;
    await DictionaryLookupSheet.show(context, query: text);
  }

  Future<void> _openTextActionSheet({
    required int pageNumber,
    required String selectedText,
    required String contextText,
    Highlight? existing,
    int? hintStart,
    int? hintEnd,
  }) async {
    final db = _db ?? AppDatabaseScope.maybeOf(context);
    if (selectedText.trim().isEmpty) return;

    final result = await TextActionSheet.show(
      context,
      book: _book,
      selectedText: selectedText,
      chapterIndex: 0,
      chapterTitle: 'Page $pageNumber',
      pageNumber: pageNumber,
      existingHighlight: existing,
      contextText: contextText,
    );
    if (result == null || db == null) return;
    if (_isQuickRead) {
      _promptAddToShelfForAnnotations();
      return;
    }
    if (result.deleted && existing != null) {
      await db.annotations.deleteHighlight(existing.id);
      _showReaderSnackBar('Removed highlight on Page $pageNumber');
    } else if (result.highlight != null) {
      final range = PdfTextHighlightHelper.findTextRange(
        contextText,
        result.highlight!.selectedText,
        hintStart: hintStart,
        hintEnd: hintEnd,
      );
      final toSave = range != null
          ? result.highlight!.copyWith(
              startOffset: range.start,
              endOffset: range.end,
            )
          : result.highlight!;
      await db.annotations.upsertHighlight(toSave);
      _showReaderSnackBar('Highlighted on Page $pageNumber');
    }
    await _reloadAnnotations();
  }

  Future<void> _saveProState(PdfBookProState next) async {
    setState(() => _proState = next);
    if (_controller.isReady) {
      _controller.invalidate();
    }
    if (_isQuickRead) return;
    final db = _db ?? AppDatabaseScope.maybeOf(context);
    await db?.settings.setJsonMap(
      PdfBookProState.storageKeyForBook(_book.id),
      next.toJson(),
    );
  }

  void _showReaderSnackBar(
    String message, {
    Duration duration = const Duration(seconds: 2),
  }) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: duration,
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(16, 0, 16, _showControls ? 132 : 34),
      ),
    );
  }

  Bookmark? get _bookmarkForCurrentPage {
    for (final b in _bookmarks) {
      if (b.pageNumber == _currentPage) return b;
    }
    return null;
  }

  Future<void> _quickToggleBookmark() async {
    if (_isQuickRead) {
      _promptAddToShelfForAnnotations();
      return;
    }
    final db = _db ?? AppDatabaseScope.maybeOf(context);
    if (db == null) return;
    final existing = _bookmarkForCurrentPage;
    if (existing != null) {
      await db.annotations.deleteBookmark(existing.id);
      await _reloadAnnotations();
      _showReaderSnackBar('Removed bookmark on Page $_currentPage');
      return;
    }

    final now = DateTime.now();
    final progress = _totalPages > 0
        ? (_currentPage / _totalPages).clamp(0.0, 1.0)
        : 0.0;
    await db.annotations.upsertBookmark(
      Bookmark(
        id: 'bm_${now.microsecondsSinceEpoch}',
        bookId: _book.id,
        title: 'Page $_currentPage',
        chapterIndex: 0,
        chapterTitle: 'Page $_currentPage',
        pageNumber: _currentPage,
        progress: progress,
        snippet: '${_book.title} · Page $_currentPage',
        createdAt: now,
      ),
    );
    await _reloadAnnotations();
    _showReaderSnackBar('Bookmarked Page $_currentPage');
  }

  Color get _pdfPageBackground => switch (_proState.colorMode) {
        PdfColorMode.amoledDark => const Color(0xFF000000),
        PdfColorMode.darkInvert => const Color(0xFF1F1E1C),
        PdfColorMode.sepia => const Color(0xFFF5EEDB),
        PdfColorMode.eyeCareGreen => const Color(0xFFCDE5CE),
        PdfColorMode.original => Colors.white,
      };

  ThemeData _resolvePdfChromeTheme(BuildContext ctx) {
    return ReaderChromeTheme.resolve(
      Theme.of(ctx),
      isDarkPage: _isDarkColorMode,
      pageBgColor: _pdfPageBackground,
    );
  }

  Future<T?> _showThemedSheet<T>({required WidgetBuilder builder}) {
    final sheetTheme = _resolvePdfChromeTheme(context);
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: sheetTheme.colorScheme.surface,
      builder: (ctx) => Theme(
        data: sheetTheme,
        child: Builder(builder: builder),
      ),
    );
  }

  Future<void> _showAnnotationsDrawer() async {
    final db = _db ?? AppDatabaseScope.maybeOf(context);
    await _showThemedSheet<void>(
      builder: (_) => AnnotationsDrawerSheet(
        book: widget.book,
        bookmarks: _bookmarks,
        highlights: _highlights,
        onJumpToLocation: (_, pageNum) {
          _jumpToPage(pageNum > 0 ? pageNum : 1);
        },
        onRenameBookmark: (updated) async {
          await db?.annotations.upsertBookmark(updated);
          await _reloadAnnotations();
        },
        onDeleteBookmark: (id) async {
          await db?.annotations.deleteBookmark(id);
          await _reloadAnnotations();
        },
        onEditHighlight: (hl) async {
          await db?.annotations.upsertHighlight(hl);
          await _reloadAnnotations();
        },
        onDeleteHighlight: (id) async {
          await db?.annotations.deleteHighlight(id);
          await _reloadAnnotations();
        },
      ),
    );
  }

  bool get _isDarkColorMode =>
      _proState.colorMode == PdfColorMode.darkInvert ||
      _proState.colorMode == PdfColorMode.amoledDark;

  void _toggleDayNight() {
    final nextMode =
        _isDarkColorMode ? PdfColorMode.original : PdfColorMode.darkInvert;
    _saveProState(_proState.copyWith(colorMode: nextMode));
  }

  // --- PDF Read Aloud (TTS) ---

  Future<List<String>> _extractSentencesForPage(int pageNumber) async {
    final doc = _document;
    if (doc == null || pageNumber < 1 || pageNumber > doc.pages.length) {
      return const [];
    }
    try {
      final pageText = await doc.pages[pageNumber - 1].loadText();
      return TtsTextProcessor.splitIntoSentences(pageText.fullText);
    } catch (_) {
      return const [];
    }
  }

  Future<List<String>> _advancePageForTts() async {
    if (_currentPage >= _totalPages) return const [];
    final next = _currentPage + 1;
    await _jumpToPage(next);
    return _extractSentencesForPage(next);
  }

  Future<void> _toggleReadAloud() async {
    if (_ttsController.isActive) {
      await _ttsController.stop();
      return;
    }
    if (_autoScrollActive) _stopAutoScroll();
    final sentences = await _extractSentencesForPage(_currentPage);
    if (sentences.isEmpty) {
      _showReaderSnackBar('No readable text found on Page $_currentPage');
      return;
    }
    setState(() => _showControls = false);
    await _ttsController.startReadingSentences(sentences);
  }

  Future<void> _showTtsStudioSheet() async {
    final db = _db ?? AppDatabaseScope.maybeOf(context);
    await _showThemedSheet<void>(
      builder: (_) => TtsControlsSheet(
        controller: _ttsController,
        onStartSpeaking: () {
          Navigator.of(context).pop();
          _toggleReadAloud();
        },
        onSettingsPersisted: (settings) async {
          await db?.settings.setJsonMap(
            TtsSettings.storageKey,
            settings.toJson(),
          );
        },
      ),
    );
  }

  // --- PDF Auto-Scroll ---

  void _toggleAutoScroll() {
    if (_autoScrollActive) {
      _stopAutoScroll();
    } else {
      if (_ttsController.isActive) _ttsController.stop();
      setState(() {
        _autoScrollActive = true;
        _autoScrollPaused = false;
        _showControls = false;
      });
      _restartAutoScrollTimer();
    }
  }

  void _restartAutoScrollTimer() {
    _autoScrollTimer?.cancel();
    final ms = (_autoScrollIntervalSecs * 1000).round().clamp(1500, 30000);
    _autoScrollTimer = Timer.periodic(Duration(milliseconds: ms), (_) {
      if (!mounted || _autoScrollPaused) return;
      if (_currentPage < _totalPages) {
        _jumpToPage(_currentPage + 1);
      } else {
        _stopAutoScroll();
      }
    });
  }

  void _stopAutoScroll() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
    if (!mounted) return;
    setState(() {
      _autoScrollActive = false;
      _autoScrollPaused = false;
    });
  }

  Future<void> _onViewerReady(
    PdfDocument document,
    PdfViewerController controller,
  ) async {
    _document = document;
    _textSearcher?.dispose();
    _textSearcher = PdfTextSearcher(controller)..addListener(_onSearchUpdate);

    final targetPage = _currentPage.clamp(1, document.pages.length);
    if (targetPage > 1) {
      await controller.goToPage(
        pageNumber: targetPage,
        anchor: PdfPageAnchor.top,
        duration: Duration.zero,
      );
    }
    _viewerReady = true;

    final tocResult = await PdfTocDetector.detectOutline(document);
    if (!mounted) return;
    setState(() {
      _currentPage = targetPage;
      _totalPages = document.pages.length;
      _outline = tocResult.nodes;
      _outlineAutoDetected = tocResult.isAutoDetected;
    });

    await _persistProgress(targetPage, document.pages.length);
    await _extractPage1CoverIfMissing(document);
  }

  /// Automatically rasterizes page 1 of a PDF to PNG if the book has no cover yet.
  Future<void> _extractPage1CoverIfMissing(PdfDocument document) async {
    final db = _db ?? AppDatabaseScope.maybeOf(context);
    if (db == null || document.pages.isEmpty) return;
    if (widget.book.coverPath != null &&
        File(widget.book.coverPath!).existsSync()) {
      return;
    }
    try {
      final page = document.pages.first;
      final rendered = await page.render(
        fullWidth: 320,
        fullHeight: (320 * (page.height / page.width)).roundToDouble(),
      );
      if (rendered == null) return;
      final uiImg = await rendered.createImage();
      final bytes = await uiImg.toByteData(format: ui.ImageByteFormat.png);
      rendered.dispose();
      uiImg.dispose();
      if (bytes == null) return;

      if (_isQuickRead) return;
      final docs = await getApplicationDocumentsDirectory();
      final coversDir = Directory(p.join(docs.path, 'covers'));
      if (!await coversDir.exists()) await coversDir.create(recursive: true);
      final coverFile = File(p.join(coversDir.path, '${_book.id}.png'));
      await coverFile.writeAsBytes(bytes.buffer.asUint8List(), flush: true);

      final existing = await db.books.findById(_book.id);
      if (existing != null && existing.coverPath == null) {
        await db.books.upsert(existing.copyWith(coverPath: coverFile.path));
      }
    } catch (_) {}
  }

  void _onSearchUpdate() {
    if (mounted) setState(() {});
  }

  Future<void> _persistProgress(int page, int total) async {
    if (_isQuickRead) return;
    final db = _db ?? AppDatabaseScope.maybeOf(context);
    if (db == null || total <= 0) return;
    await db.books.updateProgress(
      bookId: _book.id,
      progress: (page / total).clamp(0.0, 1.0),
      currentChapterIndex: 0,
      currentChapterTitle: 'Page $page of $total',
      currentPage: page,
      totalPages: total,
    );
  }

  Future<void> _loadReflowTextForPage(int pageNumber) async {
    final doc = _document;
    if (doc == null || pageNumber < 1 || pageNumber > doc.pages.length) return;
    setState(() => _loadingReflowText = true);
    try {
      final pageText = await doc.pages[pageNumber - 1].loadText();
      if (!mounted) return;
      setState(() {
        _reflowText = pageText.fullText;
        _loadingReflowText = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _reflowText = '';
        _loadingReflowText = false;
      });
    }
  }

  Future<void> _toggleReflowMode() async {
    final next = !_reflowMode;
    setState(() => _reflowMode = next);
    if (next) {
      await _loadReflowTextForPage(_currentPage);
    } else if (_controller.isReady && _currentPage >= 1) {
      await _controller.goToPage(
        pageNumber: _currentPage,
        anchor: PdfPageAnchor.top,
      );
    }
  }

  Future<PdfMarginCrop> _computeSmartAutoCrop() async {
    final doc = _document;
    if (doc == null || _currentPage < 1 || _currentPage > doc.pages.length) {
      return const PdfMarginCrop();
    }
    try {
      final page = doc.pages[_currentPage - 1];
      final text = await page.loadText();
      if (text.fragments.isEmpty) return const PdfMarginCrop();
      var minL = double.infinity;
      var minT = double.infinity;
      var maxR = 0.0;
      var maxB = 0.0;
      for (final frag in text.fragments) {
        final b = frag.bounds;
        final top = (page.height - b.top).clamp(0.0, page.height);
        final bottom = (page.height - b.bottom).clamp(0.0, page.height);
        if (b.left < minL) minL = b.left;
        if (b.right > maxR) maxR = b.right;
        if (top < minT) minT = top;
        if (bottom > maxB) maxB = bottom;
      }
      if (minL >= maxR || minT >= maxB) return const PdfMarginCrop();
      return PdfMarginCrop.fromContentBounds(
        contentBounds: Rect.fromLTRB(minL, minT, maxR, maxB),
        pageSize: Size(page.width, page.height),
      );
    } catch (_) {
      return const PdfMarginCrop();
    }
  }

  Future<void> _showCropSheet() async {
    await _showThemedSheet<void>(
      builder: (_) => PdfMarginCropSheet(
        crop: _proState.crop,
        onChanged: (nextCrop) =>
            _saveProState(_proState.copyWith(crop: nextCrop)),
        onAutoCrop: _computeSmartAutoCrop,
      ),
    );
  }

  /// Unified Moon+ Reader PDF display options sheet (Color Mode, Reflow,
  /// Margin Crop, Thumbnail Grid, and opt-in Text Selection).
  Future<void> _showDisplayOptionsSheet() async {
    await _showThemedSheet<void>(
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final theme = Theme.of(ctx);
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'PDF Display & Reading Options',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Color Theme',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final mode in PdfColorMode.values)
                      ChoiceChip(
                        label: Text(mode.label),
                        selected: _proState.colorMode == mode,
                        onSelected: (_) {
                          _saveProState(_proState.copyWith(colorMode: mode));
                          setSheetState(() {});
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.article_outlined),
                  title: const Text('PDF Reflow Mode'),
                  subtitle: const Text(
                    'Reflow PDF text with custom font size & reading themes',
                  ),
                  value: _reflowMode,
                  onChanged: (_) async {
                    Navigator.of(ctx).pop();
                    await _toggleReflowMode();
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.text_fields_rounded),
                  title: const Text('Text Selection Mode'),
                  subtitle: const Text(
                    'Turn on to copy PDF text (off for smoother scrolling)',
                  ),
                  value: _textSelectionMode,
                  onChanged: (v) {
                    setState(() => _textSelectionMode = v);
                    setSheetState(() {});
                  },
                ),
                const Divider(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _reflowMode
                            ? null
                            : () {
                                Navigator.of(ctx).pop();
                                _showCropSheet();
                              },
                        icon: const Icon(Icons.crop_rounded, size: 18),
                        label: Text(
                          _proState.crop.isActive
                              ? 'Margins (Cropped)'
                              : 'Crop Margins',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          _showThumbnailsSheet();
                        },
                        icon: const Icon(Icons.grid_view_rounded, size: 18),
                        label: const Text('Thumbnails'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _showGoToPageDialog() async {
    if (_totalPages <= 0) return;
    final target = await showDialog<int>(
      context: context,
      builder: (_) => _PdfGoToPageDialog(
        currentPage: _currentPage,
        totalPages: _totalPages,
      ),
    );
    if (target != null && mounted) {
      await _jumpToPage(target);
    }
  }

  PdfDest? _resolveOutlineNodeDest(PdfOutlineNode node) {
    if (node.dest != null) return node.dest;
    for (final child in node.children) {
      final found = _resolveOutlineNodeDest(child);
      if (found != null) return found;
    }
    return null;
  }

  Future<void> _navigateToDest(
    PdfDest? dest, {
    PdfOutlineNode? fallbackNode,
  }) async {
    final targetDest =
        dest ?? (fallbackNode != null ? _resolveOutlineNodeDest(fallbackNode) : null);
    if (targetDest == null) return;

    final maxPage = _totalPages > 0
        ? _totalPages
        : (_document?.pages.length ?? targetDest.pageNumber);
    final safePage = targetDest.pageNumber.clamp(1, maxPage > 0 ? maxPage : 1);

    _clearInlineSelection();
    if (_reflowMode) {
      await _jumpToPage(safePage);
      return;
    }

    if (safePage != _currentPage) {
      _sessionTracker.recordPageTurn(wordsOnPage: 260);
    }
    setState(() => _currentPage = safePage);

    if (_controller.isReady) {
      var navigated = false;
      try {
        navigated = await _controller.goToDest(
          targetDest,
          duration: Duration.zero,
        );
      } catch (_) {
        navigated = false;
      }
      if (!navigated) {
        await _controller.goToPage(
          pageNumber: safePage,
          anchor: PdfPageAnchor.top,
          duration: Duration.zero,
        );
      }
    }
    await _persistProgress(safePage, _totalPages);
  }

  Future<void> _handlePdfLinkTap(PdfLink link) async {
    if (link.dest != null) {
      await _navigateToDest(link.dest);
      return;
    }
    if (link.url != null) {
      await launchUrl(link.url!, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _showOutlineSheet() async {
    await _showThemedSheet<void>(
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        maxChildSize: 0.9,
        builder: (_, scrollCtrl) {
          if (_outline.isEmpty) {
            return const Center(child: Text('This PDF has no outline/TOC.'));
          }
          final flat = <(PdfOutlineNode node, int depth)>[];
          void walk(List<PdfOutlineNode> nodes, int depth) {
            for (final n in nodes) {
              flat.add((n, depth));
              walk(n.children, depth + 1);
            }
          }

          walk(_outline, 0);

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Table of Contents (${flat.length})',
                        style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                    if (_outlineAutoDetected)
                      Chip(
                        label: const Text('Detected'),
                        visualDensity: VisualDensity.compact,
                        labelStyle: Theme.of(ctx).textTheme.labelSmall,
                      ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.builder(
                  controller: scrollCtrl,
                  itemCount: flat.length,
                  itemBuilder: (_, idx) {
                    final (node, depth) = flat[idx];
                    final resolvedDest = _resolveOutlineNodeDest(node);
                    final destPage = resolvedDest?.pageNumber;
                    final isCurrent = destPage == _currentPage;
                    return ListTile(
                      contentPadding: EdgeInsets.fromLTRB(
                        20.0 + depth * 16,
                        0,
                        20,
                        0,
                      ),
                      title: Text(
                        node.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight:
                              isCurrent ? FontWeight.w700 : FontWeight.normal,
                          color: isCurrent
                              ? Theme.of(ctx).colorScheme.primary
                              : null,
                        ),
                      ),
                      trailing: destPage != null ? Text('p.$destPage') : null,
                      onTap: () {
                        Navigator.of(ctx).pop();
                        unawaited(
                          _navigateToDest(resolvedDest, fallbackNode: node),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showThumbnailsSheet() async {
    final docRef = _documentRef;
    if (docRef == null || _totalPages <= 0) return;

    var bookmarkedOnly = false;
    final bookmarkedPages = _bookmarks.map((b) => b.pageNumber).toSet();

    await _showThemedSheet<void>(
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final pageNumbers = [
            for (var pNum = 1; pNum <= _totalPages; pNum++)
              if (!bookmarkedOnly || bookmarkedPages.contains(pNum)) pNum,
          ];

          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.72,
            maxChildSize: 0.92,
            builder: (_, scrollCtrl) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 16, 8),
                  child: Row(
                    children: [
                      Text(
                        'Pages ($_totalPages)',
                        style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const Spacer(),
                      if (bookmarkedPages.isNotEmpty)
                        FilterChip(
                          label: Text('Bookmarked (${bookmarkedPages.length})'),
                          selected: bookmarkedOnly,
                          onSelected: (v) =>
                              setSheetState(() => bookmarkedOnly = v),
                        ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: GridView.builder(
                    controller: scrollCtrl,
                    padding: const EdgeInsets.all(14),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 12,
                      childAspectRatio: 0.68,
                    ),
                    itemCount: pageNumbers.length,
                    itemBuilder: (_, idx) {
                      final pageNum = pageNumbers[idx];
                      final selected = pageNum == _currentPage;
                      final hasBookmark = bookmarkedPages.contains(pageNum);
                      return InkWell(
                        onTap: () {
                          Navigator.of(ctx).pop();
                          _jumpToPage(pageNum);
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: selected
                                  ? Theme.of(ctx).colorScheme.primary
                                  : Theme.of(ctx).colorScheme.outlineVariant,
                              width: selected ? 2.2 : 1,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Stack(
                            children: [
                              Column(
                                children: [
                                  Expanded(
                                    child: PdfPageView(
                                      document: _document,
                                      pageNumber: pageNum,
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 4,
                                    ),
                                    child: Text(
                                      '$pageNum',
                                      style: Theme.of(ctx).textTheme.labelSmall,
                                    ),
                                  ),
                                ],
                              ),
                              if (hasBookmark)
                                Positioned(
                                  top: 4,
                                  right: 4,
                                  child: Icon(
                                    Icons.bookmark_rounded,
                                    size: 18,
                                    color: Theme.of(ctx).colorScheme.primary,
                                  ),
                                ),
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
        },
      ),
    );
  }

  Future<void> _jumpToPage(int pageNumber) async {
    final safe = pageNumber.clamp(1, _totalPages > 0 ? _totalPages : 1);
    if (safe != _currentPage) {
      _sessionTracker.recordPageTurn(wordsOnPage: 260);
    }
    _clearInlineSelection();
    setState(() => _currentPage = safe);
    if (_reflowMode) {
      await _loadReflowTextForPage(safe);
    } else if (_controller.isReady) {
      await _controller.goToPage(
        pageNumber: safe,
        anchor: PdfPageAnchor.top,
        duration: Duration.zero,
      );
    }
    await _persistProgress(safe, _totalPages);
  }

  Widget _buildPdfViewer() {
    final searcher = _textSearcher;
    final crop = _proState.crop.forPage(_currentPage);
    final hScale = (1.0 / (1.0 - crop.left - crop.right).clamp(0.4, 1.0));
    final vScale = (1.0 / (1.0 - crop.top - crop.bottom).clamp(0.4, 1.0));
    final cropScale = hScale > vScale ? hScale : vScale;

    final viewer = widget.pdfViewerOverride ??
        PdfViewer.file(
          widget.book.filePath,
          controller: _controller,
          initialPageNumber: _initialPageNumber,
          params: PdfViewerParams(
        // Keep text selection opt-in so Flutter's SelectionArea never hijacks
        // vertical scroll / pan gestures from InteractiveViewer.
        enableTextSelection: _textSelectionMode,
        panEnabled: true,
        scaleEnabled: true,
        panAxis: PanAxis.free,
        linkHandlerParams: PdfLinkHandlerParams(onLinkTap: _handlePdfLinkTap),
        onViewerReady: (document, controller) {
          _documentRef = controller.documentRef;
          _onViewerReady(document, controller);
        },
        onPageChanged: (pageNumber) {
          if (pageNumber == null || !_viewerReady) return;
          if (pageNumber != _currentPage) {
            _sessionTracker.recordPageTurn(wordsOnPage: 260);
          }
          setState(() => _currentPage = pageNumber);
          _persistProgress(pageNumber, _totalPages);
        },
        pagePaintCallbacks: [
          if (searcher != null) searcher.pageTextMatchPaintCallback,
          _paintPdfHighlights,
        ],
        pageOverlaysBuilder: (context, pageRect, page) {
          final pageAnn = _proState.annotationsForPage(page.pageNumber);
          if (pageAnn.isEmpty) return const [];
          return [
            PdfPageAnnotationOverlay(
              pageSize: pageRect.size,
              annotations: pageAnn,
              activeTool: PdfAnnotationTool.none,
              activeColor: const Color(0xFFF59E0B),
              strokeWidth: 3.0,
              onChanged: (nextPageAnn) => _saveProState(
                _proState.withPageAnnotations(page.pageNumber, nextPageAnn),
              ),
              onTapNoteOrTextBox: (_, {existing}) {},
              onTapFormField: (_, {existing}) {},
            ),
          ];
        },
        viewerOverlayBuilder: (context, size, handleLinkTap) {
          final overlays = <Widget>[
            // Unified tap & long-press surface ABOVE pdfrx's linkHandlingOverlay
            // (no drag/scale recognizers so scrolling & zoom stay 100% native).
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTapUp: (details) =>
                  _handleViewerTap(details.localPosition, handleLinkTap),
              onLongPressStart: (details) =>
                  _handleViewerLongPress(details.localPosition),
              child: const SizedBox.expand(),
            ),
          ];

          final selPageNum = _selPageNumber;
          if (selPageNum != null) {
            final entry = _livePageEntry(selPageNum);
            final pageText = _pageTextCache[selPageNum];
            if (entry != null &&
                pageText != null &&
                entry.pageRect.overlaps(Offset.zero & size)) {
              final page = entry.page;
              final pageRect = entry.pageRect;
              final liveRects = _liveSelectionRects(pageText);
              if (liveRects.isNotEmpty) {
                final firstRect = liveRects.first.toRect(
                  page: page,
                  scaledPageSize: pageRect.size,
                );
                final lastRect = liveRects.last.toRect(
                  page: page,
                  scaledPageSize: pageRect.size,
                );

                final nextBounds = Rect.fromLTRB(
                  pageRect.left + firstRect.left,
                  pageRect.top + firstRect.top,
                  pageRect.left + lastRect.right,
                  pageRect.top + lastRect.bottom,
                );
                if (_selViewportBounds == null ||
                    (_selViewportBounds!.top - nextBounds.top).abs() > 2.0 ||
                    (_selViewportBounds!.bottom - nextBounds.bottom).abs() >
                        2.0 ||
                    (_selViewportBounds!.left - nextBounds.left).abs() > 2.0) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && _selPageNumber == selPageNum) {
                      setState(() => _selViewportBounds = nextBounds);
                    }
                  });
                }

                // Compensate handle blue in dark-invert mode so handles stay crisp sky-blue.
                final handleBlue = _isDarkColorMode
                    ? const Color(0xFFDF6F18)
                    : const Color(0xFF2196F3);

                overlays.addAll([
                  // Draggable Start handle pin (placed above linkHandlingOverlay!)
                  Positioned(
                    left: (pageRect.left +
                            firstRect.left -
                            SelectionHandlePin.hitWidth * 0.5)
                        .clamp(0.0, size.width - SelectionHandlePin.hitWidth),
                    top: (pageRect.top + firstRect.bottom - 2.0)
                        .clamp(0.0, size.height - SelectionHandlePin.hitHeight),
                    child: SelectionHandlePin(
                      key: const ValueKey('pdf_sel_handle_start'),
                      isStart: true,
                      color: handleBlue,
                      onPanStart: (_) {
                        _activeHandleDragPos =
                            Offset(firstRect.left, firstRect.bottom + 8);
                      },
                      onPanUpdate: (d) => _dragPdfSelectionHandle(
                        page: page,
                        pageRectSize: pageRect.size,
                        isStart: true,
                        delta: d.delta,
                      ),
                      onPanEnd: (_) => _activeHandleDragPos = null,
                    ),
                  ),
                  // Draggable End handle pin
                  Positioned(
                    left: (pageRect.left +
                            lastRect.right -
                            SelectionHandlePin.hitWidth * 0.5)
                        .clamp(0.0, size.width - SelectionHandlePin.hitWidth),
                    top: (pageRect.top + lastRect.bottom - 2.0)
                        .clamp(0.0, size.height - SelectionHandlePin.hitHeight),
                    child: SelectionHandlePin(
                      key: const ValueKey('pdf_sel_handle_end'),
                      isStart: false,
                      color: handleBlue,
                      onPanStart: (_) {
                        _activeHandleDragPos =
                            Offset(lastRect.right, lastRect.bottom + 8);
                      },
                      onPanUpdate: (d) => _dragPdfSelectionHandle(
                        page: page,
                        pageRectSize: pageRect.size,
                        isStart: false,
                        delta: d.delta,
                      ),
                      onPanEnd: (_) => _activeHandleDragPos = null,
                    ),
                  ),
                ]);
              }
            }
          }

          return overlays;
        },
      ),
    );

    // Always keep the exact same widget tree depth around PdfViewer so toggling
    // Day/Night color filters or Margin Crop NEVER unmounts PdfViewer or detaches
    // `_controller` (which previously reset to page 1 and broke page jumping).
    const identityFilter = ColorFilter.mode(Colors.transparent, BlendMode.dst);
    final effectiveCropScale =
        _proState.crop.isActive ? cropScale.clamp(1.0, 2.0) : 1.0;
    final effectiveAlignX = _proState.crop.isActive
        ? (crop.left - crop.right).clamp(-0.6, 0.6)
        : 0.0;
    final effectiveAlignY = _proState.crop.isActive
        ? (crop.top - crop.bottom).clamp(-0.6, 0.6)
        : 0.0;

    return ColorFiltered(
      key: const ValueKey('pdf_color_filter_wrapper'),
      colorFilter: _proState.colorMode.colorFilter ?? identityFilter,
      child: ClipRect(
        key: const ValueKey('pdf_crop_clip_wrapper'),
        child: Transform.scale(
          scale: effectiveCropScale,
          alignment: Alignment(effectiveAlignX, effectiveAlignY),
          child: viewer,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final searcher = _textSearcher;
    final pageBg = _pdfPageBackground;
    final theme = _resolvePdfChromeTheme(context);
    final topInset = MediaQuery.paddingOf(context).top;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final progress =
        _totalPages > 0 ? (_currentPage / _totalPages).clamp(0.0, 1.0) : 0.0;
    final pctValue = progress * 100.0;
    final pctStr = pctValue > 0.0 && pctValue < 10.0
        ? '${pctValue.toStringAsFixed(1)}%'
        : '${pctValue.round()}%';
    final isBookmarked = _bookmarkForCurrentPage != null;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ReaderChromeTheme.overlayStyle(isDarkPage: _isDarkColorMode),
      child: Theme(
        data: theme,
        child: Scaffold(
          backgroundColor: pageBg,
          body: Stack(
            fit: StackFit.expand,
            children: [
              // Full-bleed PDF / Reflow reading surface + edge-to-edge fullscreen mini-bar
              Column(
                children: [
                  if (_showSearchBar && !_reflowMode)
                    Material(
                      elevation: 2,
                      color: theme.colorScheme.surface,
                      child: SafeArea(
                        bottom: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _searchController,
                                  autofocus: true,
                                  onSubmitted: (q) =>
                                      searcher?.startTextSearch(q),
                                  decoration: const InputDecoration(
                                    hintText: 'Search inside PDF...',
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              if (searcher != null &&
                                  searcher.matches.isNotEmpty)
                                Text(
                                  '${(searcher.currentIndex ?? 0) + 1}/${searcher.matches.length}',
                                  style: theme.textTheme.labelMedium,
                                ),
                              IconButton(
                                onPressed: searcher?.goToPrevMatch,
                                icon: const Icon(Icons.keyboard_arrow_up),
                              ),
                              IconButton(
                                onPressed: searcher?.goToNextMatch,
                                icon: const Icon(Icons.keyboard_arrow_down),
                              ),
                              IconButton(
                                tooltip: 'Close search',
                                onPressed: () {
                                  searcher?.resetTextSearch();
                                  setState(() => _showSearchBar = false);
                                },
                                icon: const Icon(Icons.close_rounded),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else
                    SizedBox(height: topInset),
                  Expanded(
                    child: IndexedStack(
                      index: _reflowMode ? 1 : 0,
                      children: [
                        _buildPdfViewer(),
                        GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onTap: () =>
                              setState(() => _showControls = !_showControls),
                          child: PdfReflowView(
                            pageNumber: _currentPage,
                            totalPages: _totalPages,
                            extractedText: _reflowText,
                            loading: _loadingReflowText,
                            onPrevPage: _currentPage > 1
                                ? () => _jumpToPage(_currentPage - 1)
                                : null,
                            onNextPage: _currentPage < _totalPages
                                ? () => _jumpToPage(_currentPage + 1)
                                : null,
                            onTextSelected: (txt) => _openTextActionSheet(
                              pageNumber: _currentPage,
                              selectedText: txt,
                              contextText: _reflowText,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Fullscreen bottom mini status bar extending cleanly to bottom edge
                  if (_totalPages > 0)
                    ColoredBox(
                      color: theme.colorScheme.surface.withValues(alpha: 0.94),
                      child: SafeArea(
                        top: false,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              height: 2,
                              child: LinearProgressIndicator(
                                value: progress,
                                color: theme.colorScheme.primary.withValues(
                                  alpha: _isDarkColorMode ? 0.56 : 0.72,
                                ),
                                backgroundColor: theme.colorScheme.onSurface
                                    .withValues(alpha: 0.10),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 5),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      widget.book.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style:
                                          theme.textTheme.labelSmall?.copyWith(
                                        color:
                                            theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    '$_currentPage/$_totalPages  ·  $pctStr',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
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

              // Thin vertical-only brightness edge strips (honors left/right edge config)
              Positioned.fill(
                child: ReaderBrightnessEdgeStrips(
                  config: _controlsConfig,
                  enabled: _selPageNumber == null && !_showSearchBar,
                  onTap: () => setState(() => _showControls = !_showControls),
                  onBrightnessChanged: _updateSoftwareBrightness,
                  onOpenSettings: _showControlsSheet,
                ),
              ),

              // Ultra-dim software brightness veil matching the reflowable reader
              Positioned.fill(
                child: SoftwareDimmerOverlay(
                  brightness: _controlsConfig.softwareBrightness,
                ),
              ),

              // Folded-paper dog-ear bookmark indicator when current PDF page is bookmarked
              if (isBookmarked)
                Positioned(
                  top: topInset,
                  right: 0,
                  child: IgnorePointer(
                    child: CustomPaint(
                      key: const ValueKey('pdf_dog_ear_bookmark'),
                      size: const Size(44, 44),
                      painter: _PdfDogEarPainter(
                        accentColor: theme.colorScheme.primary,
                        paperColor: pageBg,
                      ),
                    ),
                  ),
                ),

              // Top Overlay Bar extending edge-to-edge behind status bar
              if (_showControls && !_showSearchBar)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: Material(
                    color: theme.colorScheme.surface.withValues(alpha: 0.97),
                    elevation: 2,
                    child: SafeArea(
                      top: true,
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                      children: [
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.arrow_back),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _book.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (_isQuickRead)
                                Text(
                                  _totalPages > 0
                                      ? 'Quick Read · Page $_currentPage of $_totalPages'
                                      : 'Quick Read · Not on Shelf',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                )
                              else if (_totalPages > 0)
                                Text(
                                  'Page $_currentPage of $_totalPages',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (_isQuickRead)
                          TextButton.icon(
                            key: const ValueKey('quick_read_add_to_shelf_button'),
                            onPressed: _promotingToShelf
                                ? null
                                : _promoteQuickReadToShelf,
                            icon: const Icon(
                              Icons.library_add_outlined,
                              size: 18,
                            ),
                            label: const Text('Add to Shelf'),
                          ),
                        IconButton(
                          tooltip: _reflowMode
                              ? 'Exit Reflow Mode'
                              : 'PDF Reflow Mode',
                          color:
                              _reflowMode ? theme.colorScheme.primary : null,
                          onPressed: _toggleReflowMode,
                          icon: const Icon(Icons.article_outlined),
                        ),
                        PopupMenuButton<String>(
                          tooltip: 'More PDF options',
                          icon: const Icon(Icons.more_vert_rounded),
                          onSelected: (action) {
                            switch (action) {
                              case 'search':
                                setState(() {
                                  _showSearchBar = !_showSearchBar;
                                  if (_showSearchBar) _reflowMode = false;
                                });
                              case 'crop':
                                if (!_reflowMode) _showCropSheet();
                              case 'thumbs':
                                _showThumbnailsSheet();
                              case 'display':
                                _showDisplayOptionsSheet();
                              case 'select_text':
                                setState(() =>
                                    _textSelectionMode = !_textSelectionMode);
                                _showReaderSnackBar(
                                  _textSelectionMode
                                      ? 'Text selection ON (turn off for smoother scrolling)'
                                      : 'Text selection OFF',
                                );
                              case 'goto':
                                _showGoToPageDialog();
                            }
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 'search',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.search_rounded),
                                title: Text('Search Text'),
                              ),
                            ),
                            const PopupMenuItem(
                              value: 'crop',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.crop_rounded),
                                title: Text('Crop Margins'),
                              ),
                            ),
                            const PopupMenuItem(
                              value: 'thumbs',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.grid_view_rounded),
                                title: Text('Thumbnail Grid'),
                              ),
                            ),
                            const PopupMenuItem(
                              value: 'display',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.palette_outlined),
                                title: Text('PDF Color Mode & Options'),
                              ),
                            ),
                            PopupMenuItem(
                              value: 'select_text',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  _textSelectionMode
                                      ? Icons.check_box
                                      : Icons.text_fields_rounded,
                                ),
                                title: Text(
                                  _textSelectionMode
                                      ? 'Disable Text Selection'
                                      : 'Enable Text Selection',
                                ),
                              ),
                            ),
                            const PopupMenuItem(
                              value: 'goto',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.swap_horiz_rounded),
                                title: Text('Go to Page'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              ),

            // Floating Right-Edge Quick Pill (Crop & Search)
            if (_showControls && !_showSearchBar)
              Positioned(
                top: topInset + 64,
                right: 10,
                child: Material(
                  color: theme.colorScheme.surface.withValues(alpha: 0.92),
                  elevation: 3,
                  borderRadius: BorderRadius.circular(24),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 6,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Crop Margins',
                          style: IconButton.styleFrom(
                            backgroundColor:
                                theme.colorScheme.secondaryContainer,
                            foregroundColor:
                                theme.colorScheme.onSecondaryContainer,
                            minimumSize: const Size(38, 38),
                            padding: EdgeInsets.zero,
                          ),
                          onPressed: _reflowMode ? null : _showCropSheet,
                          icon: const Icon(Icons.crop_rounded, size: 20),
                        ),
                        const SizedBox(height: 6),
                        IconButton(
                          tooltip: 'Search inside PDF',
                          style: IconButton.styleFrom(
                            backgroundColor:
                                theme.colorScheme.tertiaryContainer,
                            foregroundColor:
                                theme.colorScheme.onTertiaryContainer,
                            minimumSize: const Size(38, 38),
                            padding: EdgeInsets.zero,
                          ),
                          onPressed: _reflowMode
                              ? null
                              : () => setState(() => _showSearchBar = true),
                          icon: const Icon(Icons.search_rounded, size: 20),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // Unified Bottom Overlay Bar extending edge-to-edge behind system gesture bar
            if (_showControls)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Material(
                  color: theme.colorScheme.surface.withValues(alpha: 0.98),
                  elevation: 6,
                  child: SafeArea(
                    top: false,
                    bottom: true,
                    child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_totalPages > 0)
                        ColoredBox(
                          color: theme.colorScheme.surfaceContainerLow
                              .withValues(alpha: 0.7),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 2,
                            ),
                            child: Row(
                              children: [
                                IconButton(
                                  tooltip: 'Previous page',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _currentPage > 1
                                      ? () => _jumpToPage(_currentPage - 1)
                                      : null,
                                  icon: const Icon(Icons.chevron_left_rounded),
                                ),
                                Expanded(
                                  child: Slider(
                                    value: _currentPage.toDouble().clamp(
                                          1.0,
                                          _totalPages.toDouble(),
                                        ),
                                    min: 1,
                                    max: _totalPages > 1
                                        ? _totalPages.toDouble()
                                        : 1.0,
                                    onChanged: _totalPages > 1
                                        ? (v) => _jumpToPage(v.round())
                                        : null,
                                  ),
                                ),
                                InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: _showGoToPageDialog,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 4,
                                    ),
                                    child: Text(
                                      '$_currentPage/$_totalPages',
                                      style:
                                          theme.textTheme.labelMedium?.copyWith(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Next page',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _currentPage < _totalPages
                                      ? () => _jumpToPage(_currentPage + 1)
                                      : null,
                                  icon: const Icon(Icons.chevron_right_rounded),
                                ),
                              ],
                            ),
                          ),
                        ),
                      Divider(
                        height: 1,
                        thickness: 1,
                        color: theme.colorScheme.outlineVariant
                            .withValues(alpha: 0.45),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 4,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            IconButton(
                              key: const ValueKey('pdf_display_button'),
                              tooltip: 'PDF Display & Reading Options',
                              onPressed: _showDisplayOptionsSheet,
                              icon: const Icon(Icons.tune_rounded),
                            ),
                            IconButton(
                              key: const ValueKey('pdf_day_night_button'),
                              tooltip: 'Day / Night toggle',
                              onPressed: _toggleDayNight,
                              icon: Icon(
                                _isDarkColorMode
                                    ? Icons.light_mode_outlined
                                    : Icons.dark_mode_outlined,
                              ),
                            ),
                            IconButton(
                              key: const ValueKey('pdf_tts_button'),
                              tooltip: 'Read Aloud (TTS)',
                              color: _ttsController.isActive
                                  ? theme.colorScheme.primary
                                  : null,
                              onPressed: _showTtsStudioSheet,
                              icon: const Icon(Icons.volume_up_outlined),
                            ),
                            IconButton(
                              key: const ValueKey('pdf_autoscroll_button'),
                              tooltip: _autoScrollActive
                                  ? 'Stop Auto-Scroll'
                                  : 'Start Auto-Scroll',
                              color: _autoScrollActive
                                  ? theme.colorScheme.primary
                                  : null,
                              onPressed: _toggleAutoScroll,
                              icon: const Icon(Icons.unfold_more_rounded),
                            ),
                            IconButton(
                              key: const ValueKey('pdf_toc_button'),
                              tooltip: 'Table of Contents',
                              onPressed: _showOutlineSheet,
                              icon:
                                  const Icon(Icons.format_list_bulleted_rounded),
                            ),
                            IconButton(
                              key: const ValueKey('pdf_bookmark_toggle'),
                              tooltip: isBookmarked
                                  ? 'Remove bookmark'
                                  : 'Bookmark page',
                              onPressed: _quickToggleBookmark,
                              icon: Icon(
                                isBookmarked
                                    ? Icons.bookmark_rounded
                                    : Icons.bookmark_border_rounded,
                                color: isBookmarked
                                    ? theme.colorScheme.primary
                                    : null,
                              ),
                            ),
                            IconButton(
                              key: const ValueKey('pdf_annotations_button'),
                              tooltip: 'Bookmarks & Notes',
                              onPressed: _showAnnotationsDrawer,
                              icon: const Icon(Icons.bookmarks_outlined),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              ),

            // Floating Auto-Scroll control bar when active in fullscreen
            if (_autoScrollActive && !_showControls)
              Positioned(
                left: 16,
                right: 16,
                bottom: bottomInset + 34,
                child: Material(
                  color: theme.colorScheme.surfaceContainerHigh
                      .withValues(alpha: 0.95),
                  elevation: 4,
                  borderRadius: BorderRadius.circular(999),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: _autoScrollPaused ? 'Resume' : 'Pause',
                          onPressed: () => setState(
                            () => _autoScrollPaused = !_autoScrollPaused,
                          ),
                          icon: Icon(
                            _autoScrollPaused
                                ? Icons.play_arrow_rounded
                                : Icons.pause_rounded,
                          ),
                        ),
                        Expanded(
                          child: Slider(
                            value: _autoScrollIntervalSecs,
                            min: 2.0,
                            max: 20.0,
                            onChanged: (v) {
                              setState(() => _autoScrollIntervalSecs = v);
                              _restartAutoScrollTimer();
                            },
                          ),
                        ),
                        Text(
                          '${_autoScrollIntervalSecs.round()}s/pg',
                          style: theme.textTheme.labelSmall,
                        ),
                        IconButton(
                          tooltip: 'Stop Auto-Scroll',
                          onPressed: _stopAutoScroll,
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // Floating TTS mini-bar when Read Aloud is active in fullscreen
            if (_ttsController.isActive && !_showControls)
              Positioned(
                left: 14,
                right: 14,
                bottom: bottomInset + 34,
                child: TtsFloatingMiniBar(
                  controller: _ttsController,
                  onOpenStudio: _showTtsStudioSheet,
                ),
              ),

            // Moon+ Reader 3-row floating inline highlight toolbar (outside ColorFiltered!)
            if (_selPageNumber != null && !_reflowMode)
              Positioned.fill(
                child: LayoutBuilder(
                builder: (context, constraints) {
                  final vw = constraints.maxWidth;
                  final vh = constraints.maxHeight;
                  final pad = MediaQuery.paddingOf(context);
                  const tw = InlineHighlightToolbar.preferredWidth;
                  const th = InlineHighlightToolbar.preferredHeight;
                  final bounds = _selViewportBounds;

                  final minTop = pad.top + 10.0;
                  final maxTop =
                      (vh - pad.bottom - th - 14.0).clamp(minTop, vh);

                  double left = ((vw - tw) / 2).clamp(10.0, (vw - tw - 10.0).clamp(10.0, vw));
                  double top = minTop + 12.0;
                  if (bounds != null) {
                    left = (bounds.center.dx - tw / 2)
                        .clamp(10.0, (vw - tw - 10.0).clamp(10.0, vw));
                    final aboveTop = bounds.top - th - 16.0;
                    if (aboveTop >= minTop) {
                      top = aboveTop;
                    } else {
                      top = (bounds.bottom + 42.0).clamp(minTop, maxTop);
                    }
                  }

                  return Stack(
                    children: [
                      Positioned(
                        left: left,
                        top: top,
                        child: InlineHighlightToolbar(
                          selectedColorValue: _selColorValue,
                          selectedStyle: _selStyle,
                          isEditingExisting: _selExistingHighlight != null,
                          onStyleSelected: (style) {
                            setState(() => _selStyle = style);
                            if (_controller.isReady) _controller.invalidate();
                            if (_selExistingHighlight != null) {
                              unawaited(
                                _commitInlineHighlight(clearAfter: false),
                              );
                            }
                          },
                          onColorSelected: (colorVal) {
                            setState(() => _selColorValue = colorVal);
                            unawaited(
                              _commitInlineHighlight(clearAfter: true),
                            );
                          },
                          onCopy: () {
                            final txt = _currentSelectedText();
                            if (txt.isNotEmpty) {
                              Clipboard.setData(ClipboardData(text: txt));
                              _showReaderSnackBar('Copied to clipboard');
                            }
                            _clearInlineSelection();
                          },
                          onHighlight: () => _commitInlineHighlight(),
                          onNote: () {
                            final pageNum = _selPageNumber!;
                            final txt = _currentSelectedText();
                            final ctxText =
                                _pageTextCache[pageNum]?.fullText ?? txt;
                            final existing = _selExistingHighlight;
                            final hStart = _selStart;
                            final hEnd = _selEnd;
                            _clearInlineSelection();
                            _openTextActionSheet(
                              pageNumber: pageNum,
                              selectedText: txt,
                              contextText: ctxText,
                              existing: existing,
                              hintStart: hStart,
                              hintEnd: hEnd,
                            );
                          },
                          onDictionary: () {
                            final txt = _currentSelectedText();
                            _showInlineDictionaryPopup(txt);
                          },
                          onMore: () {
                            final pageNum = _selPageNumber!;
                            final txt = _currentSelectedText();
                            final ctxText =
                                _pageTextCache[pageNum]?.fullText ?? txt;
                            final existing = _selExistingHighlight;
                            final hStart = _selStart;
                            final hEnd = _selEnd;
                            _clearInlineSelection();
                            _openTextActionSheet(
                              pageNumber: pageNum,
                              selectedText: txt,
                              contextText: ctxText,
                              existing: existing,
                              hintStart: hStart,
                              hintEnd: hEnd,
                            );
                          },
                          onShare: () {
                            final txt = _currentSelectedText();
                            _clearInlineSelection();
                            if (txt.isNotEmpty) {
                              QuoteCardSheet.show(
                                context,
                                quoteText: txt,
                                bookTitle: widget.book.title,
                                author: widget.book.author,
                              );
                            }
                          },
                          onDelete: _deleteInlineHighlight,
                        ),
                      ),
                    ],
                  );
                },
              ),
              ),

            // First-open Tap-Zone & Gesture Guide Overlay
            if (_showGestureGuide)
              Positioned.fill(
                child: ReaderTapZoneOverlay(
                  config: _controlsConfig,
                  isPaginated: false,
                  onDismiss: _dismissGestureGuide,
                ),
              ),
          ],
        ),
      ),
      ),
    );
  }
}

class _PdfDogEarPainter extends CustomPainter {
  const _PdfDogEarPainter({
    required this.accentColor,
    required this.paperColor,
  });

  final Color accentColor;
  final Color paperColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final isDark = paperColor.computeLuminance() < 0.35;

    final underCorner = Path()
      ..moveTo(0, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(
      underCorner,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            Color.lerp(accentColor, Colors.black, 0.14)!,
            accentColor,
          ],
        ).createShader(Offset.zero & size),
    );

    final flap = Path()
      ..moveTo(0, 0)
      ..quadraticBezierTo(w * 0.04, h * 0.46, w * 0.14, h * 0.86)
      ..quadraticBezierTo(w * 0.54, h * 0.96, w, h)
      ..close();

    canvas.save();
    canvas.translate(-1.5, 3.0);
    canvas.drawPath(
      flap,
      Paint()
        ..color = Colors.black.withValues(alpha: isDark ? 0.48 : 0.22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.0),
    );
    canvas.restore();

    canvas.drawPath(
      flap,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: isDark
              ? [
                  Color.lerp(paperColor, Colors.white, 0.26)!,
                  Color.lerp(paperColor, Colors.white, 0.16)!,
                  Color.lerp(paperColor, Colors.white, 0.10)!,
                ]
              : [
                  Color.lerp(paperColor, Colors.black, 0.15)!,
                  Color.lerp(paperColor, Colors.white, 0.28)!,
                  Color.lerp(paperColor, Colors.black, 0.06)!,
                ],
          stops: const [0.0, 0.52, 1.0],
        ).createShader(Offset.zero & size),
    );

    canvas.drawLine(
      Offset.zero,
      Offset(w, h),
      Paint()
        ..strokeWidth = 1.0
        ..color = Colors.black.withValues(alpha: isDark ? 0.40 : 0.16),
    );
  }

  @override
  bool shouldRepaint(covariant _PdfDogEarPainter oldDelegate) =>
      oldDelegate.accentColor != accentColor ||
      oldDelegate.paperColor != paperColor;
}

class _PdfGoToPageDialog extends StatefulWidget {
  const _PdfGoToPageDialog({
    required this.currentPage,
    required this.totalPages,
  });

  final int currentPage;
  final int totalPages;

  @override
  State<_PdfGoToPageDialog> createState() => _PdfGoToPageDialogState();
}

class _PdfGoToPageDialogState extends State<_PdfGoToPageDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: '${widget.currentPage}');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.of(context).pop(int.tryParse(_ctrl.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Go to Page'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: 'Page number (1–${widget.totalPages})',
          border: const OutlineInputBorder(),
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Go'),
        ),
      ],
    );
  }
}
