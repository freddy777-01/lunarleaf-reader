import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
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
import '../engines/chapter_paginator.dart';
import '../engines/document_engine_factory.dart';
import '../engines/parsed_document.dart';
import '../models/reader_controls_config.dart';
import '../models/reader_settings.dart';
import '../models/tts_autoscroll_models.dart';
import '../services/hardware_controls_channel.dart';
import '../services/quick_read_service.dart';
import '../services/tts_controller.dart';
import '../../stats/services/reading_session_tracker.dart';
import 'widgets/auto_scroll_overlay.dart';
import 'widgets/continuous_chapter_scroll_view.dart';
import 'widgets/mini_status_bar.dart';
import 'widgets/page_turn_view.dart';
import 'widgets/paper_texture_painter.dart';
import 'widgets/reader_chrome_theme.dart';
import 'widgets/reader_controls_sheet.dart';
import 'widgets/reader_gesture_layer.dart';
import 'widgets/reader_image_viewer.dart';
import 'widgets/reader_visual_settings_sheet.dart';
import 'widgets/tts_controls_sheet.dart';

class _ReaderPosition {
  const _ReaderPosition({required this.chapterIndex, required this.pageIndex});
  final int chapterIndex;
  final int pageIndex;
}

class _ReflowableInlineSelection {
  const _ReflowableInlineSelection({
    required this.blockText,
    required this.start,
    required this.end,
    required this.colorValue,
    required this.style,
    this.existingHighlight,
  });

  final String blockText;
  final int start;
  final int end;
  final int colorValue;
  final HighlightStyle style;
  final Highlight? existingHighlight;

  String get selectedText {
    if (blockText.isEmpty) return '';
    final s = start.clamp(0, blockText.length);
    final e = end.clamp(s, blockText.length);
    return blockText.substring(s, e).trim();
  }

  _ReflowableInlineSelection copyWith({
    int? start,
    int? end,
    int? colorValue,
    HighlightStyle? style,
    Highlight? existingHighlight,
  }) {
    return _ReflowableInlineSelection(
      blockText: blockText,
      start: start ?? this.start,
      end: end ?? this.end,
      colorValue: colorValue ?? this.colorValue,
      style: style ?? this.style,
      existingHighlight: existingHighlight ?? this.existingHighlight,
    );
  }
}

typedef _ReflowableHighlightTapCallback = void Function(
  Highlight highlight,
  String blockText,
  int start,
  int end,
  GlobalKey textKey,
  int indentLen,
);

typedef _ReflowableInlineSelectStartCallback = void Function(
  String blockText,
  int start,
  int end,
  GlobalKey textKey,
  int indentLen,
);

class _ActiveSectionInfo {
  const _ActiveSectionInfo({
    required this.title,
    required this.pageNumber,
    required this.totalPages,
    required this.sectionStartPage,
    required this.sectionEndPage,
    this.prevSectionTitle,
    this.nextSectionTitle,
  });

  final String title;
  final int pageNumber;
  final int totalPages;
  final int sectionStartPage;
  final int sectionEndPage;
  final String? prevSectionTitle;
  final String? nextSectionTitle;
}

/// Full Moon+ Reader Pro reflowable reader supporting:
/// - Exact screen-fitted Pagination & Vertical Scroll modes
/// - Dual-Page Landscape Spread
/// - 6 Page-Turn Animations (3D Curl, Slide, Shift, Fade, 3D Flip, None)
/// - Full Typography + Custom .ttf/.otf Font Import + Hyphenation
/// - Independent Margins, Immersive Fullscreen, Orientation Lock
/// - Built-in & Custom Reading Themes + Paper Textures + Blue-Light Filter + Day/Night
/// - Customizable Mini Status Bar
/// - Nested TOC, Go-to-Page/Percent, Reading History Back/Forward, Highlighted Search
class ReflowableReaderScreen extends StatefulWidget {
  const ReflowableReaderScreen({
    super.key,
    required this.book,
    this.preloadedDocument,
    this.initialSettings,
    this.initialControlsConfig,
    this.ttsAdapter,
    this.isQuickRead = false,
  });

  final Book book;
  final ParsedBookDocument? preloadedDocument;
  final ReaderSettings? initialSettings;
  final ReaderControlsConfig? initialControlsConfig;
  final TtsEngineAdapter? ttsAdapter;
  final bool isQuickRead;

  @override
  State<ReflowableReaderScreen> createState() => _ReflowableReaderScreenState();
}

class _ReflowableReaderScreenState extends State<ReflowableReaderScreen> {
  late Book _book;
  late bool _isQuickRead;
  bool _promotingToShelf = false;

  final ScrollController _scrollController = ScrollController();
  final FocusNode _keyboardFocusNode = FocusNode();
  final GlobalKey _readerStackKey = GlobalKey();

  late final ReaderTtsController _ttsController;
  late ReadingSessionTracker _sessionTracker;
  Timer? _sessionFlushTimer;
  AppDatabase? _db;

  ParsedBookDocument? _doc;
  String? _error;
  bool _loading = true;
  bool _showControls = true;
  bool _showGestureGuide = false;

  // Active Moon+ Reader style inline selection & draggable handle state
  _ReflowableInlineSelection? _inlineSel;
  GlobalKey? _activeSelTextKey;
  int _activeSelIndentLen = 0;
  int _longPressAnchorStart = 0;
  int _longPressAnchorEnd = 0;
  Rect? _inlineSelBounds;
  Offset? _inlineStartHandleAnchor;
  Offset? _inlineEndHandleAnchor;
  Offset? _activeHandleGlobalPos;
  int _lastHighlightColorValue = HighlightPalette.colors[1].$2;
  HighlightStyle _lastHighlightStyle = HighlightStyle.highlight;

  ReaderSettings _settings = const ReaderSettings();
  ReaderControlsConfig _controls = const ReaderControlsConfig();
  AutoScrollSettings _autoScrollSettings = const AutoScrollSettings();
  List<ReaderThemePreset> _themes = const [];
  ReaderThemePreset? _activeTheme;
  List<Bookmark> _bookmarks = const [];
  List<Highlight> _highlights = const [];

  bool _autoScrollActive = false;
  bool _autoScrollPaused = false;
  double _rollingBlindProgress = 0.0;
  Timer? _autoScrollTimer;

  int _chapterIndex = 0;
  int _pageIndex = 0;
  String? _pendingAnchorId;
  bool _pendingGoToLastPage = false;
  int? _pendingVerticalScrollToPage;
  bool _pendingVerticalScrollToEnd = false;
  int _verticalScrollSyncEpoch = 0;
  bool _suppressScrollPageSync = false;
  bool _turningForward = true;
  bool _lastIsDualPage = false;
  double _interactiveDragProgress = 0.0;

  Timer? _keepAwakeIdleTimer;
  Timer? _eyeRestTimer;
  bool _eyeRestDialogOpen = false;

  final List<_ReaderPosition> _backHistory = [];
  final List<_ReaderPosition> _forwardHistory = [];

  // Cached pagination results keyed by layout/typography signature.
  String? _paginationCacheKey;
  String? _syncedBottomBarPaginationKey;
  List<RenderedPage> _cachedPages = const [];
  List<int> _chapterWordCounts = const [];
  int _totalBookWords = 0;

  @override
  void initState() {
    super.initState();
    _book = widget.book;
    _isQuickRead = widget.isQuickRead;
    _ttsController = ReaderTtsController(adapter: widget.ttsAdapter);
    _ttsController.onRequestNextPageSentences = _advancePageForTts;
    _ttsController.addListener(_onTtsChanged);
    _sessionTracker = ReadingSessionTracker(bookId: _book.id);
    _sessionFlushTimer = Timer.periodic(
      const Duration(minutes: 5),
      (_) {
        if (!_isQuickRead) {
          unawaited(_sessionTracker.flushToDatabase(_db));
        }
      },
    );
    if (widget.initialSettings != null) {
      _settings = widget.initialSettings!;
    }
    if (widget.initialControlsConfig != null) {
      _controls = widget.initialControlsConfig!;
    }
    _chapterIndex = _book.currentChapterIndex;
    _pageIndex = _book.currentPage > 0 ? _book.currentPage - 1 : 0;
    HardwareControlsChannel.setVolumeKeyHandler(_handleNativeHardwareKey);
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialize());
  }

  @override
  void dispose() {
    _sessionFlushTimer?.cancel();
    if (!_isQuickRead) {
      unawaited(_sessionTracker.flushToDatabase(_db));
    }
    _autoScrollTimer?.cancel();
    _keepAwakeIdleTimer?.cancel();
    _eyeRestTimer?.cancel();
    _ttsController.removeListener(_onTtsChanged);
    _ttsController.dispose();
    _scrollController.dispose();
    _keyboardFocusNode.dispose();
    HardwareControlsChannel.setVolumeKeyHandler(null);
    HardwareControlsChannel.setVolumeKeyIntercept(false);
    HardwareControlsChannel.setShakeToSpeakEnabled(false);
    HardwareControlsChannel.setKeepScreenOn(false);
    // Restore normal system UI & device orientation on exit.
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(const []);
    super.dispose();
  }

  void _onTtsChanged() {
    if (_ttsController.isPlaying) {
      _sessionTracker.recordActivity();
    }
    if (mounted) setState(() {});
  }

  Future<void> _initialize() async {
    final db = AppDatabaseScope.maybeOf(context);
    final shouldAutoGuide = OnboardingScope.shouldAutoTrigger(context);
    _db = db;
    var showGuideAfterLoad = false;
    if (db != null) {
      if (shouldAutoGuide) {
        final seenGuide = await OnboardingService(db).hasSeenReaderGuide();
        showGuideAfterLoad = !seenGuide;
      }
      final savedMap = await db.settings.getJsonMap(ReaderSettings.storageKey);
      if (savedMap != null && widget.initialSettings == null) {
        _settings = ReaderSettings.fromJson(savedMap);
      }
      final savedControlsMap =
          await db.settings.getJsonMap(ReaderControlsConfig.storageKey);
      if (savedControlsMap != null && widget.initialControlsConfig == null) {
        _controls = ReaderControlsConfig.fromJson(savedControlsMap);
      }
      final savedAutoScrollMap =
          await db.settings.getJsonMap(AutoScrollSettings.storageKey);
      if (savedAutoScrollMap != null) {
        _autoScrollSettings = AutoScrollSettings.fromJson(savedAutoScrollMap);
      }
      final savedTtsMap = await db.settings.getJsonMap(TtsSettings.storageKey);
      if (savedTtsMap != null) {
        await _ttsController.updateSettings(TtsSettings.fromJson(savedTtsMap));
      }

      await CustomFontRegistry.registerAll(_settings.customFontPaths);

      final loadedThemes = await db.settings.getReaderThemes();
      if (loadedThemes.isNotEmpty) {
        _themes = loadedThemes;
        var targetThemeId = _settings.activeThemeId;
        if (_settings.autoNightSchedule) {
          final hour = DateTime.now().hour;
          final isNightTime = hour >= _settings.nightStartHour ||
              hour < _settings.nightEndHour;
          targetThemeId =
              isNightTime ? _settings.lastNightThemeId : _settings.lastDayThemeId;
        }
        _activeTheme = loadedThemes.firstWhere(
          (t) => t.id == targetThemeId,
          orElse: () => loadedThemes.first,
        );
      }

      if (!_isQuickRead) {
        _bookmarks = await db.annotations.getBookmarksForBook(_book.id);
        _highlights = await db.annotations.getHighlightsForBook(_book.id);
      }
    }

    _applySystemUiPreferences(_settings);
    _applyControlsSideEffects();
    HardwareControlsChannel.setShakeToSpeakEnabled(
      _ttsController.settings.shakeToSpeak,
    );

    try {
      final parsed = widget.preloadedDocument ??
          await DocumentEngineFactory.loadReflowable(widget.book);
      if (!mounted) return;
      final clampedChapter = parsed.chapters.isEmpty
          ? 0
          : _chapterIndex.clamp(0, parsed.chapters.length - 1);
      final wordCounts = [
        for (final ch in parsed.chapters) ch.wordCount,
      ];
      final totalWords = wordCounts.fold<int>(0, (sum, w) => sum + w);
      setState(() {
        _doc = parsed;
        _chapterWordCounts = wordCounts;
        _totalBookWords = totalWords;
        _chapterIndex = clampedChapter;
        if (_pageIndex > 0) {
          _pendingVerticalScrollToPage = _pageIndex;
        }
        _loading = false;
        if (showGuideAfterLoad) {
          _showGestureGuide = true;
        }
      });
      await _persistProgress();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _applySystemUiPreferences(ReaderSettings s) {
    if (s.immersiveFullscreen) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }

    switch (s.orientationLock) {
      case ReaderOrientationLock.auto:
        SystemChrome.setPreferredOrientations(const []);
      case ReaderOrientationLock.portrait:
        SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.portraitUp,
          DeviceOrientation.portraitDown,
        ]);
      case ReaderOrientationLock.landscape:
        SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
    }
  }

  Future<void> _updateControls(ReaderControlsConfig next) async {
    setState(() => _controls = next);
    _applyControlsSideEffects();
    final db = AppDatabaseScope.maybeOf(context);
    await db?.settings.setJsonMap(
      ReaderControlsConfig.storageKey,
      next.toJson(),
    );
  }

  void _applyControlsSideEffects() {
    HardwareControlsChannel.setVolumeKeyIntercept(_controls.volumeKeysTurnPages);
    _resetKeepAwakeTimer();
    _restartEyeRestTimer();
  }

  void _resetKeepAwakeTimer() {
    _keepAwakeIdleTimer?.cancel();
    final mins = _controls.keepScreenAwakeMinutes;
    if (mins == 0) {
      HardwareControlsChannel.setKeepScreenOn(false);
      return;
    }
    HardwareControlsChannel.setKeepScreenOn(true);
    if (mins > 0) {
      _keepAwakeIdleTimer = Timer(Duration(minutes: mins), () {
        HardwareControlsChannel.setKeepScreenOn(false);
      });
    }
  }

  void _restartEyeRestTimer() {
    _eyeRestTimer?.cancel();
    final mins = _controls.eyeRestIntervalMinutes;
    if (mins <= 0) return;
    _eyeRestTimer = Timer.periodic(Duration(minutes: mins), (_) {
      if (mounted && !_eyeRestDialogOpen) {
        _showEyeRestDialog();
      }
    });
  }

  Future<void> _showEyeRestDialog() async {
    if (_eyeRestDialogOpen || !mounted) return;
    _eyeRestDialogOpen = true;
    final mins = _controls.eyeRestIntervalMinutes > 0
        ? _controls.eyeRestIntervalMinutes
        : 30;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('eye_rest_reminder_dialog'),
        icon: const Icon(Icons.visibility_outlined, size: 32),
        title: const Text('Time for an Eye Break'),
        content: Text(
          'You have been reading for $mins minutes. '
          'Look at something 20 feet (6 m) away for 20 seconds to relax your eyes.',
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _eyeRestTimer?.cancel();
              _eyeRestTimer = Timer(const Duration(minutes: 15), () {
                if (mounted && !_eyeRestDialogOpen) _showEyeRestDialog();
              });
            },
            child: const Text('Snooze 15m'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Continue Reading'),
          ),
        ],
      ),
    );
    _eyeRestDialogOpen = false;
  }

  void _handleNativeHardwareKey(String key) {
    if (!mounted) return;
    _resetKeepAwakeTimer();

    if (key == 'shake' && _ttsController.settings.shakeToSpeak) {
      _toggleReadAloud();
      return;
    }
    if (_ttsController.settings.headsetControls) {
      if (key == 'media_play_pause') {
        _toggleReadAloud();
        return;
      } else if (key == 'media_next' && _ttsController.isActive) {
        _ttsController.skipNextSentence();
        return;
      } else if (key == 'media_prev' && _ttsController.isActive) {
        _ttsController.skipPrevSentence();
        return;
      }
    }

    if (!_controls.volumeKeysTurnPages) return;
    final step = _lastIsDualPage ? 2 : 1;
    if (key == 'volume_down' || key == 'camera') {
      _turnPage(next: !_controls.invertVolumeKeys, step: step);
    } else if (key == 'volume_up') {
      _turnPage(next: _controls.invertVolumeKeys, step: step);
    }
  }

  void _handleKeyboardEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return;
    final key = event.logicalKey;
    final step = _lastIsDualPage ? 2 : 1;

    if (_controls.volumeKeysTurnPages &&
        (key == LogicalKeyboardKey.audioVolumeDown ||
            key == LogicalKeyboardKey.audioVolumeUp)) {
      final isDown = key == LogicalKeyboardKey.audioVolumeDown;
      _turnPage(
        next: isDown ? !_controls.invertVolumeKeys : _controls.invertVolumeKeys,
        step: step,
      );
      return;
    }

    if (!_controls.bluetoothKeysEnabled) return;
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.pageDown ||
        key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.mediaTrackNext) {
      _turnPage(next: true, step: step);
    } else if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.pageUp ||
        key == LogicalKeyboardKey.mediaTrackPrevious) {
      _turnPage(next: false, step: step);
    }
  }

  Bookmark? get _bookmarkForCurrentPage {
    final targetPage = _pageIndex + 1;
    for (final b in _bookmarks) {
      if (b.chapterIndex == _chapterIndex && b.pageNumber == targetPage) {
        return b;
      }
    }
    return null;
  }

  List<Highlight> get _highlightsForCurrentChapter => _highlights
      .where((h) => h.chapterIndex == _chapterIndex)
      .toList(growable: false);

  Future<void> _reloadAnnotations() async {
    if (_isQuickRead) return;
    final db = AppDatabaseScope.maybeOf(context);
    if (db == null) return;
    final bms = await db.annotations.getBookmarksForBook(_book.id);
    final hls = await db.annotations.getHighlightsForBook(_book.id);
    if (!mounted) return;
    setState(() {
      _bookmarks = bms;
      _highlights = hls;
    });
  }

  Future<void> _promoteQuickReadToShelf() async {
    final db = _db ?? AppDatabaseScope.maybeOf(context);
    if (db == null || _promotingToShelf || !_isQuickRead) return;
    setState(() => _promotingToShelf = true);
    try {
      final doc = _doc;
      final chapterTitle = (doc != null && doc.chapters.isNotEmpty)
          ? doc.chapters[_chapterIndex].title
          : null;
      final totalPages = _cachedPages.isEmpty
          ? (doc?.chapters.length ?? 0)
          : _cachedPages.length;
      final promoted = await QuickReadService.promoteToShelf(
        db: db,
        ephemeralBook: _book,
        progress: _computeBookProgress(),
        currentChapterIndex: _chapterIndex,
        currentChapterTitle: chapterTitle,
        currentPage: _pageIndex + 1,
        totalPages: totalPages,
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
        margin: EdgeInsets.fromLTRB(16, 0, 16, _showControls ? 168 : 20),
        action: SnackBarAction(
          label: 'Add to Shelf',
          onPressed: _promoteQuickReadToShelf,
        ),
      ),
    );
  }

  Future<void> _quickAddBookmark() async {
    if (_isQuickRead) {
      _promptAddToShelfForAnnotations();
      return;
    }
    final db = AppDatabaseScope.maybeOf(context);
    final doc = _doc;
    if (db == null || doc == null || doc.chapters.isEmpty) return;

    final existing = _bookmarkForCurrentPage;
    if (existing != null) {
      await db.annotations.deleteBookmark(existing.id);
      await _reloadAnnotations();
      _showReaderSnackBar('Removed bookmark on this page');
      return;
    }

    final chapter = doc.chapters[_chapterIndex];
    final section = _resolveActiveSection(
      chapter: chapter,
      pages: _cachedPages,
      pageIndex: _pageIndex,
    );
    final now = DateTime.now();
    final snippet = _cachedPages.isNotEmpty && _pageIndex < _cachedPages.length
        ? _cachedPages[_pageIndex]
            .blocks
            .map((b) => b.plainText)
            .where((t) => t.isNotEmpty)
            .take(2)
            .join(' ')
        : section.title;

    await db.annotations.upsertBookmark(
      Bookmark(
        id: 'bm_${now.microsecondsSinceEpoch}',
        bookId: _book.id,
        title: '${section.title} · P.${section.pageNumber}',
        chapterIndex: _chapterIndex,
        chapterTitle: section.title,
        pageNumber: _pageIndex + 1,
        progress: _computeBookProgress(),
        snippet: snippet.length > 140 ? '${snippet.substring(0, 140)}...' : snippet,
        createdAt: now,
      ),
    );
    await _reloadAnnotations();
    _showReaderSnackBar(
      'Bookmarked ${section.title} (Page ${section.pageNumber})',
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
        margin: EdgeInsets.fromLTRB(16, 0, 16, _showControls ? 168 : 20),
      ),
    );
  }

  void _clearInlineSelection() {
    if (_inlineSel == null && _activeSelTextKey == null) return;
    setState(() {
      _inlineSel = null;
      _activeSelTextKey = null;
      _activeSelIndentLen = 0;
      _inlineSelBounds = null;
      _inlineStartHandleAnchor = null;
      _inlineEndHandleAnchor = null;
      _activeHandleGlobalPos = null;
    });
  }

  ({Rect bounds, Offset startAnchor, Offset endAnchor})?
      _computeInlineSelectionGeometry({
    required GlobalKey textKey,
    required int indentLen,
    required int start,
    required int end,
    required int blockLength,
  }) {
    final ro = textKey.currentContext?.findRenderObject();
    final stackRo = _readerStackKey.currentContext?.findRenderObject();
    if (ro is! RenderParagraph || stackRo is! RenderBox) return null;
    if (!ro.attached || !stackRo.attached) return null;

    final maxLen = blockLength + indentLen;
    final selStart = (start + indentLen).clamp(0, maxLen);
    final selEnd = (end + indentLen).clamp(selStart, maxLen);
    if (selEnd <= selStart) return null;

    final boxes = ro.getBoxesForSelection(
      TextSelection(baseOffset: selStart, extentOffset: selEnd),
    );
    if (boxes.isEmpty) return null;

    final first = boxes.first;
    final last = boxes.last;

    var minLeft = double.infinity;
    var minTop = double.infinity;
    var maxRight = double.negativeInfinity;
    var maxBottom = double.negativeInfinity;
    for (final box in boxes) {
      final tl = stackRo.globalToLocal(ro.localToGlobal(Offset(box.left, box.top)));
      final br = stackRo.globalToLocal(ro.localToGlobal(Offset(box.right, box.bottom)));
      if (tl.dx < minLeft) minLeft = tl.dx;
      if (tl.dy < minTop) minTop = tl.dy;
      if (br.dx > maxRight) maxRight = br.dx;
      if (br.dy > maxBottom) maxBottom = br.dy;
    }

    final startAnchor = stackRo.globalToLocal(
      ro.localToGlobal(Offset(first.left, first.bottom)),
    );
    final endAnchor = stackRo.globalToLocal(
      ro.localToGlobal(Offset(last.right, last.bottom)),
    );
    return (
      bounds: Rect.fromLTRB(minLeft, minTop, maxRight, maxBottom),
      startAnchor: startAnchor,
      endAnchor: endAnchor,
    );
  }

  void _refreshInlineSelectionGeometry() {
    final sel = _inlineSel;
    final key = _activeSelTextKey;
    if (sel == null || key == null) return;
    final geom = _computeInlineSelectionGeometry(
      textKey: key,
      indentLen: _activeSelIndentLen,
      start: sel.start,
      end: sel.end,
      blockLength: sel.blockText.length,
    );
    if (geom == null) {
      _clearInlineSelection();
      return;
    }
    if (_inlineSelBounds == null ||
        (_inlineSelBounds!.top - geom.bounds.top).abs() > 1.0 ||
        (_inlineSelBounds!.bottom - geom.bounds.bottom).abs() > 1.0 ||
        (_inlineStartHandleAnchor != geom.startAnchor) ||
        (_inlineEndHandleAnchor != geom.endAnchor)) {
      setState(() {
        _inlineSelBounds = geom.bounds;
        _inlineStartHandleAnchor = geom.startAnchor;
        _inlineEndHandleAnchor = geom.endAnchor;
      });
    }
  }

  void _startInlineSelection({
    required String blockText,
    required int start,
    required int end,
    required GlobalKey textKey,
    required int indentLen,
    Highlight? existing,
  }) {
    final s = start.clamp(0, blockText.length);
    final e = end.clamp(s, blockText.length);
    if (e <= s || blockText.substring(s, e).trim().isEmpty) return;

    final nextSel = _ReflowableInlineSelection(
      blockText: blockText,
      start: s,
      end: e,
      colorValue: existing?.colorValue ?? _lastHighlightColorValue,
      style: existing?.style ?? _lastHighlightStyle,
      existingHighlight: existing,
    );
    final geom = _computeInlineSelectionGeometry(
      textKey: textKey,
      indentLen: indentLen,
      start: s,
      end: e,
      blockLength: blockText.length,
    );

    setState(() {
      _showControls = false;
      _inlineSel = nextSel;
      _activeSelTextKey = textKey;
      _activeSelIndentLen = indentLen;
      _longPressAnchorStart = s;
      _longPressAnchorEnd = e;
      _inlineSelBounds = geom?.bounds;
      _inlineStartHandleAnchor = geom?.startAnchor;
      _inlineEndHandleAnchor = geom?.endAnchor;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _inlineSel != null) {
        _refreshInlineSelectionGeometry();
      }
    });
  }

  void _onLongPressMoveSelection(Offset globalPos) {
    final sel = _inlineSel;
    final key = _activeSelTextKey;
    if (sel == null || key == null) return;
    final ro = key.currentContext?.findRenderObject();
    if (ro is! RenderParagraph || !ro.attached) return;

    final local = ro.globalToLocal(globalPos);
    final rawOffset = ro.getPositionForOffset(local).offset;
    final charIdx =
        (rawOffset - _activeSelIndentLen).clamp(0, sel.blockText.length);

    int nextStart;
    int nextEnd;
    if (charIdx < _longPressAnchorStart) {
      nextStart = charIdx;
      nextEnd = _longPressAnchorEnd;
    } else if (charIdx > _longPressAnchorEnd) {
      nextStart = _longPressAnchorStart;
      nextEnd = charIdx;
    } else {
      nextStart = _longPressAnchorStart;
      nextEnd = _longPressAnchorEnd;
    }
    if (nextEnd <= nextStart ||
        (nextStart == sel.start && nextEnd == sel.end)) {
      return;
    }

    final geom = _computeInlineSelectionGeometry(
      textKey: key,
      indentLen: _activeSelIndentLen,
      start: nextStart,
      end: nextEnd,
      blockLength: sel.blockText.length,
    );
    setState(() {
      _inlineSel = sel.copyWith(start: nextStart, end: nextEnd);
      if (geom != null) {
        _inlineSelBounds = geom.bounds;
        _inlineStartHandleAnchor = geom.startAnchor;
        _inlineEndHandleAnchor = geom.endAnchor;
      }
    });
  }

  void _dragInlineSelectionHandle({
    required bool isStart,
    required Offset delta,
  }) {
    final sel = _inlineSel;
    final key = _activeSelTextKey;
    final dragPos = _activeHandleGlobalPos;
    if (sel == null || key == null || dragPos == null) return;

    final nextGlobal = dragPos + delta;
    _activeHandleGlobalPos = nextGlobal;

    final ro = key.currentContext?.findRenderObject();
    if (ro is! RenderParagraph || !ro.attached) return;

    final local = ro.globalToLocal(nextGlobal);
    final rawOffset = ro.getPositionForOffset(local).offset;
    final charIdx =
        (rawOffset - _activeSelIndentLen).clamp(0, sel.blockText.length);

    int nextStart = sel.start;
    int nextEnd = sel.end;
    if (isStart) {
      nextStart = charIdx.clamp(0, (sel.end - 1).clamp(0, sel.blockText.length));
    } else {
      nextEnd = charIdx.clamp((sel.start + 1).clamp(0, sel.blockText.length), sel.blockText.length);
    }
    if (nextEnd <= nextStart ||
        (nextStart == sel.start && nextEnd == sel.end)) {
      return;
    }

    final geom = _computeInlineSelectionGeometry(
      textKey: key,
      indentLen: _activeSelIndentLen,
      start: nextStart,
      end: nextEnd,
      blockLength: sel.blockText.length,
    );
    setState(() {
      _inlineSel = sel.copyWith(start: nextStart, end: nextEnd);
      if (geom != null) {
        _inlineSelBounds = geom.bounds;
        _inlineStartHandleAnchor = geom.startAnchor;
        _inlineEndHandleAnchor = geom.endAnchor;
      }
    });
  }

  Future<void> _commitInlineHighlight({bool clearAfter = true}) async {
    if (_isQuickRead) {
      _clearInlineSelection();
      _promptAddToShelfForAnnotations();
      return;
    }
    final sel = _inlineSel;
    final db = _db ?? AppDatabaseScope.maybeOf(context);
    final doc = _doc;
    if (sel == null || db == null || doc == null || doc.chapters.isEmpty) {
      return;
    }
    final text = sel.selectedText;
    if (text.isEmpty) return;

    final chapter = doc.chapters[_chapterIndex];
    final now = DateTime.now();
    final existing = sel.existingHighlight;
    final hl = existing != null
        ? existing.copyWith(
            selectedText: text,
            colorValue: sel.colorValue,
            style: sel.style,
            startOffset: sel.start,
            endOffset: sel.end,
            pageNumber: _pageIndex + 1,
            updatedAt: now,
          )
        : Highlight(
            id: 'hl_${now.microsecondsSinceEpoch}',
            bookId: _book.id,
            chapterIndex: _chapterIndex,
            chapterTitle: chapter.title,
            pageNumber: _pageIndex + 1,
            selectedText: text,
            colorValue: sel.colorValue,
            style: sel.style,
            startOffset: sel.start,
            endOffset: sel.end,
            createdAt: now,
            updatedAt: now,
          );

    _lastHighlightColorValue = sel.colorValue;
    _lastHighlightStyle = sel.style;

    await db.annotations.upsertHighlight(hl);
    await _reloadAnnotations();
    if (!mounted) return;
    if (clearAfter) {
      _clearInlineSelection();
    } else {
      setState(() {
        _inlineSel = _inlineSel?.copyWith(existingHighlight: hl);
      });
    }
  }

  Future<void> _deleteInlineHighlight() async {
    final existing = _inlineSel?.existingHighlight;
    final db = _db ?? AppDatabaseScope.maybeOf(context);
    if (existing != null && db != null) {
      await db.annotations.deleteHighlight(existing.id);
      await _reloadAnnotations();
      if (mounted) _showReaderSnackBar('Highlight removed');
    }
    if (mounted) _clearInlineSelection();
  }

  Future<void> _showInlineDictionaryPopup(String selectedText) async {
    final cleaned = selectedText.trim();
    if (cleaned.isEmpty) return;
    _clearInlineSelection();
    await DictionaryLookupSheet.show(
      context,
      query: cleaned,
    );
  }

  Future<void> _openTextActionSheet(
    String selectedText, {
    Highlight? existing,
    int? hintStart,
    int? hintEnd,
  }) async {
    final db = AppDatabaseScope.maybeOf(context);
    final doc = _doc;
    if (doc == null || doc.chapters.isEmpty || selectedText.trim().isEmpty) {
      return;
    }
    final chapter = doc.chapters[_chapterIndex];
    final result = await TextActionSheet.show(
      context,
      book: _book,
      selectedText: selectedText,
      chapterIndex: _chapterIndex,
      chapterTitle: chapter.title,
      pageNumber: _pageIndex + 1,
      existingHighlight: existing,
      contextText: chapter.plainText,
    );
    if (result == null || db == null) return;
    if (_isQuickRead) {
      _promptAddToShelfForAnnotations();
      return;
    }
    if (result.deleted && existing != null) {
      await db.annotations.deleteHighlight(existing.id);
    } else if (result.highlight != null) {
      final saved = (hintStart != null && hintEnd != null && hintEnd > hintStart)
          ? result.highlight!.copyWith(
              startOffset: hintStart,
              endOffset: hintEnd,
            )
          : result.highlight!;
      await db.annotations.upsertHighlight(saved);
    }
    await _reloadAnnotations();
  }

  ThemeData _resolveReaderChromeTheme(BuildContext ctx) {
    final base = Theme.of(ctx);
    final bgColor = _activeTheme != null
        ? Color(_activeTheme!.backgroundColor)
        : base.scaffoldBackgroundColor;
    final isDarkPage = _activeTheme?.isDark ??
        (ThemeData.estimateBrightnessForColor(bgColor) == Brightness.dark);
    return ReaderChromeTheme.resolve(
      base,
      isDarkPage: isDarkPage,
      pageBgColor: bgColor,
    );
  }

  Future<T?> _showThemedSheet<T>({
    required WidgetBuilder builder,
    bool isScrollControlled = true,
    bool useSafeArea = true,
    bool showDragHandle = true,
  }) {
    final sheetTheme = _resolveReaderChromeTheme(context);
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: isScrollControlled,
      useSafeArea: useSafeArea,
      showDragHandle: showDragHandle,
      backgroundColor: sheetTheme.colorScheme.surface,
      builder: (ctx) => Theme(
        data: sheetTheme,
        child: Builder(builder: builder),
      ),
    );
  }

  Future<void> _showAnnotationsDrawer() async {
    final db = AppDatabaseScope.maybeOf(context);
    await _showThemedSheet<void>(
      builder: (_) => AnnotationsDrawerSheet(
        book: widget.book,
        bookmarks: _bookmarks,
        highlights: _highlights,
        onJumpToLocation: (chIdx, pageNum) => _jumpToPosition(
          chIdx,
          pageIndex: pageNum > 0 ? pageNum - 1 : 0,
        ),
        onRenameBookmark: (updated) async {
          await db?.annotations.upsertBookmark(updated);
          await _reloadAnnotations();
        },
        onDeleteBookmark: (id) async {
          await db?.annotations.deleteBookmark(id);
          await _reloadAnnotations();
        },
        onEditHighlight: (hl) =>
            _openTextActionSheet(hl.selectedText, existing: hl),
        onDeleteHighlight: (id) async {
          await db?.annotations.deleteHighlight(id);
          await _reloadAnnotations();
        },
      ),
    );
  }

  void _dismissGestureGuide() {
    setState(() => _showGestureGuide = false);
    unawaited(OnboardingService(_db).markReaderGuideSeen());
  }

  Future<void> _showControlsSheet() async {
    await _showThemedSheet<void>(
      builder: (_) => ReaderControlsSheet(
        config: _controls,
        onChanged: _updateControls,
        onPreviewEyeRest: _showEyeRestDialog,
        onShowGestureGuide: () {
          setState(() {
            _showControls = false;
            _showGestureGuide = true;
          });
        },
      ),
    );
  }

  // --- 5-Mode Auto-Scroll Engine ---

  Future<void> _updateAutoScrollSettings(AutoScrollSettings next) async {
    setState(() => _autoScrollSettings = next);
    if (_autoScrollActive && !_autoScrollPaused) {
      _startAutoScrollTimer();
    }
    final db = AppDatabaseScope.maybeOf(context);
    await db?.settings.setJsonMap(AutoScrollSettings.storageKey, next.toJson());
  }

  void _toggleAutoScroll() {
    if (_autoScrollActive) {
      _stopAutoScroll();
    } else {
      _startAutoScroll();
    }
  }

  void _startAutoScroll() {
    if (_ttsController.isActive) _ttsController.stop();
    setState(() {
      _autoScrollActive = true;
      _autoScrollPaused = false;
      _rollingBlindProgress = 0.0;
      _showControls = false;
    });
    if (_autoScrollSettings.mode == AutoScrollMode.pixelSmooth ||
        _autoScrollSettings.mode == AutoScrollMode.byLine) {
      if (_settings.scrollMode != ReaderScrollMode.verticalScroll) {
        _updateSettings(
          _settings.copyWith(scrollMode: ReaderScrollMode.verticalScroll),
        );
      }
    } else if (_settings.scrollMode != ReaderScrollMode.paginated) {
      _updateSettings(
        _settings.copyWith(scrollMode: ReaderScrollMode.paginated),
      );
    }
    _startAutoScrollTimer();
  }

  void _toggleAutoScrollPause() {
    if (!_autoScrollActive) return;
    setState(() => _autoScrollPaused = !_autoScrollPaused);
    if (_autoScrollPaused) {
      _autoScrollTimer?.cancel();
    } else {
      _startAutoScrollTimer();
    }
  }

  void _stopAutoScroll() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
    if (!mounted) return;
    setState(() {
      _autoScrollActive = false;
      _autoScrollPaused = false;
      _rollingBlindProgress = 0.0;
    });
  }

  void _startAutoScrollTimer() {
    _autoScrollTimer?.cancel();
    final speed = _autoScrollSettings.speed;
    final step = _lastIsDualPage ? 2 : 1;

    switch (_autoScrollSettings.mode) {
      case AutoScrollMode.rollingBlind:
        _autoScrollTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
          if (!mounted || _autoScrollPaused) return;
          final increment = 0.002 + (speed * 0.0014);
          final next = _rollingBlindProgress + increment;
          if (next >= 1.0) {
            setState(() => _rollingBlindProgress = 0.0);
            _turnPage(next: true, step: step);
          } else {
            setState(() => _rollingBlindProgress = next);
          }
        });
      case AutoScrollMode.pixelSmooth:
        _autoScrollTimer = Timer.periodic(const Duration(milliseconds: 33), (_) {
          if (!mounted || _autoScrollPaused || !_scrollController.hasClients) {
            return;
          }
          _sessionTracker.recordActivity();
          final pos = _scrollController.position;
          final nextOffset = pos.pixels + (speed * 0.9);
          if (nextOffset >= pos.maxScrollExtent) {
            if (_chapterIndex + 1 < (_doc?.chapters.length ?? 0)) {
              _jumpToPosition(_chapterIndex + 1, recordHistory: false);
            } else {
              _stopAutoScroll();
            }
          } else {
            _scrollController.jumpTo(nextOffset);
          }
        });
      case AutoScrollMode.byLine:
        final ms = ((11.0 - speed) * 260).round().clamp(350, 2800);
        _autoScrollTimer = Timer.periodic(Duration(milliseconds: ms), (_) {
          if (!mounted || _autoScrollPaused || !_scrollController.hasClients) {
            return;
          }
          _sessionTracker.recordActivity();
          final pos = _scrollController.position;
          final linePx = _settings.fontSize * _settings.lineHeight;
          final target = (pos.pixels + linePx).clamp(0.0, pos.maxScrollExtent);
          if (pos.pixels >= pos.maxScrollExtent - 2) {
            if (_chapterIndex + 1 < (_doc?.chapters.length ?? 0)) {
              _jumpToPosition(_chapterIndex + 1, recordHistory: false);
            } else {
              _stopAutoScroll();
            }
          } else {
            _scrollController.animateTo(
              target,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
            );
          }
        });
      case AutoScrollMode.byPage:
      case AutoScrollMode.autoFlip:
        final secs = ((11.5 - speed) * 2.2).round().clamp(2, 24);
        _autoScrollTimer = Timer.periodic(Duration(seconds: secs), (_) {
          if (!mounted || _autoScrollPaused) return;
          _turnPage(next: true, step: step);
        });
    }
  }

  // --- Read Aloud (TTS) Engine ---

  List<String> _sentencesForCurrentPage() {
    final doc = _doc;
    if (doc == null || doc.chapters.isEmpty) return const [];
    if (_settings.scrollMode == ReaderScrollMode.paginated &&
        _cachedPages.isNotEmpty) {
      final safe = _pageIndex.clamp(0, _cachedPages.length - 1);
      final text = _cachedPages[safe]
          .blocks
          .map((b) => b.plainText)
          .where((t) => t.isNotEmpty)
          .join(' ');
      return TtsTextProcessor.splitIntoSentences(text);
    }
    return TtsTextProcessor.splitIntoSentences(doc.chapters[_chapterIndex].plainText);
  }

  Future<List<String>> _advancePageForTts() async {
    final doc = _doc;
    if (doc == null || doc.chapters.isEmpty) return const [];
    final step = _lastIsDualPage ? 2 : 1;
    final totalPages = _cachedPages.isEmpty ? 1 : _cachedPages.length;

    if (_settings.scrollMode == ReaderScrollMode.paginated &&
        _pageIndex + step < totalPages) {
      _turnPage(next: true, step: step);
      return _sentencesForCurrentPage();
    }

    if (_ttsController.settings.stopAtEndOfChapter) {
      return const [];
    }

    if (_chapterIndex + 1 < doc.chapters.length) {
      await _jumpToPosition(
        _chapterIndex + 1,
        pageIndex: 0,
        recordHistory: false,
      );
      return TtsTextProcessor.splitIntoSentences(
        doc.chapters[_chapterIndex].plainText,
      );
    }
    return const [];
  }

  Future<void> _toggleReadAloud() async {
    if (_ttsController.isPlaying) {
      await _ttsController.pause();
    } else if (_ttsController.isActive) {
      await _ttsController.resume();
    } else {
      _stopAutoScroll();
      final sentences = _sentencesForCurrentPage();
      if (sentences.isEmpty) return;
      setState(() => _showControls = false);
      await _ttsController.startReadingSentences(sentences);
    }
  }

  Future<void> _showTtsStudioSheet() async {
    _ttsController.loadSystemVoices();
    await _showThemedSheet<void>(
      builder: (_) => TtsControlsSheet(
        controller: _ttsController,
        onStartSpeaking: () {
          Navigator.of(context).pop();
          _toggleReadAloud();
        },
        onSettingsPersisted: (settings) async {
          HardwareControlsChannel.setShakeToSpeakEnabled(settings.shakeToSpeak);
          final db = AppDatabaseScope.maybeOf(context);
          await db?.settings.setJsonMap(
            TtsSettings.storageKey,
            settings.toJson(),
          );
        },
      ),
    );
  }

  void _executeCommand(ReaderCommand command) {
    _sessionTracker.recordActivity();
    if (_inlineSel != null) {
      _clearInlineSelection();
      return;
    }
    final step = _lastIsDualPage ? 2 : 1;
    switch (command) {
      case ReaderCommand.none:
        return;
      case ReaderCommand.nextPage:
        _turnPage(next: true, step: step);
      case ReaderCommand.prevPage:
        _turnPage(next: false, step: step);
      case ReaderCommand.toggleMenu:
        setState(() => _showControls = !_showControls);
      case ReaderCommand.toggleDayNight:
        _toggleDayNight();
      case ReaderCommand.openToc:
        _showTocSheet();
      case ReaderCommand.openSearch:
        _showSearchSheet();
      case ReaderCommand.openVisualSettings:
        _showVisualOptionsSheet();
      case ReaderCommand.openControls:
        _showControlsSheet();
      case ReaderCommand.quickBookmark:
        _quickAddBookmark();
      case ReaderCommand.toggleFullscreen:
        _updateSettings(
          _settings.copyWith(
            immersiveFullscreen: !_settings.immersiveFullscreen,
          ),
        );
      case ReaderCommand.brightnessUp:
        _updateControls(
          _controls.copyWith(
            softwareBrightness:
                (_controls.softwareBrightness + 0.1).clamp(0.15, 1.0),
          ),
        );
      case ReaderCommand.brightnessDown:
        _updateControls(
          _controls.copyWith(
            softwareBrightness:
                (_controls.softwareBrightness - 0.1).clamp(0.15, 1.0),
          ),
        );
      case ReaderCommand.fontSizeUp:
        _updateSettings(
          _settings.copyWith(
            fontSize: (_settings.fontSize + 1.0).clamp(12.0, 34.0),
          ),
        );
      case ReaderCommand.fontSizeDown:
        _updateSettings(
          _settings.copyWith(
            fontSize: (_settings.fontSize - 1.0).clamp(12.0, 34.0),
          ),
        );
      case ReaderCommand.historyBack:
        _navigateBack();
      case ReaderCommand.toggleAutoScroll:
        _toggleAutoScroll();
      case ReaderCommand.toggleTts:
        _toggleReadAloud();
    }
  }

  bool _settingsAffectLayout(ReaderSettings prev, ReaderSettings next) {
    return prev.scrollMode != next.scrollMode ||
        prev.dualPageInLandscape != next.dualPageInLandscape ||
        prev.fontFamily != next.fontFamily ||
        prev.fontSize != next.fontSize ||
        prev.fontWeightIndex != next.fontWeightIndex ||
        prev.italic != next.italic ||
        prev.lineHeight != next.lineHeight ||
        prev.paragraphSpacing != next.paragraphSpacing ||
        prev.firstLineIndent != next.firstLineIndent ||
        prev.letterSpacing != next.letterSpacing ||
        prev.wordSpacing != next.wordSpacing ||
        prev.textAlign != next.textAlign ||
        prev.hyphenation != next.hyphenation ||
        prev.marginLeft != next.marginLeft ||
        prev.marginRight != next.marginRight ||
        prev.marginTop != next.marginTop ||
        prev.marginBottom != next.marginBottom ||
        prev.miniBarPosition != next.miniBarPosition;
  }

  Future<void> _updateSettings(ReaderSettings next) async {
    final layoutChanged = _settingsAffectLayout(_settings, next);
    final enteredVerticalScroll =
        _settings.scrollMode != ReaderScrollMode.verticalScroll &&
            next.scrollMode == ReaderScrollMode.verticalScroll;
    setState(() {
      _settings = next;
      if (layoutChanged) {
        _paginationCacheKey = null;
      }
      if (enteredVerticalScroll && _pageIndex > 0) {
        _pendingVerticalScrollToPage = _pageIndex;
      }
    });
    _applySystemUiPreferences(next);
    final db = AppDatabaseScope.maybeOf(context);
    await db?.settings.setJsonMap(ReaderSettings.storageKey, next.toJson());
  }

  Future<void> _toggleDayNight() async {
    if (_themes.isEmpty) return;
    final currentlyDark = _activeTheme?.isDark ?? false;
    final targetId =
        currentlyDark ? _settings.lastDayThemeId : _settings.lastNightThemeId;
    final nextTheme = _themes.firstWhere(
      (t) => t.id == targetId,
      orElse: () => _themes.firstWhere(
        (t) => t.isDark != currentlyDark,
        orElse: () => _themes.first,
      ),
    );
    setState(() => _activeTheme = nextTheme);
    await _updateSettings(
      _settings.copyWith(
        activeThemeId: nextTheme.id,
        lastDayThemeId:
            nextTheme.isDark ? _settings.lastDayThemeId : nextTheme.id,
        lastNightThemeId:
            nextTheme.isDark ? nextTheme.id : _settings.lastNightThemeId,
      ),
    );
  }

  double _computeBookProgress({int? pageIndexOverride}) {
    final doc = _doc;
    if (doc == null || doc.chapters.isEmpty) return 0.0;
    final activePage = pageIndexOverride ?? _pageIndex;

    if (_totalBookWords > 0 && _chapterWordCounts.length == doc.chapters.length) {
      var wordsBeforeChapter = 0;
      for (var i = 0; i < _chapterIndex; i++) {
        wordsBeforeChapter += _chapterWordCounts[i];
      }

      final chWords = _chapterWordCounts[_chapterIndex];
      var wordsInCurrentChapter = 0;
      if (_cachedPages.isNotEmpty) {
        final clamped = activePage.clamp(0, _cachedPages.length - 1);
        for (var p = 0; p <= clamped; p++) {
          wordsInCurrentChapter += _cachedPages[p].wordCount;
        }
        if (chWords > 0 && wordsInCurrentChapter > chWords) {
          wordsInCurrentChapter = chWords;
        }
      } else {
        wordsInCurrentChapter = chWords;
      }

      return ((wordsBeforeChapter + wordsInCurrentChapter) / _totalBookWords)
          .clamp(0.001, 1.0);
    }

    final totalCh = doc.chapters.length;
    final totalPages = _cachedPages.isEmpty ? 1 : _cachedPages.length;
    final withinChapter = ((activePage + 1) / totalPages).clamp(0.0, 1.0);
    return ((_chapterIndex + withinChapter) / totalCh).clamp(0.001, 1.0);
  }

  String _formatBookPercent(double progress) {
    final pct = progress.clamp(0.0, 1.0) * 100.0;
    if (pct > 0.0 && pct < 10.0) {
      return '${pct.toStringAsFixed(1)}%';
    }
    return '${pct.round()}%';
  }

  int _estimateMinutesLeft() {
    final doc = _doc;
    if (doc == null || doc.chapters.isEmpty) return 0;
    var remainingWords = 0;
    if (_chapterWordCounts.length == doc.chapters.length) {
      for (var i = _chapterIndex + 1; i < _chapterWordCounts.length; i++) {
        remainingWords += _chapterWordCounts[i];
      }
    } else {
      for (var i = _chapterIndex + 1; i < doc.chapters.length; i++) {
        remainingWords += doc.chapters[i].wordCount;
      }
    }
    if (_cachedPages.isNotEmpty) {
      for (var p = _pageIndex; p < _cachedPages.length; p++) {
        remainingWords += _cachedPages[p].wordCount;
      }
    } else if (_chapterWordCounts.length == doc.chapters.length) {
      remainingWords += _chapterWordCounts[_chapterIndex];
    } else {
      remainingWords += doc.chapters[_chapterIndex].wordCount;
    }
    final liveWpm = _sessionTracker.liveWordsPerMinute;
    final wpm = liveWpm >= 80 ? liveWpm.clamp(80.0, 650.0) : 230.0;
    return (remainingWords / wpm).ceil().clamp(1, 9999);
  }

  Future<void> _persistProgress() async {
    if (_isQuickRead) return;
    final db = AppDatabaseScope.maybeOf(context);
    final doc = _doc;
    if (db == null || doc == null || doc.chapters.isEmpty) return;

    final chapter = doc.chapters[_chapterIndex];
    final totalPages = _cachedPages.isEmpty ? doc.chapters.length : _cachedPages.length;
    await db.books.updateProgress(
      bookId: _book.id,
      progress: _computeBookProgress(),
      currentChapterIndex: _chapterIndex,
      currentChapterTitle: chapter.title,
      currentPage: _pageIndex + 1,
      totalPages: totalPages,
    );
  }

  void _pushHistory() {
    _backHistory.add(
      _ReaderPosition(chapterIndex: _chapterIndex, pageIndex: _pageIndex),
    );
    if (_backHistory.length > 30) _backHistory.removeAt(0);
    _forwardHistory.clear();
  }

  Future<void> _navigateBack() async {
    if (_backHistory.isEmpty) return;
    _forwardHistory.add(
      _ReaderPosition(chapterIndex: _chapterIndex, pageIndex: _pageIndex),
    );
    final target = _backHistory.removeLast();
    await _jumpToPosition(
      target.chapterIndex,
      pageIndex: target.pageIndex,
      recordHistory: false,
      forward: false,
    );
  }

  Future<void> _navigateForward() async {
    if (_forwardHistory.isEmpty) return;
    _backHistory.add(
      _ReaderPosition(chapterIndex: _chapterIndex, pageIndex: _pageIndex),
    );
    final target = _forwardHistory.removeLast();
    await _jumpToPosition(
      target.chapterIndex,
      pageIndex: target.pageIndex,
      recordHistory: false,
      forward: true,
    );
  }

  Future<void> _jumpToPosition(
    int chapterIndex, {
    int pageIndex = 0,
    String? anchorId,
    bool recordHistory = true,
    bool forward = true,
    bool scrollToEnd = false,
    bool goToLastPage = false,
  }) async {
    if (_inlineSel != null) _clearInlineSelection();
    final doc = _doc;
    if (doc == null || doc.chapters.isEmpty) return;
    final nextChapter = chapterIndex.clamp(0, doc.chapters.length - 1);
    if (recordHistory &&
        (nextChapter != _chapterIndex ||
            pageIndex != _pageIndex ||
            (anchorId != null && anchorId.isNotEmpty))) {
      _pushHistory();
    }

    var resolvedPage = pageIndex < 0 ? 0 : pageIndex;
    String? nextPendingAnchor =
        (anchorId != null && anchorId.trim().isNotEmpty)
            ? anchorId.trim()
            : null;

    if (nextPendingAnchor != null &&
        nextChapter == _chapterIndex &&
        _cachedPages.isNotEmpty) {
      final matchedIdx =
          _cachedPages.indexWhere((p) => p.hasAnchor(nextPendingAnchor!));
      if (matchedIdx >= 0) {
        resolvedPage = matchedIdx;
        nextPendingAnchor = null;
      }
    }

    setState(() {
      _turningForward = forward;
      if (nextChapter != _chapterIndex) {
        _paginationCacheKey = null;
      }
      _chapterIndex = nextChapter;
      _pageIndex = resolvedPage;
      _pendingAnchorId = nextPendingAnchor;
      _pendingGoToLastPage = goToLastPage;
      // Defer vertical scroll positioning until AFTER `build()` computes
      // fresh pagination and section bounds for `nextChapter`.
      _pendingVerticalScrollToEnd = scrollToEnd;
      _pendingVerticalScrollToPage = scrollToEnd ? null : resolvedPage;
      if (_settings.scrollMode == ReaderScrollMode.verticalScroll) {
        _suppressScrollPageSync = true;
      }
    });
    await _persistProgress();
  }

  /// Synchronizes [_scrollController] to [targetPage] (or the bottom of the
  /// section when [scrollToEnd] is true) using a two-pass post-frame settle so
  /// lazy `ListView.builder` extents stabilize before re-enabling scroll sync.
  void _scheduleVerticalScrollSync({
    required int targetPage,
    required _ActiveSectionInfo sectionInfo,
    required bool scrollToEnd,
  }) {
    final epoch = ++_verticalScrollSyncEpoch;
    _suppressScrollPageSync = true;

    double computeOffset(double maxExt) {
      if (maxExt <= 0) return 0.0;
      if (scrollToEnd) return maxExt;
      if (sectionInfo.totalPages <= 1) return 0.0;
      final frac = ((targetPage - sectionInfo.sectionStartPage) /
              (sectionInfo.totalPages - 1))
          .clamp(0.0, 1.0);
      return (maxExt * frac).clamp(0.0, maxExt);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || epoch != _verticalScrollSyncEpoch) return;
      if (!_scrollController.hasClients) {
        _suppressScrollPageSync = false;
        return;
      }
      final firstMax = _scrollController.position.maxScrollExtent;
      final firstTarget = computeOffset(firstMax);
      _scrollController.jumpTo(firstTarget);

      // Second pass: after ListView.builder lays out blocks around firstTarget,
      // refine the scroll position to the true settled maxScrollExtent before
      // unlocking live ScrollUpdateNotification page tracking.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || epoch != _verticalScrollSyncEpoch) return;
        if (_scrollController.hasClients) {
          final settledMax = _scrollController.position.maxScrollExtent;
          final settledTarget = computeOffset(settledMax);
          if ((settledTarget - _scrollController.offset).abs() > 4.0) {
            _scrollController.jumpTo(settledTarget);
          }
        }
        _suppressScrollPageSync = false;
      });
    });
  }

  Future<void> _handleInternalLinkTap(String rawHref) async {
    final doc = _doc;
    final trimmed = rawHref.trim();
    if (doc == null || trimmed.isEmpty) return;

    final lower = trimmed.toLowerCase();
    if (lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        lower.startsWith('mailto:')) {
      final uri = Uri.tryParse(trimmed);
      if (uri != null) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      return;
    }

    final target = doc.resolveInternalLink(
      trimmed,
      currentChapterIndex: _chapterIndex,
    );
    if (target != null) {
      await _jumpToPosition(
        target.chapterIndex,
        anchorId: target.anchorId,
        recordHistory: true,
        forward: target.chapterIndex >= _chapterIndex,
      );
      return;
    }

    // Fallback: if href is a footnote reference not tagged as footnoteId.
    final hashIdx = trimmed.indexOf('#');
    if (hashIdx >= 0) {
      final id = trimmed.substring(hashIdx + 1).trim();
      if (id.isNotEmpty && doc.resolveFootnote(_chapterIndex, id) != null) {
        _showFootnotePopup(id);
        return;
      }
    }

    _showReaderSnackBar('Could not locate linked destination in this book');
  }

  void _turnPage({required bool next, required int step}) {
    if (_inlineSel != null) _clearInlineSelection();
    final doc = _doc;
    if (doc == null || doc.chapters.isEmpty) return;
    final totalPages = _cachedPages.isEmpty ? 1 : _cachedPages.length;
    final currentPageWords = _cachedPages.isNotEmpty
        ? _cachedPages[_pageIndex.clamp(0, _cachedPages.length - 1)].wordCount
        : 220;
    final wordsOnPage = currentPageWords > 0 ? currentPageWords : 220;

    if (next) {
      if (_pageIndex + step < totalPages) {
        _sessionTracker.recordPageTurn(wordsOnPage: wordsOnPage);
        setState(() {
          _turningForward = true;
          _pageIndex += step;
        });
        if (_scrollController.hasClients) {
          _scrollController.jumpTo(0);
        }
        _persistProgress();
      } else if (_chapterIndex + 1 < doc.chapters.length) {
        _sessionTracker.recordPageTurn(wordsOnPage: wordsOnPage);
        _jumpToPosition(
          _chapterIndex + 1,
          pageIndex: 0,
          recordHistory: false,
          forward: true,
        );
      }
    } else {
      if (_pageIndex - step >= 0) {
        _sessionTracker.recordActivity();
        setState(() {
          _turningForward = false;
          _pageIndex -= step;
        });
        if (_scrollController.hasClients) {
          _scrollController.jumpTo(0);
        }
        _persistProgress();
      } else if (_chapterIndex > 0) {
        _sessionTracker.recordActivity();
        _jumpToPosition(
          _chapterIndex - 1,
          pageIndex: 0,
          recordHistory: false,
          forward: false,
          goToLastPage: true,
        );
      }
    }
  }

  Set<String> _sectionBreakAnchorsForChapter(int chapterIndex) {
    final doc = _doc;
    if (doc == null || doc.toc.isEmpty) return const {};
    final anchors = <String>{};
    void walk(List<TocEntry> entries) {
      for (final e in entries) {
        if (e.chapterIndex == chapterIndex &&
            e.anchorId != null &&
            e.anchorId!.trim().isNotEmpty) {
          anchors.add(e.anchorId!.trim().toLowerCase());
        }
        walk(e.children);
      }
    }

    walk(doc.toc);
    return anchors;
  }

  _ActiveSectionInfo _resolveActiveSection({
    required DocumentChapter chapter,
    required List<RenderedPage> pages,
    required int pageIndex,
  }) {
    final doc = _doc;
    final total = pages.isEmpty ? 1 : pages.length;
    final clampedPage = pageIndex.clamp(0, total - 1);
    if (doc == null || doc.toc.isEmpty || pages.isEmpty) {
      return _ActiveSectionInfo(
        title: chapter.title,
        pageNumber: clampedPage + 1,
        totalPages: total,
        sectionStartPage: 0,
        sectionEndPage: total,
      );
    }

    // Collect all TOC entries targeting this chapter in reading order.
    final rawSections = <({int startPage, String title})>[];
    void walk(List<TocEntry> entries) {
      for (final e in entries) {
        if (e.chapterIndex == chapter.index) {
          int resolvedPage;
          if (e.anchorId == null || e.anchorId!.trim().isEmpty) {
            resolvedPage = 0;
          } else {
            resolvedPage = pages.indexWhere((p) => p.hasAnchor(e.anchorId!));
          }
          if (resolvedPage >= 0) {
            rawSections.add((startPage: resolvedPage, title: e.title));
          }
        }
        walk(e.children);
      }
    }

    walk(doc.toc);
    if (rawSections.length <= 1) {
      final title = rawSections.isNotEmpty ? rawSections.first.title : chapter.title;
      return _ActiveSectionInfo(
        title: title,
        pageNumber: clampedPage + 1,
        totalPages: total,
        sectionStartPage: 0,
        sectionEndPage: total,
      );
    }

    // Deduplicate sections starting on the same page (keep the most specific
    // leaf entry at that start page) and sort by startPage ascending.
    final byStartPage = <int, String>{};
    for (final s in rawSections) {
      byStartPage[s.startPage] = s.title;
    }
    final sortedPages = byStartPage.keys.toList()..sort();
    if (sortedPages.first > 0) {
      byStartPage[0] = chapter.title;
      sortedPages.insert(0, 0);
    }

    var activeIdx = 0;
    for (var i = 0; i < sortedPages.length; i++) {
      if (sortedPages[i] <= clampedPage) {
        activeIdx = i;
      } else {
        break;
      }
    }

    final startPage = sortedPages[activeIdx];
    final endPage = activeIdx + 1 < sortedPages.length
        ? sortedPages[activeIdx + 1]
        : total;
    final sectionTotal = (endPage - startPage).clamp(1, total);

    return _ActiveSectionInfo(
      title: byStartPage[startPage] ?? chapter.title,
      pageNumber: (clampedPage - startPage) + 1,
      totalPages: sectionTotal,
      sectionStartPage: startPage,
      sectionEndPage: endPage,
      prevSectionTitle:
          activeIdx > 0 ? byStartPage[sortedPages[activeIdx - 1]] : null,
      nextSectionTitle: activeIdx + 1 < sortedPages.length
          ? byStartPage[sortedPages[activeIdx + 1]]
          : null,
    );
  }

  List<RenderedPage> _getOrComputePages({
    required DocumentChapter chapter,
    required Size pageContentSize,
    required TextDirection textDirection,
    required TextScaler textScaler,
  }) {
    final scaleKey = textScaler.scale(1.0).toStringAsFixed(2);
    final sectionAnchors = _sectionBreakAnchorsForChapter(chapter.index);
    final key =
        '${chapter.index}|${pageContentSize.width.round()}x${pageContentSize.height.round()}|'
        '${_settings.fontFamily}|${_settings.fontSize}|${_settings.fontWeightIndex}|'
        '${_settings.italic}|${_settings.lineHeight}|${_settings.paragraphSpacing}|'
        '${_settings.firstLineIndent}|${_settings.letterSpacing}|${_settings.wordSpacing}|'
        '${_settings.textAlign.id}|${_settings.hyphenation}|$textDirection|$scaleKey|'
        '${sectionAnchors.length}';

    if (_paginationCacheKey == key && _cachedPages.isNotEmpty) {
      return _cachedPages;
    }
    final pages = ChapterPaginator.paginate(
      chapter: chapter,
      pageContentSize: pageContentSize,
      settings: _settings,
      textDirection: textDirection,
      textScaler: textScaler,
      images: _doc?.images,
      sectionBreakAnchors: sectionAnchors,
    );
    _paginationCacheKey = key;
    _cachedPages = pages;
    return pages;
  }

  void _showFootnotePopup(String id) {
    final doc = _doc;
    if (doc == null) return;
    final text = doc.resolveFootnote(_chapterIndex, id) ??
        'Footnote "$id" content could not be resolved.';
    _showThemedSheet<void>(
      isScrollControlled: false,
      useSafeArea: false,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Footnote',
                style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 8),
              Text(text, style: Theme.of(ctx).textTheme.bodyMedium),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showGoToDialog() async {
    final doc = _doc;
    if (doc == null || doc.chapters.isEmpty) return;
    final totalPages = _cachedPages.isEmpty ? 1 : _cachedPages.length;
    final dialogTheme = _resolveReaderChromeTheme(context);
    final target = await showDialog<_ReaderPosition>(
      context: context,
      builder: (_) => Theme(
        data: dialogTheme,
        child: _GoToPositionDialog(
          currentChapter: _chapterIndex,
          totalChapters: doc.chapters.length,
          currentPage: _pageIndex,
          totalPagesInChapter: totalPages,
          currentBookPercent: _computeBookProgress(),
        ),
      ),
    );
    if (target != null) {
      await _jumpToPosition(
        target.chapterIndex,
        pageIndex: target.pageIndex,
        recordHistory: true,
      );
    }
  }

  Future<void> _showTocSheet() async {
    final doc = _doc;
    if (doc == null) return;
    await _showThemedSheet<void>(
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        maxChildSize: 0.9,
        builder: (_, scrollCtrl) {
          final flatEntries = <(TocEntry entry, int depth)>[];
          void flatten(List<TocEntry> list, int depth) {
            for (final item in list) {
              flatEntries.add((item, depth));
              flatten(item.children, depth + 1);
            }
          }
          flatten(doc.toc, 0);

          // Determine which single TOC entry best represents the current reading position.
          int activeEntryIdx = -1;
          for (var i = 0; i < flatEntries.length; i++) {
            final entry = flatEntries[i].$1;
            if (entry.chapterIndex != _chapterIndex) continue;
            if (entry.anchorId == null || entry.anchorId!.isEmpty) {
              if (activeEntryIdx < 0) activeEntryIdx = i;
            } else if (_cachedPages.isNotEmpty) {
              final anchorPage = _cachedPages
                  .indexWhere((p) => p.hasAnchor(entry.anchorId!));
              if (anchorPage >= 0 && anchorPage <= _pageIndex) {
                activeEntryIdx = i;
              }
            } else if (activeEntryIdx < 0) {
              activeEntryIdx = i;
            }
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  'Table of Contents (${flatEntries.length})',
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.builder(
                  controller: scrollCtrl,
                  itemCount: flatEntries.length,
                  itemBuilder: (_, idx) {
                    final (entry, depth) = flatEntries[idx];
                    final active = activeEntryIdx >= 0
                        ? idx == activeEntryIdx
                        : entry.chapterIndex == _chapterIndex;

                    bool entryHasBookmark = false;
                    final chapterBookmarks = _bookmarks
                        .where((b) => b.chapterIndex == entry.chapterIndex)
                        .toList();
                    if (chapterBookmarks.isNotEmpty) {
                      if (entry.chapterIndex == _chapterIndex &&
                          _cachedPages.isNotEmpty &&
                          entry.anchorId != null &&
                          entry.anchorId!.isNotEmpty) {
                        final startPage = _cachedPages
                            .indexWhere((p) => p.hasAnchor(entry.anchorId!));
                        var endPage = _cachedPages.length;
                        for (var j = idx + 1; j < flatEntries.length; j++) {
                          final nextEntry = flatEntries[j].$1;
                          if (nextEntry.chapterIndex != entry.chapterIndex) {
                            break;
                          }
                          if (nextEntry.anchorId != null &&
                              nextEntry.anchorId!.isNotEmpty) {
                            final p = _cachedPages.indexWhere(
                              (pg) => pg.hasAnchor(nextEntry.anchorId!),
                            );
                            if (p >= startPage && startPage >= 0) {
                              endPage = p;
                              break;
                            }
                          }
                        }
                        if (startPage >= 0) {
                          entryHasBookmark = chapterBookmarks.any(
                            (b) =>
                                (b.pageNumber - 1) >= startPage &&
                                (b.pageNumber - 1) < endPage,
                          );
                        }
                      } else {
                        // Show bookmark badge on the first TOC entry for this chapter.
                        final isFirstForChapter = idx == 0 ||
                            flatEntries[idx - 1].$1.chapterIndex !=
                                entry.chapterIndex;
                        entryHasBookmark = isFirstForChapter;
                      }
                    }

                    final primaryColor = Theme.of(ctx).colorScheme.primary;
                    Widget? trailing;
                    if (active || entryHasBookmark) {
                      trailing = Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (entryHasBookmark)
                            Icon(
                              Icons.bookmark_rounded,
                              size: 18,
                              color: primaryColor,
                            ),
                          if (entryHasBookmark && active)
                            const SizedBox(width: 6),
                          if (active)
                            Icon(
                              Icons.menu_book_rounded,
                              size: 18,
                              color: primaryColor,
                            ),
                        ],
                      );
                    }

                    return ListTile(
                      contentPadding: EdgeInsets.fromLTRB(
                        20.0 + depth * 18.0,
                        0,
                        20,
                        0,
                      ),
                      title: Text(
                        entry.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight:
                              active ? FontWeight.w700 : FontWeight.normal,
                          color: active ? primaryColor : null,
                        ),
                      ),
                      trailing: trailing,
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _jumpToPosition(
                          entry.chapterIndex,
                          anchorId: entry.anchorId,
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

  Future<void> _showSearchSheet() async {
    final doc = _doc;
    if (doc == null) return;
    await _showThemedSheet<void>(
      builder: (_) => _InBookSearchSheet(
        doc: doc,
        onSelectChapter: (chapterIdx) {
          Navigator.of(context).pop();
          _jumpToPosition(chapterIdx);
        },
      ),
    );
  }

  Future<void> _showVisualOptionsSheet() async {
    final db = AppDatabaseScope.maybeOf(context);
    await _showThemedSheet<void>(
      builder: (_) => ReaderVisualSettingsSheet(
        settings: _settings,
        themes: _themes,
        onSettingsChanged: _updateSettings,
        onThemeSelected: (preset) => setState(() => _activeTheme = preset),
        onCustomThemeSaved: (preset) async {
          await db?.settings.upsertReaderTheme(preset);
          if (db != null) {
            final reloaded = await db.settings.getReaderThemes();
            if (mounted) {
              setState(() {
                _themes = reloaded;
                _activeTheme = preset;
              });
            }
          }
        },
        onCustomThemeDeleted: (id) async {
          await db?.settings.deleteReaderTheme(id);
          if (db != null) {
            final reloaded = await db.settings.getReaderThemes();
            if (mounted) {
              setState(() {
                _themes = reloaded;
                if (_activeTheme?.id == id && reloaded.isNotEmpty) {
                  _activeTheme = reloaded.first;
                }
              });
            }
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final baseTheme = Theme.of(context);
    final bgColor = _activeTheme != null
        ? Color(_activeTheme!.backgroundColor)
        : baseTheme.scaffoldBackgroundColor;
    final fgColor = _activeTheme != null
        ? Color(_activeTheme!.textColor)
        : baseTheme.colorScheme.onSurface;
    final linkColor = _activeTheme != null
        ? Color(_activeTheme!.linkColor)
        : baseTheme.colorScheme.primary;
    final isDarkPage = _activeTheme?.isDark ??
        (ThemeData.estimateBrightnessForColor(bgColor) == Brightness.dark);
    final theme = ReaderChromeTheme.resolve(
      baseTheme,
      isDarkPage: isDarkPage,
      pageBgColor: bgColor,
    );
    final topInset = MediaQuery.paddingOf(context).top;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    final doc = _doc;
    final chapter =
        (doc != null && doc.chapters.isNotEmpty) ? doc.chapters[_chapterIndex] : null;
    final isRtl = doc?.direction == BookTextDirection.rtl;
    final textDir = isRtl ? TextDirection.rtl : TextDirection.ltr;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ReaderChromeTheme.overlayStyle(isDarkPage: isDarkPage),
      child: Theme(
        data: theme,
        child: KeyboardListener(
          focusNode: _keyboardFocusNode,
          autofocus: true,
          onKeyEvent: _handleKeyboardEvent,
          child: Scaffold(
            backgroundColor: bgColor,
            body: ReaderBackgroundSurface(
              backgroundColor: bgColor,
              texture: _settings.paperTexture,
              backgroundImagePath: _activeTheme?.backgroundImagePath,
              child: Stack(
                key: _readerStackKey,
                fit: StackFit.expand,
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
                        const Icon(Icons.error_outline, size: 48),
                        const SizedBox(height: 12),
                        Text(
                          'Could not open book',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Text('Back to Shelf'),
                        ),
                      ],
                    ),
                  ),
                )
              else if (chapter != null)
                LayoutBuilder(
                  builder: (context, constraints) {
                    const miniBarReserve = 28.0;
                    final hasMiniBar =
                        _settings.miniBarPosition != MiniBarPosition.hidden;
                    final isDualPage = _settings.scrollMode ==
                            ReaderScrollMode.paginated &&
                        _settings.dualPageInLandscape &&
                        constraints.maxWidth > constraints.maxHeight &&
                        constraints.maxWidth >= 600;
                    _lastIsDualPage = isDualPage;

                    final singleColumnWidth = isDualPage
                        ? ((constraints.maxWidth - 20) / 2) -
                            _settings.marginLeft -
                            _settings.marginRight
                        : constraints.maxWidth -
                            _settings.marginLeft -
                            _settings.marginRight;
                    final pageHeight = constraints.maxHeight -
                        _settings.marginTop -
                        _settings.marginBottom -
                        (hasMiniBar ? miniBarReserve : 0);

                    final pages = _getOrComputePages(
                      chapter: chapter,
                      pageContentSize: Size(singleColumnWidth, pageHeight),
                      textDirection: textDir,
                      textScaler: MediaQuery.textScalerOf(context),
                    );
                    var targetPage = _pendingGoToLastPage
                        ? (pages.length - 1).clamp(0, pages.length - 1)
                        : _pageIndex.clamp(0, pages.length - 1);
                    final needsBottomBarSync =
                        _syncedBottomBarPaginationKey != _paginationCacheKey;
                    if (_pendingAnchorId != null) {
                      final anchor = _pendingAnchorId!;
                      final matchedPage =
                          pages.indexWhere((p) => p.hasAnchor(anchor));
                      if (matchedPage >= 0) {
                        targetPage = matchedPage;
                      }
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (!mounted) return;
                        setState(() {
                          _pendingAnchorId = null;
                          _pendingGoToLastPage = false;
                          _pageIndex = targetPage;
                          _syncedBottomBarPaginationKey = _paginationCacheKey;
                        });
                        _persistProgress();
                      });
                    } else if (_pendingGoToLastPage ||
                        targetPage != _pageIndex ||
                        needsBottomBarSync) {
                      final shouldPersist =
                          _pendingGoToLastPage || targetPage != _pageIndex;
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (!mounted) return;
                        setState(() {
                          _pendingGoToLastPage = false;
                          _pageIndex = targetPage;
                          _syncedBottomBarPaginationKey = _paginationCacheKey;
                        });
                        if (shouldPersist) {
                          _persistProgress();
                        }
                      });
                    }
                    final safePage = targetPage;
                    final sectionInfo = _resolveActiveSection(
                      chapter: chapter,
                      pages: pages,
                      pageIndex: safePage,
                    );

                    // Synchronize vertical scroll offset AFTER fresh pagination
                    // & section boundaries are resolved for the active chapter.
                    if (_settings.scrollMode ==
                            ReaderScrollMode.verticalScroll &&
                        (_pendingVerticalScrollToPage != null ||
                            _pendingVerticalScrollToEnd)) {
                      final syncToEnd = _pendingVerticalScrollToEnd;
                      final syncTargetPage = safePage;
                      _pendingVerticalScrollToPage = null;
                      _pendingVerticalScrollToEnd = false;
                      _scheduleVerticalScrollSync(
                        targetPage: syncTargetPage,
                        sectionInfo: sectionInfo,
                        scrollToEnd: syncToEnd,
                      );
                    }

                    final miniBar = ReaderMiniStatusBar(
                      settings: _settings,
                      textColor: fgColor,
                      accentColor: linkColor,
                      chapterTitle: sectionInfo.title,
                      currentPage: sectionInfo.pageNumber,
                      totalPages: sectionInfo.totalPages,
                      bookProgress:
                          _computeBookProgress(pageIndexOverride: safePage),
                      estimatedMinutesLeft: _estimateMinutesLeft(),
                      isTop: _settings.miniBarPosition == MiniBarPosition.top,
                    );

                    Widget readingBody;
                    if (_settings.scrollMode == ReaderScrollMode.verticalScroll) {
                      final activeDoc = doc!;
                      // Render the entire active TOC section (or full chapter when
                      // there are no sub-sections) as real continuous vertical prose,
                      // live-tracking the exact page number & dog-ear bookmark as the
                      // user scrolls, with the elastic circular loader at section edges.
                      final firstBlockIdx = pages.isEmpty
                          ? 0
                          : pages[sectionInfo.sectionStartPage]
                              .startBlockIndex
                              .clamp(0, chapter.blocks.length - 1);
                      final lastBlockIdx = pages.isEmpty
                          ? (chapter.blocks.length - 1).clamp(0, 1000000)
                          : pages[(sectionInfo.sectionEndPage - 1)
                                  .clamp(0, pages.length - 1)]
                              .endBlockIndex
                              .clamp(firstBlockIdx, chapter.blocks.length - 1);
                      final sectionBlocks = chapter.blocks.isEmpty
                          ? const <DocumentBlock>[]
                          : chapter.blocks
                              .sublist(firstBlockIdx, lastBlockIdx + 1);

                      final hasPrevSection =
                          sectionInfo.sectionStartPage > 0 || _chapterIndex > 0;
                      final hasNextSection =
                          sectionInfo.sectionEndPage < pages.length ||
                              _chapterIndex + 1 < activeDoc.chapters.length;
                      final prevLabel = sectionInfo.prevSectionTitle ??
                          (_chapterIndex > 0
                              ? activeDoc.chapters[_chapterIndex - 1].title
                              : null);
                      final nextLabel = sectionInfo.nextSectionTitle ??
                          (_chapterIndex + 1 < activeDoc.chapters.length
                              ? activeDoc.chapters[_chapterIndex + 1].title
                              : null);

                      readingBody = Directionality(
                        textDirection: textDir,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            NotificationListener<ScrollNotification>(
                              onNotification: (n) {
                                if (_inlineSel != null &&
                                    n is ScrollUpdateNotification) {
                                  WidgetsBinding.instance.addPostFrameCallback(
                                    (_) {
                                      if (mounted && _inlineSel != null) {
                                        _refreshInlineSelectionGeometry();
                                      }
                                    },
                                  );
                                }
                                if (_suppressScrollPageSync ||
                                    _pendingVerticalScrollToPage != null ||
                                    _pendingVerticalScrollToEnd) {
                                  return false;
                                }
                                if (n is ScrollUpdateNotification &&
                                    sectionInfo.totalPages > 1 &&
                                    n.metrics.maxScrollExtent > 0) {
                                  final ratio = (n.metrics.pixels /
                                          n.metrics.maxScrollExtent)
                                      .clamp(0.0, 1.0);
                                  final livePage = sectionInfo
                                          .sectionStartPage +
                                      (ratio * (sectionInfo.totalPages - 1))
                                          .round();
                                  if (livePage != _pageIndex) {
                                    setState(() => _pageIndex = livePage);
                                  }
                                } else if (n is ScrollEndNotification) {
                                  _persistProgress();
                                }
                                return false;
                              },
                              child: ContinuousChapterScrollView(
                                controller: _scrollController,
                                chapterIndex: _chapterIndex,
                                transitionKey:
                                    '${_chapterIndex}_${sectionInfo.sectionStartPage}',
                                hasPreviousChapter: hasPrevSection,
                                hasNextChapter: hasNextSection,
                                previousChapterTitle: prevLabel,
                                nextChapterTitle: nextLabel,
                                accentColor: linkColor,
                                backgroundColor: bgColor,
                                textColor: fgColor,
                                onPreviousChapter: () async {
                                  if (sectionInfo.sectionStartPage > 0) {
                                    final prevEndPage =
                                        sectionInfo.sectionStartPage - 1;
                                    _suppressScrollPageSync = true;
                                    setState(() {
                                      _turningForward = false;
                                      _pageIndex = prevEndPage;
                                    });
                                    WidgetsBinding.instance
                                        .addPostFrameCallback((_) {
                                      if (!mounted ||
                                          !_scrollController.hasClients) {
                                        _suppressScrollPageSync = false;
                                        return;
                                      }
                                      _scrollController.jumpTo(
                                        _scrollController
                                            .position.maxScrollExtent,
                                      );
                                      _suppressScrollPageSync = false;
                                    });
                                    await _persistProgress();
                                  } else if (_chapterIndex > 0) {
                                    await _jumpToPosition(
                                      _chapterIndex - 1,
                                      recordHistory: false,
                                      forward: false,
                                      goToLastPage: true,
                                      scrollToEnd: true,
                                    );
                                  }
                                },
                                onNextChapter: () async {
                                  if (sectionInfo.sectionEndPage <
                                      pages.length) {
                                    _suppressScrollPageSync = true;
                                    setState(() {
                                      _turningForward = true;
                                      _pageIndex = sectionInfo.sectionEndPage;
                                    });
                                    WidgetsBinding.instance
                                        .addPostFrameCallback((_) {
                                      if (!mounted ||
                                          !_scrollController.hasClients) {
                                        _suppressScrollPageSync = false;
                                        return;
                                      }
                                      _scrollController.jumpTo(0);
                                      _suppressScrollPageSync = false;
                                    });
                                    await _persistProgress();
                                  } else if (_chapterIndex + 1 <
                                      activeDoc.chapters.length) {
                                    await _jumpToPosition(
                                      _chapterIndex + 1,
                                      pageIndex: 0,
                                      recordHistory: false,
                                      forward: true,
                                    );
                                  }
                                },
                                padding: EdgeInsets.fromLTRB(
                                  _settings.marginLeft,
                                  _settings.marginTop,
                                  _settings.marginRight,
                                  _settings.marginBottom + 28,
                                ),
                                itemCount: sectionBlocks.length,
                                itemBuilder: (context, idx) =>
                                    _DocumentBlockView(
                                  block: sectionBlocks[idx],
                                  doc: activeDoc,
                                  settings: _settings,
                                  textColor: fgColor,
                                  linkColor: linkColor,
                                  highlights: _highlightsForCurrentChapter,
                                  activeSelection: _inlineSel,
                                  activeTtsSentence:
                                      _ttsController.currentSentence,
                                  onFootnoteTap: _showFootnotePopup,
                                  onLinkTap: _handleInternalLinkTap,
                                  onHighlightTap: (
                                    hl,
                                    blockText,
                                    start,
                                    end,
                                    textKey,
                                    indentLen,
                                  ) =>
                                      _startInlineSelection(
                                    blockText: blockText,
                                    start: start,
                                    end: end,
                                    textKey: textKey,
                                    indentLen: indentLen,
                                    existing: hl,
                                  ),
                                  onStartInlineSelection: (
                                    blockText,
                                    start,
                                    end,
                                    textKey,
                                    indentLen,
                                  ) =>
                                      _startInlineSelection(
                                    blockText: blockText,
                                    start: start,
                                    end: end,
                                    textKey: textKey,
                                    indentLen: indentLen,
                                  ),
                                  onMoveInlineSelection:
                                      _onLongPressMoveSelection,
                                ),
                              ),
                            ),
                            // Soft bottom fade prevents partially visible lines
                            // from looking abruptly sliced above the mini bar.
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              height: 18,
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        bgColor.withValues(alpha: 0.0),
                                        bgColor,
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    } else {
                      final activeDoc = doc!;
                      Widget buildSpreadForPage(int startIdx) {
                        final clamped = startIdx.clamp(0, pages.length - 1);
                        final content = isDualPage
                            ? _DualPageSpread(
                                key: clamped == safePage
                                    ? const ValueKey('reader_dual_page_spread')
                                    : ValueKey('reader_dual_preview_$clamped'),
                                leftPage: pages[isRtl
                                    ? (clamped + 1 < pages.length
                                        ? clamped + 1
                                        : clamped)
                                    : clamped],
                                rightPage: (clamped + 1 < pages.length)
                                    ? pages[isRtl ? clamped : clamped + 1]
                                    : null,
                                doc: activeDoc,
                                settings: _settings,
                                textColor: fgColor,
                                linkColor: linkColor,
                                textDirection: textDir,
                                highlights: _highlightsForCurrentChapter,
                                activeSelection: _inlineSel,
                                activeTtsSentence:
                                    _ttsController.currentSentence,
                                onFootnoteTap: _showFootnotePopup,
                                onLinkTap: _handleInternalLinkTap,
                                onHighlightTap: (
                                  hl,
                                  blockText,
                                  start,
                                  end,
                                  textKey,
                                  indentLen,
                                ) =>
                                    _startInlineSelection(
                                  blockText: blockText,
                                  start: start,
                                  end: end,
                                  textKey: textKey,
                                  indentLen: indentLen,
                                  existing: hl,
                                ),
                                onStartInlineSelection: (
                                  blockText,
                                  start,
                                  end,
                                  textKey,
                                  indentLen,
                                ) =>
                                    _startInlineSelection(
                                  blockText: blockText,
                                  start: start,
                                  end: end,
                                  textKey: textKey,
                                  indentLen: indentLen,
                                ),
                                onMoveInlineSelection:
                                    _onLongPressMoveSelection,
                              )
                            : _SinglePageContent(
                                page: pages[clamped],
                                doc: activeDoc,
                                settings: _settings,
                                textColor: fgColor,
                                linkColor: linkColor,
                                textDirection: textDir,
                                highlights: _highlightsForCurrentChapter,
                                activeSelection: _inlineSel,
                                activeTtsSentence:
                                    _ttsController.currentSentence,
                                onFootnoteTap: _showFootnotePopup,
                                onLinkTap: _handleInternalLinkTap,
                                onHighlightTap: (
                                  hl,
                                  blockText,
                                  start,
                                  end,
                                  textKey,
                                  indentLen,
                                ) =>
                                    _startInlineSelection(
                                  blockText: blockText,
                                  start: start,
                                  end: end,
                                  textKey: textKey,
                                  indentLen: indentLen,
                                  existing: hl,
                                ),
                                onStartInlineSelection: (
                                  blockText,
                                  start,
                                  end,
                                  textKey,
                                  indentLen,
                                ) =>
                                    _startInlineSelection(
                                  blockText: blockText,
                                  start: start,
                                  end: end,
                                  textKey: textKey,
                                  indentLen: indentLen,
                                ),
                                onMoveInlineSelection:
                                    _onLongPressMoveSelection,
                              );
                        // Opaque paper backing so turning book pages never bleed through.
                        return ColoredBox(color: bgColor, child: content);
                      }

                      final pageWidget = buildSpreadForPage(safePage);

                      Widget? previewAdjacent;
                      if (_interactiveDragProgress.abs() > 0.008) {
                        final step = isDualPage ? 2 : 1;
                        final draggingForward = isRtl
                            ? _interactiveDragProgress > 0
                            : _interactiveDragProgress < 0;
                        final targetIdx = draggingForward
                            ? safePage + step
                            : safePage - step;
                        if (targetIdx >= 0 && targetIdx < pages.length) {
                          previewAdjacent = buildSpreadForPage(targetIdx);
                        } else if (draggingForward &&
                            _chapterIndex + 1 < activeDoc.chapters.length) {
                          previewAdjacent = ColoredBox(
                            color: bgColor,
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  activeDoc.chapters[_chapterIndex + 1].title,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: fgColor,
                                    fontSize: _settings.fontSize * 1.15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          );
                        } else if (!draggingForward && _chapterIndex > 0) {
                          previewAdjacent = ColoredBox(
                            color: bgColor,
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  activeDoc.chapters[_chapterIndex - 1].title,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: fgColor,
                                    fontSize: _settings.fontSize * 1.15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }
                      }

                      readingBody = PageTurnView(
                        pageKey: ValueKey('ch_${_chapterIndex}_p_$safePage'),
                        animation: _settings.pageTurnAnimation,
                        speed: _settings.pageTurnSpeed,
                        forward: _turningForward,
                        isRtl: isRtl,
                        pageBackColor: bgColor,
                        interactiveDragProgress: _interactiveDragProgress,
                        previewAdjacentChild: previewAdjacent,
                        handleGestures: false,
                        child: pageWidget,
                      );
                    }

                    final interactiveBody = ReaderGestureLayer(
                      config: _controls,
                      isPaginated:
                          _settings.scrollMode == ReaderScrollMode.paginated,
                      isRtl: isRtl,
                      controlsVisible: _showControls,
                      currentFontSize: _settings.fontSize,
                      currentBlueLight: _settings.blueLightFilter,
                      onCommand: _executeCommand,
                      onSoftwareBrightnessChanged: (b) => _updateControls(
                        _controls.copyWith(softwareBrightness: b),
                      ),
                      onFontSizeChanged: (size) => _updateSettings(
                        _settings.copyWith(fontSize: size),
                      ),
                      onBlueLightChanged: (bl) => _updateSettings(
                        _settings.copyWith(blueLightFilter: bl),
                      ),
                      onUserInteraction: _resetKeepAwakeTimer,
                      onHorizontalDragProgress: (progress) {
                        if ((_interactiveDragProgress - progress).abs() > 0.005) {
                          setState(() => _interactiveDragProgress = progress);
                        }
                      },
                      onHorizontalDragFinished: () {
                        if (_interactiveDragProgress != 0.0) {
                          setState(() => _interactiveDragProgress = 0.0);
                        }
                      },
                      child: readingBody,
                    );

                    return SafeArea(
                      top: !_settings.immersiveFullscreen,
                      bottom: !_settings.immersiveFullscreen,
                      child: Column(
                        children: [
                          if (_settings.miniBarPosition == MiniBarPosition.top)
                            miniBar,
                          Expanded(child: interactiveBody),
                          if (_settings.miniBarPosition ==
                              MiniBarPosition.bottom)
                            miniBar,
                        ],
                      ),
                    );
                  },
                ),

              // Realistic folded-paper dog-ear bookmark corner (Moon+ Reader style)
              if (_bookmarkForCurrentPage != null && !_loading && _error == null)
                Positioned(
                  top: _settings.immersiveFullscreen ? 0 : topInset,
                  right: 0,
                  child: IgnorePointer(
                    child: CustomPaint(
                      key: const ValueKey('dog_ear_bookmark_indicator'),
                      size: const Size(46, 46),
                      painter: _DogEarCornerPainter(
                        accentColor: theme.colorScheme.primary,
                        paperColor: bgColor,
                      ),
                    ),
                  ),
                ),

              // Rolling Blind auto-scroll curtain overlay
              if (_autoScrollActive &&
                  _autoScrollSettings.mode == AutoScrollMode.rollingBlind)
                Positioned.fill(
                  child: RollingBlindCurtain(
                    progress: _rollingBlindProgress,
                    accentColor: linkColor,
                    isDarkPage: isDarkPage,
                  ),
                ),

              // Blue-light amber eye-care filter overlay
              Positioned.fill(
                child: BlueLightFilterOverlay(
                  strength: _settings.blueLightFilter,
                ),
              ),

              // Ultra-dim software brightness veil below hardware minimum
              Positioned.fill(
                child: SoftwareDimmerOverlay(
                  brightness: _controls.softwareBrightness,
                ),
              ),

              // Top overlay AppBar (edge-to-edge behind status bar, dark-aware)
              if (_showControls && !_loading && _error == null)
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
                                    doc?.title ?? _book.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  if (_isQuickRead)
                                    Text(
                                      'Quick Read · Not on Shelf',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        color: theme.colorScheme.primary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    )
                                  else if (chapter != null)
                                    Text(
                                      _resolveActiveSection(
                                        chapter: chapter,
                                        pages: _cachedPages,
                                        pageIndex: _pageIndex,
                                      ).title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        color:
                                            theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (_isQuickRead)
                              Padding(
                                padding: const EdgeInsets.only(right: 4),
                                child: TextButton.icon(
                                  key: const ValueKey(
                                    'quick_read_add_to_shelf_button',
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
                              ),
                            PopupMenuButton<String>(
                              tooltip: 'More reader options',
                              icon: const Icon(Icons.more_vert_rounded),
                              onSelected: (value) {
                                switch (value) {
                                  case 'search':
                                    _showSearchSheet();
                                  case 'controls':
                                    _showControlsSheet();
                                  case 'annotations':
                                    _showAnnotationsDrawer();
                                  case 'goto':
                                    _showGoToDialog();
                                  case 'scroll_mode':
                                    _updateSettings(
                                      _settings.copyWith(
                                        scrollMode: _settings.scrollMode ==
                                                ReaderScrollMode.paginated
                                            ? ReaderScrollMode.verticalScroll
                                            : ReaderScrollMode.paginated,
                                      ),
                                    );
                                }
                              },
                              itemBuilder: (_) => [
                                const PopupMenuItem(
                                  value: 'search',
                                  child: ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(Icons.search_rounded),
                                    title: Text('Search in Book'),
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: 'controls',
                                  child: ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(Icons.touch_app_outlined),
                                    title: Text('Controls & Tap Zones'),
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: 'annotations',
                                  child: ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(Icons.bookmarks_outlined),
                                    title: Text('Bookmarks & Notes'),
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: 'goto',
                                  child: ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(Icons.swap_horiz_rounded),
                                    title: Text('Go to Page / Chapter'),
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'scroll_mode',
                                  child: ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(
                                      _settings.scrollMode ==
                                              ReaderScrollMode.paginated
                                          ? Icons.swap_vert_rounded
                                          : Icons.auto_stories_outlined,
                                    ),
                                    title: Text(
                                      _settings.scrollMode ==
                                              ReaderScrollMode.paginated
                                          ? 'Switch to Vertical Scroll'
                                          : 'Switch to Paginated',
                                    ),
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

              // Floating right-edge quick actions (Controls & Search)
              if (_showControls && !_loading && _error == null)
                Positioned(
                  top: topInset + 60,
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
                            key: const ValueKey('reader_controls_button'),
                            tooltip: 'Controls, tap zones & ergonomics',
                            style: IconButton.styleFrom(
                              backgroundColor:
                                  theme.colorScheme.secondaryContainer,
                              foregroundColor:
                                  theme.colorScheme.onSecondaryContainer,
                              minimumSize: const Size(38, 38),
                              padding: EdgeInsets.zero,
                            ),
                            onPressed: _showControlsSheet,
                            icon: const Icon(
                              Icons.touch_app_outlined,
                              size: 20,
                            ),
                          ),
                          const SizedBox(height: 6),
                          IconButton(
                            key: const ValueKey('reader_search_button'),
                            tooltip: 'Search in book',
                            style: IconButton.styleFrom(
                              backgroundColor:
                                  theme.colorScheme.tertiaryContainer,
                              foregroundColor:
                                  theme.colorScheme.onTertiaryContainer,
                              minimumSize: const Size(38, 38),
                              padding: EdgeInsets.zero,
                            ),
                            onPressed: _showSearchSheet,
                            icon: const Icon(Icons.search_rounded, size: 20),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // Bottom reader panel: extends edge-to-edge to the very bottom behind system gesture bar
              if (_showControls && !_loading && _error == null)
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
                          if (doc != null && doc.chapters.isNotEmpty)
                            ColoredBox(
                              color: theme.colorScheme.surfaceContainerLow
                                  .withValues(alpha: 0.7),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      6,
                                      2,
                                      6,
                                      0,
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              key: const ValueKey(
                                                'reader_history_back',
                                              ),
                                              tooltip: 'History back',
                                              visualDensity:
                                                  VisualDensity.compact,
                                              onPressed: _backHistory.isNotEmpty
                                                  ? _navigateBack
                                                  : null,
                                              icon: const Icon(
                                                Icons.undo_rounded,
                                                size: 19,
                                              ),
                                            ),
                                            IconButton(
                                              key: const ValueKey(
                                                'reader_history_forward',
                                              ),
                                              tooltip: 'History forward',
                                              visualDensity:
                                                  VisualDensity.compact,
                                              onPressed:
                                                  _forwardHistory.isNotEmpty
                                                      ? _navigateForward
                                                      : null,
                                              icon: const Icon(
                                                Icons.redo_rounded,
                                                size: 19,
                                              ),
                                            ),
                                          ],
                                        ),
                                        TextButton.icon(
                                          key: const ValueKey(
                                            'reader_goto_button',
                                          ),
                                          style: TextButton.styleFrom(
                                            visualDensity:
                                                VisualDensity.compact,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 4,
                                            ),
                                          ),
                                          onPressed: _showGoToDialog,
                                          icon: const Icon(
                                            Icons.swap_horiz_rounded,
                                            size: 15,
                                          ),
                                          label: Text(
                                            'Ch ${_chapterIndex + 1}/${doc.chapters.length} · '
                                            'P ${_pageIndex + 1}/${_cachedPages.isEmpty ? 1 : _cachedPages.length}',
                                            style: theme.textTheme.labelMedium,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: _settings.scrollMode ==
                                                  ReaderScrollMode.paginated
                                              ? 'Switch to Vertical Scroll'
                                              : 'Switch to Paginated',
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () => _updateSettings(
                                            _settings.copyWith(
                                              scrollMode: _settings.scrollMode ==
                                                      ReaderScrollMode.paginated
                                                  ? ReaderScrollMode
                                                      .verticalScroll
                                                  : ReaderScrollMode.paginated,
                                            ),
                                          ),
                                          icon: Icon(
                                            _settings.scrollMode ==
                                                    ReaderScrollMode.paginated
                                                ? Icons.swap_vert_rounded
                                                : Icons.auto_stories_outlined,
                                            size: 19,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      4,
                                      0,
                                      4,
                                      2,
                                    ),
                                    child: Row(
                                      children: [
                                        IconButton(
                                          tooltip: 'Previous chapter',
                                          visualDensity: VisualDensity.compact,
                                          onPressed: _chapterIndex > 0
                                              ? () => _jumpToPosition(
                                                    _chapterIndex - 1,
                                                    forward: false,
                                                  )
                                              : null,
                                          icon: const Icon(
                                            Icons.chevron_left_rounded,
                                          ),
                                        ),
                                        Expanded(
                                          child: Slider(
                                            value: (_cachedPages.length > 1
                                                    ? _pageIndex
                                                    : _chapterIndex)
                                                .toDouble()
                                                .clamp(
                                                  0,
                                                  ((_cachedPages.length > 1
                                                              ? _cachedPages
                                                                  .length
                                                              : doc.chapters
                                                                  .length) -
                                                          1)
                                                      .clamp(0, 100000)
                                                      .toDouble(),
                                                ),
                                            min: 0,
                                            max: ((_cachedPages.length > 1
                                                        ? _cachedPages.length
                                                        : doc.chapters.length) -
                                                    1)
                                                .clamp(1, 100000)
                                                .toDouble(),
                                            onChanged: (v) {
                                              if (_cachedPages.length > 1) {
                                                final nextPage = v.round();
                                                setState(() {
                                                  _turningForward =
                                                      nextPage >= _pageIndex;
                                                  _pageIndex = nextPage;
                                                  if (_settings.scrollMode ==
                                                      ReaderScrollMode
                                                          .verticalScroll) {
                                                    _pendingVerticalScrollToEnd =
                                                        false;
                                                    _pendingVerticalScrollToPage =
                                                        nextPage;
                                                    _suppressScrollPageSync =
                                                        true;
                                                  }
                                                });
                                                _persistProgress();
                                              } else {
                                                _jumpToPosition(v.round());
                                              }
                                            },
                                          ),
                                        ),
                                        InkWell(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          onTap: _showGoToDialog,
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 4,
                                            ),
                                            child: Text(
                                              _formatBookPercent(
                                                _computeBookProgress(),
                                              ),
                                              style: theme.textTheme.labelMedium
                                                  ?.copyWith(
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Next chapter',
                                          visualDensity: VisualDensity.compact,
                                          onPressed: _chapterIndex + 1 <
                                                  doc.chapters.length
                                              ? () => _jumpToPosition(
                                                    _chapterIndex + 1,
                                                    forward: true,
                                                  )
                                              : null,
                                          icon: const Icon(
                                            Icons.chevron_right_rounded,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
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
                                  key: const ValueKey('reader_theme_button'),
                                  tooltip: 'Visual & typography options',
                                  onPressed: _showVisualOptionsSheet,
                                  icon: const Icon(Icons.tune_rounded),
                                ),
                                IconButton(
                                  key: const ValueKey(
                                    'reader_day_night_button',
                                  ),
                                  tooltip: 'Day / Night toggle',
                                  onPressed: _toggleDayNight,
                                  icon: Icon(
                                    (_activeTheme?.isDark ?? false)
                                        ? Icons.light_mode_outlined
                                        : Icons.dark_mode_outlined,
                                  ),
                                ),
                                IconButton(
                                  key: const ValueKey('reader_tts_button'),
                                  tooltip: 'Read Aloud (TTS)',
                                  color: _ttsController.isActive
                                      ? theme.colorScheme.primary
                                      : null,
                                  onPressed: _showTtsStudioSheet,
                                  icon: const Icon(Icons.volume_up_outlined),
                                ),
                                IconButton(
                                  key: const ValueKey(
                                    'reader_autoscroll_button',
                                  ),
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
                                  key: const ValueKey('reader_toc_button'),
                                  tooltip: 'Table of Contents',
                                  onPressed: _showTocSheet,
                                  icon: const Icon(
                                    Icons.format_list_bulleted_rounded,
                                  ),
                                ),
                                IconButton(
                                  key: const ValueKey('reader_bookmark_toggle'),
                                  tooltip: _bookmarkForCurrentPage != null
                                      ? 'Remove bookmark'
                                      : 'Bookmark page',
                                  onPressed: _quickAddBookmark,
                                  icon: Icon(
                                    _bookmarkForCurrentPage != null
                                        ? Icons.bookmark_rounded
                                        : Icons.bookmark_border_rounded,
                                    color: _bookmarkForCurrentPage != null
                                        ? theme.colorScheme.primary
                                        : null,
                                  ),
                                ),
                                IconButton(
                                  key: const ValueKey(
                                    'reader_annotations_button',
                                  ),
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
              // Floating Auto-Scroll pill
              if (_autoScrollActive && !_showControls)
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: bottomInset + 14,
                  child: AutoScrollControlBar(
                    settings: _autoScrollSettings,
                    isPaused: _autoScrollPaused,
                    onTogglePause: _toggleAutoScrollPause,
                    onSpeedChanged: (v) => _updateAutoScrollSettings(
                      _autoScrollSettings.copyWith(speed: v),
                    ),
                    onModeChanged: (mode) {
                      _updateAutoScrollSettings(
                        _autoScrollSettings.copyWith(mode: mode),
                      );
                      if (mode == AutoScrollMode.pixelSmooth ||
                          mode == AutoScrollMode.byLine) {
                        _updateSettings(
                          _settings.copyWith(
                            scrollMode: ReaderScrollMode.verticalScroll,
                          ),
                        );
                      } else {
                        _updateSettings(
                          _settings.copyWith(
                            scrollMode: ReaderScrollMode.paginated,
                          ),
                        );
                      }
                    },
                    onStop: _stopAutoScroll,
                  ),
                ),

              // Floating TTS Read Aloud mini-bar
              if (_ttsController.isActive && !_showControls)
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: bottomInset + 14,
                  child: TtsFloatingMiniBar(
                    controller: _ttsController,
                    onOpenStudio: _showTtsStudioSheet,
                  ),
                ),

              // Draggable Start/End Teardrop Selection Handles & Moon+ Reader
              // 3-row Floating Inline Highlight Toolbar (EPUB, TXT, FB2, MOBI, DOCX, HTML, MD)
              if (_inlineSel != null) ...[
                if (_inlineStartHandleAnchor != null)
                  Positioned(
                    left: (_inlineStartHandleAnchor!.dx -
                            SelectionHandlePin.hitWidth * 0.5)
                        .clamp(
                          0.0,
                          (MediaQuery.sizeOf(context).width -
                                  SelectionHandlePin.hitWidth)
                              .clamp(0.0, double.infinity),
                        ),
                    top: (_inlineStartHandleAnchor!.dy - 7.0).clamp(
                      0.0,
                      (MediaQuery.sizeOf(context).height -
                              SelectionHandlePin.hitHeight)
                          .clamp(0.0, double.infinity),
                    ),
                    child: SelectionHandlePin(
                      key: const ValueKey('reflow_sel_handle_start'),
                      isStart: true,
                      color: const Color(0xFF2196F3),
                      onPanStart: (details) {
                        _activeHandleGlobalPos =
                            details.globalPosition - const Offset(0, 14);
                      },
                      onPanUpdate: (d) => _dragInlineSelectionHandle(
                        isStart: true,
                        delta: d.delta,
                      ),
                      onPanEnd: (_) => _activeHandleGlobalPos = null,
                    ),
                  ),
                if (_inlineEndHandleAnchor != null)
                  Positioned(
                    left: (_inlineEndHandleAnchor!.dx -
                            SelectionHandlePin.hitWidth * 0.5)
                        .clamp(
                          0.0,
                          (MediaQuery.sizeOf(context).width -
                                  SelectionHandlePin.hitWidth)
                              .clamp(0.0, double.infinity),
                        ),
                    top: (_inlineEndHandleAnchor!.dy - 7.0).clamp(
                      0.0,
                      (MediaQuery.sizeOf(context).height -
                              SelectionHandlePin.hitHeight)
                          .clamp(0.0, double.infinity),
                    ),
                    child: SelectionHandlePin(
                      key: const ValueKey('reflow_sel_handle_end'),
                      isStart: false,
                      color: const Color(0xFF2196F3),
                      onPanStart: (details) {
                        _activeHandleGlobalPos =
                            details.globalPosition - const Offset(0, 14);
                      },
                      onPanUpdate: (d) => _dragInlineSelectionHandle(
                        isStart: false,
                        delta: d.delta,
                      ),
                      onPanEnd: (_) => _activeHandleGlobalPos = null,
                    ),
                  ),
                Positioned.fill(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final vw = constraints.maxWidth;
                      final vh = constraints.maxHeight;
                      final pad = MediaQuery.paddingOf(context);
                      const tw = InlineHighlightToolbar.preferredWidth;
                      const th = InlineHighlightToolbar.preferredHeight;
                      final bounds = _inlineSelBounds;

                      final minTop = pad.top + 10.0;
                      final maxTop =
                          (vh - pad.bottom - th - 14.0).clamp(minTop, vh);

                      var left = ((vw - tw) / 2)
                          .clamp(10.0, (vw - tw - 10.0).clamp(10.0, vw));
                      var top = minTop + 12.0;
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

                      final activeSel = _inlineSel!;
                      return Stack(
                        children: [
                          Positioned(
                            left: left,
                            top: top,
                            child: InlineHighlightToolbar(
                              selectedColorValue: activeSel.colorValue,
                              selectedStyle: activeSel.style,
                              isEditingExisting:
                                  activeSel.existingHighlight != null,
                              onStyleSelected: (style) {
                                setState(() {
                                  _lastHighlightStyle = style;
                                  _inlineSel = activeSel.copyWith(style: style);
                                });
                                if (activeSel.existingHighlight != null) {
                                  unawaited(
                                    _commitInlineHighlight(clearAfter: false),
                                  );
                                }
                              },
                              onColorSelected: (colorVal) {
                                setState(() {
                                  _lastHighlightColorValue = colorVal;
                                  _inlineSel =
                                      activeSel.copyWith(colorValue: colorVal);
                                });
                                unawaited(
                                  _commitInlineHighlight(clearAfter: true),
                                );
                              },
                              onCopy: () {
                                final txt = activeSel.selectedText;
                                if (txt.isNotEmpty) {
                                  Clipboard.setData(ClipboardData(text: txt));
                                  _showReaderSnackBar('Copied to clipboard');
                                }
                                _clearInlineSelection();
                              },
                              onHighlight: () => _commitInlineHighlight(),
                              onNote: () {
                                final txt = activeSel.selectedText;
                                final existing = activeSel.existingHighlight;
                                final hStart = activeSel.start;
                                final hEnd = activeSel.end;
                                _clearInlineSelection();
                                _openTextActionSheet(
                                  txt,
                                  existing: existing,
                                  hintStart: hStart,
                                  hintEnd: hEnd,
                                );
                              },
                              onDictionary: () => _showInlineDictionaryPopup(
                                activeSel.selectedText,
                              ),
                              onMore: () {
                                final txt = activeSel.selectedText;
                                final existing = activeSel.existingHighlight;
                                final hStart = activeSel.start;
                                final hEnd = activeSel.end;
                                _clearInlineSelection();
                                _openTextActionSheet(
                                  txt,
                                  existing: existing,
                                  hintStart: hStart,
                                  hintEnd: hEnd,
                                );
                              },
                              onShare: () {
                                final txt = activeSel.selectedText;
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
              ],

              // First-open Tap-Zone & Gesture Guide Overlay
              if (_showGestureGuide && !_loading && _error == null)
                Positioned.fill(
                  child: ReaderTapZoneOverlay(
                    config: _controls,
                    isPaginated:
                        _settings.scrollMode == ReaderScrollMode.paginated,
                    onDismiss: _dismissGestureGuide,
                  ),
                ),
            ],
          ),
        ),
      ),
      ),
      ),
    );
  }
}

class _SinglePageContent extends StatelessWidget {
  const _SinglePageContent({
    required this.page,
    required this.doc,
    required this.settings,
    required this.textColor,
    required this.linkColor,
    required this.textDirection,
    required this.highlights,
    required this.activeSelection,
    required this.activeTtsSentence,
    required this.onFootnoteTap,
    required this.onLinkTap,
    required this.onHighlightTap,
    required this.onStartInlineSelection,
    required this.onMoveInlineSelection,
  });

  final RenderedPage page;
  final ParsedBookDocument doc;
  final ReaderSettings settings;
  final Color textColor;
  final Color linkColor;
  final TextDirection textDirection;
  final List<Highlight> highlights;
  final _ReflowableInlineSelection? activeSelection;
  final String? activeTtsSentence;
  final ValueChanged<String> onFootnoteTap;
  final ValueChanged<String> onLinkTap;
  final _ReflowableHighlightTapCallback onHighlightTap;
  final _ReflowableInlineSelectStartCallback onStartInlineSelection;
  final ValueChanged<Offset> onMoveInlineSelection;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: textDirection,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          settings.marginLeft,
          settings.marginTop,
          settings.marginRight,
          settings.marginBottom,
        ),
        child: ClipRect(
          child: SingleChildScrollView(
            physics: const NeverScrollableScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final block in page.blocks)
                  _DocumentBlockView(
                    block: block,
                    doc: doc,
                    settings: settings,
                    textColor: textColor,
                    linkColor: linkColor,
                    highlights: highlights,
                    activeSelection: activeSelection,
                    activeTtsSentence: activeTtsSentence,
                    onFootnoteTap: onFootnoteTap,
                    onLinkTap: onLinkTap,
                    onHighlightTap: onHighlightTap,
                    onStartInlineSelection: onStartInlineSelection,
                    onMoveInlineSelection: onMoveInlineSelection,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DualPageSpread extends StatelessWidget {
  const _DualPageSpread({
    super.key,
    required this.leftPage,
    required this.rightPage,
    required this.doc,
    required this.settings,
    required this.textColor,
    required this.linkColor,
    required this.textDirection,
    required this.highlights,
    required this.activeSelection,
    required this.activeTtsSentence,
    required this.onFootnoteTap,
    required this.onLinkTap,
    required this.onHighlightTap,
    required this.onStartInlineSelection,
    required this.onMoveInlineSelection,
  });

  final RenderedPage leftPage;
  final RenderedPage? rightPage;
  final ParsedBookDocument doc;
  final ReaderSettings settings;
  final Color textColor;
  final Color linkColor;
  final TextDirection textDirection;
  final List<Highlight> highlights;
  final _ReflowableInlineSelection? activeSelection;
  final String? activeTtsSentence;
  final ValueChanged<String> onFootnoteTap;
  final ValueChanged<String> onLinkTap;
  final _ReflowableHighlightTapCallback onHighlightTap;
  final _ReflowableInlineSelectStartCallback onStartInlineSelection;
  final ValueChanged<Offset> onMoveInlineSelection;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: _SinglePageContent(
            page: leftPage,
            doc: doc,
            settings: settings,
            textColor: textColor,
            linkColor: linkColor,
            textDirection: textDirection,
            highlights: highlights,
            activeSelection: activeSelection,
            activeTtsSentence: activeTtsSentence,
            onFootnoteTap: onFootnoteTap,
            onLinkTap: onLinkTap,
            onHighlightTap: onHighlightTap,
            onStartInlineSelection: onStartInlineSelection,
            onMoveInlineSelection: onMoveInlineSelection,
          ),
        ),
        // Subtle book gutter shadow between spread columns
        Container(
          width: 20,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Colors.transparent,
                textColor.withValues(alpha: 0.08),
                Colors.transparent,
              ],
            ),
          ),
        ),
        Expanded(
          child: rightPage != null
              ? _SinglePageContent(
                  page: rightPage!,
                  doc: doc,
                  settings: settings,
                  textColor: textColor,
                  linkColor: linkColor,
                  textDirection: textDirection,
                  highlights: highlights,
                  activeSelection: activeSelection,
                  activeTtsSentence: activeTtsSentence,
                  onFootnoteTap: onFootnoteTap,
                  onLinkTap: onLinkTap,
                  onHighlightTap: onHighlightTap,
                  onStartInlineSelection: onStartInlineSelection,
                  onMoveInlineSelection: onMoveInlineSelection,
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

class _DocumentBlockView extends StatefulWidget {
  const _DocumentBlockView({
    required this.block,
    required this.doc,
    required this.settings,
    required this.textColor,
    required this.linkColor,
    required this.highlights,
    this.activeSelection,
    this.activeTtsSentence,
    required this.onFootnoteTap,
    required this.onLinkTap,
    required this.onHighlightTap,
    required this.onStartInlineSelection,
    required this.onMoveInlineSelection,
  });

  final DocumentBlock block;
  final ParsedBookDocument doc;
  final ReaderSettings settings;
  final Color textColor;
  final Color linkColor;
  final List<Highlight> highlights;
  final _ReflowableInlineSelection? activeSelection;
  final String? activeTtsSentence;
  final ValueChanged<String> onFootnoteTap;
  final ValueChanged<String> onLinkTap;
  final _ReflowableHighlightTapCallback onHighlightTap;
  final _ReflowableInlineSelectStartCallback onStartInlineSelection;
  final ValueChanged<Offset> onMoveInlineSelection;

  @override
  State<_DocumentBlockView> createState() => _DocumentBlockViewState();
}

class _DocumentBlockViewState extends State<_DocumentBlockView> {
  final GlobalKey _textKey = GlobalKey();
  final List<TapGestureRecognizer> _recognizers = [];

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  TapGestureRecognizer _trackTap(VoidCallback onTap) {
    final r = TapGestureRecognizer()..onTap = onTap;
    _recognizers.add(r);
    return r;
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  TextStyle _applyHighlightStyle(
    TextStyle base,
    Color hlColor,
    HighlightStyle style,
  ) {
    return switch (style) {
      HighlightStyle.highlight => base.copyWith(
          backgroundColor: hlColor.withValues(alpha: 0.44),
        ),
      HighlightStyle.underline => base.copyWith(
          decoration: TextDecoration.underline,
          decorationColor: hlColor,
          decorationThickness: 2.4,
        ),
      HighlightStyle.strikethrough => base.copyWith(
          decoration: TextDecoration.lineThrough,
          decorationColor: hlColor,
          decorationThickness: 2.2,
        ),
      HighlightStyle.squiggly => base.copyWith(
          decoration: TextDecoration.underline,
          decorationStyle: TextDecorationStyle.wavy,
          decorationColor: hlColor,
          decorationThickness: 2.4,
        ),
    };
  }

  List<InlineSpan> _sliceRunWithBlockMarks({
    required String runText,
    required int runStart,
    required int runEnd,
    required TextStyle runStyle,
    required String fullBlockText,
    required int indentLen,
    required List<
        ({
          int start,
          int end,
          Highlight? hl,
          _ReflowableInlineSelection? liveSel,
          bool isTts,
        })> marks,
    String? linkHref,
  }) {
    if (runText.isEmpty) return const [];
    final spans = <InlineSpan>[];
    var cursor = 0;

    TapGestureRecognizer? makeLinkRecognizer() => linkHref != null
        ? _trackTap(() => widget.onLinkTap(linkHref))
        : null;

    for (final mark in marks) {
      if (mark.end <= runStart) continue;
      if (mark.start >= runEnd) break;

      final localStart = (mark.start - runStart).clamp(cursor, runText.length);
      final localEnd = (mark.end - runStart).clamp(localStart, runText.length);
      if (localEnd <= localStart) continue;

      if (localStart > cursor) {
        spans.add(
          TextSpan(
            text: runText.substring(cursor, localStart),
            style: runStyle,
            recognizer: makeLinkRecognizer(),
          ),
        );
      }

      if (mark.isTts) {
        spans.add(
          TextSpan(
            text: runText.substring(localStart, localEnd),
            style: runStyle.copyWith(
              backgroundColor: widget.linkColor.withValues(alpha: 0.28),
              fontWeight: FontWeight.w600,
            ),
            recognizer: makeLinkRecognizer(),
          ),
        );
      } else if (mark.liveSel != null) {
        final live = mark.liveSel!;
        final decoratedStyle = _applyHighlightStyle(
          runStyle,
          Color(live.colorValue),
          live.style,
        );
        spans.add(
          TextSpan(
            text: runText.substring(localStart, localEnd),
            style: decoratedStyle,
          ),
        );
      } else if (mark.hl != null) {
        final hl = mark.hl!;
        final decoratedStyle = _applyHighlightStyle(
          runStyle,
          Color(hl.colorValue),
          hl.style,
        );
        spans.add(
          TextSpan(
            text: runText.substring(localStart, localEnd),
            style: decoratedStyle,
            recognizer: _trackTap(
              () => widget.onHighlightTap(
                hl,
                fullBlockText,
                mark.start,
                mark.end,
                _textKey,
                indentLen,
              ),
            ),
          ),
        );
      }
      cursor = localEnd;
    }

    if (cursor < runText.length) {
      spans.add(
        TextSpan(
          text: runText.substring(cursor),
          style: runStyle,
          recognizer: makeLinkRecognizer(),
        ),
      );
    }
    return spans;
  }

  ({int start, int end})? _extractWordBounds(
    String fullBlockText,
    int indentLen,
    Offset localPos,
  ) {
    final trimmed = fullBlockText.trim();
    if (trimmed.isEmpty) return null;
    final renderObj = _textKey.currentContext?.findRenderObject();
    if (renderObj is RenderParagraph) {
      final pos = renderObj.getPositionForOffset(localPos);
      final offset = (pos.offset - indentLen).clamp(0, fullBlockText.length);
      final wordChar = RegExp(r"[\p{L}\p{N}'\-]", unicode: true);
      var start = offset;
      var end = offset;
      if (start > 0 &&
          (start == fullBlockText.length ||
              !wordChar.hasMatch(fullBlockText[start]))) {
        start--;
        end = start;
      }
      while (start > 0 && wordChar.hasMatch(fullBlockText[start - 1])) {
        start--;
      }
      while (end < fullBlockText.length &&
          wordChar.hasMatch(fullBlockText[end])) {
        end++;
      }
      if (end > start && fullBlockText.substring(start, end).trim().isNotEmpty) {
        return (start: start, end: end);
      }
    }
    // Fallback: select the first word of the block
    final firstWord = RegExp(r"\S+").firstMatch(fullBlockText);
    if (firstWord != null) {
      return (start: firstWord.start, end: firstWord.end);
    }
    return (start: 0, end: fullBlockText.length);
  }

  @override
  Widget build(BuildContext context) {
    _disposeRecognizers();
    final block = widget.block;
    final settings = widget.settings;
    final textColor = widget.textColor;
    final linkColor = widget.linkColor;

    if (block.type == DocumentBlockType.divider) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Divider(color: textColor.withValues(alpha: 0.22)),
      );
    }

    if (block.type == DocumentBlockType.image) {
      final bytes =
          block.imageKey != null ? widget.doc.images[block.imageKey] : null;
      if (bytes == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          children: [
            GestureDetector(
              key: ValueKey('reader_inline_image_${block.imageKey}'),
              behavior: HitTestBehavior.opaque,
              onLongPress: () {
                HapticFeedback.mediumImpact();
                showReaderImageViewer(
                  context,
                  imageBytes: bytes,
                  caption: block.caption,
                  title: widget.doc.title,
                );
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: 48,
                  minHeight: 48,
                  maxHeight: 260,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.memory(bytes, fit: BoxFit.contain),
                ),
              ),
            ),
            if (block.caption != null && block.caption!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                block.caption!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: textColor.withValues(alpha: 0.7),
                  fontSize: settings.fontSize * 0.78,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ],
        ),
      );
    }

    final baseStyle = ChapterPaginator.textStyleForBlock(
      block.type,
      settings,
      color: textColor,
    );
    final isHeading = block.type == DocumentBlockType.heading1 ||
        block.type == DocumentBlockType.heading2 ||
        block.type == DocumentBlockType.heading3;

    final indentPrefix = (block.type == DocumentBlockType.paragraph &&
            !block.isContinuation &&
            settings.firstLineIndent > 0)
        ? '\u2003' *
            (settings.firstLineIndent / (settings.fontSize * 0.9))
                .round()
                .clamp(1, 4)
        : '';

    final fullBlockText = block.runs.map((r) => r.text).join();
    final fullBlockLower = fullBlockText.toLowerCase();
    final ttsQuery = widget.activeTtsSentence?.trim().toLowerCase() ?? '';
    final activeSel = (widget.activeSelection != null &&
            widget.activeSelection!.blockText == fullBlockText)
        ? widget.activeSelection
        : null;

    final blockMarks = <({
      int start,
      int end,
      Highlight? hl,
      _ReflowableInlineSelection? liveSel,
      bool isTts,
    })>[];

    if (ttsQuery.length >= 2) {
      final ttsIdx = fullBlockLower.indexOf(ttsQuery);
      if (ttsIdx >= 0) {
        blockMarks.add((
          start: ttsIdx,
          end: ttsIdx + ttsQuery.length,
          hl: null,
          liveSel: null,
          isTts: true,
        ));
      }
    }

    for (final hl in widget.highlights) {
      // When editing this exact highlight inline, draw the live selection range instead.
      if (activeSel?.existingHighlight?.id == hl.id) continue;
      final q = hl.selectedText.trim().toLowerCase();
      if (q.isEmpty) continue;

      // Prefer exact stored offset if it still matches this block cleanly so
      // highlighting a common word doesn't light up every copy in the paragraph.
      if (hl.startOffset >= 0 &&
          hl.endOffset > hl.startOffset &&
          hl.endOffset <= fullBlockText.length &&
          fullBlockLower
                  .substring(hl.startOffset, hl.endOffset)
                  .trim() ==
              q) {
        blockMarks.add((
          start: hl.startOffset,
          end: hl.endOffset,
          hl: hl,
          liveSel: null,
          isTts: false,
        ));
        continue;
      }

      if (q.length < 2) continue;
      var searchFrom = 0;
      while (searchFrom < fullBlockLower.length) {
        final idx = fullBlockLower.indexOf(q, searchFrom);
        if (idx < 0) break;
        blockMarks.add((
          start: idx,
          end: idx + q.length,
          hl: hl,
          liveSel: null,
          isTts: false,
        ));
        searchFrom = idx + q.length;
      }
    }

    if (activeSel != null && activeSel.end > activeSel.start) {
      // Remove any saved mark fully inside the live selection so live color/style shows cleanly.
      blockMarks.removeWhere(
        (m) =>
            !m.isTts &&
            m.start < activeSel.end &&
            m.end > activeSel.start,
      );
      blockMarks.add((
        start: activeSel.start.clamp(0, fullBlockText.length),
        end: activeSel.end.clamp(0, fullBlockText.length),
        hl: null,
        liveSel: activeSel,
        isTts: false,
      ));
    }

    blockMarks.sort((a, b) => a.start.compareTo(b.start));

    final spans = <InlineSpan>[
      if (indentPrefix.isNotEmpty) TextSpan(text: indentPrefix, style: baseStyle),
    ];

    String? singleBlockLinkHref;
    final nonEmptyRuns =
        block.runs.where((r) => r.text.trim().isNotEmpty).toList();
    if (nonEmptyRuns.isNotEmpty &&
        nonEmptyRuns.every((r) =>
            r.footnoteId == null &&
            r.linkHref != null &&
            r.linkHref!.isNotEmpty &&
            r.linkHref == nonEmptyRuns.first.linkHref)) {
      singleBlockLinkHref = nonEmptyRuns.first.linkHref;
    }

    var runOffset = 0;
    for (final run in block.runs) {
      final isLink = run.linkHref != null && run.linkHref!.isNotEmpty;
      final runStyle = baseStyle.copyWith(
        fontSize: run.footnoteId != null
            ? (baseStyle.fontSize ?? settings.fontSize) * 0.82
            : baseStyle.fontSize,
        color: (run.footnoteId != null || isLink) ? linkColor : textColor,
        fontWeight:
            (isHeading || run.bold) ? FontWeight.w700 : baseStyle.fontWeight,
        fontStyle: run.italic ? FontStyle.italic : baseStyle.fontStyle,
        decoration: (run.underline || run.footnoteId != null || isLink)
            ? TextDecoration.underline
            : TextDecoration.none,
        decorationColor: isLink ? linkColor.withValues(alpha: 0.65) : null,
        fontFamily: run.monospace ? 'monospace' : baseStyle.fontFamily,
      );
      final runEnd = runOffset + run.text.length;

      if (run.footnoteId != null || blockMarks.isEmpty) {
        TapGestureRecognizer? recognizer;
        if (run.footnoteId != null) {
          recognizer = _trackTap(() => widget.onFootnoteTap(run.footnoteId!));
        } else if (isLink && singleBlockLinkHref == null) {
          recognizer = _trackTap(() => widget.onLinkTap(run.linkHref!));
        }
        spans.add(
          TextSpan(
            text: run.text,
            recognizer: recognizer,
            style: runStyle,
          ),
        );
      } else {
        spans.addAll(
          _sliceRunWithBlockMarks(
            runText: run.text,
            runStart: runOffset,
            runEnd: runEnd,
            runStyle: runStyle,
            fullBlockText: fullBlockText,
            indentLen: indentPrefix.length,
            marks: blockMarks,
            linkHref: (isLink && singleBlockLinkHref == null)
                ? run.linkHref
                : null,
          ),
        );
      }
      runOffset = runEnd;
    }

    Widget textWidget = GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: singleBlockLinkHref != null
          ? () => widget.onLinkTap(singleBlockLinkHref!)
          : null,
      onLongPressStart: (details) {
        final bounds = _extractWordBounds(
          fullBlockText,
          indentPrefix.length,
          details.localPosition,
        );
        if (bounds != null) {
          HapticFeedback.selectionClick();
          widget.onStartInlineSelection(
            fullBlockText,
            bounds.start,
            bounds.end,
            _textKey,
            indentPrefix.length,
          );
        }
      },
      onLongPressMoveUpdate: (details) {
        widget.onMoveInlineSelection(details.globalPosition);
      },
      child: Text.rich(
        TextSpan(children: spans),
        key: _textKey,
        textAlign:
            isHeading ? TextAlign.start : settings.textAlign.flutterAlign,
      ),
    );

    if (block.type == DocumentBlockType.blockquote) {
      return Container(
        margin: EdgeInsets.only(
          top: block.isContinuation ? 0 : 8,
          bottom: 8,
        ),
        padding: const EdgeInsets.fromLTRB(14, 8, 12, 8),
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(color: linkColor.withValues(alpha: 0.7), width: 3),
          ),
          color: textColor.withValues(alpha: 0.04),
        ),
        child: textWidget,
      );
    }

    if (block.type == DocumentBlockType.code) {
      return Container(
        width: double.infinity,
        margin: EdgeInsets.only(
          top: block.isContinuation ? 0 : 8,
          bottom: 8,
        ),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: textColor.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(10),
        ),
        child: textWidget,
      );
    }

    if (block.type == DocumentBlockType.listItem) {
      return Padding(
        padding: const EdgeInsets.only(left: 12, bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              block.isContinuation ? '   ' : '•  ',
              style: baseStyle.copyWith(
                color: linkColor,
                fontWeight: FontWeight.bold,
              ),
            ),
            Expanded(child: textWidget),
          ],
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.only(
        top: isHeading ? 12 : 0,
        bottom: isHeading ? 8 : settings.paragraphSpacing,
      ),
      child: textWidget,
    );
  }
}

/// Realistic 3D folded-paper dog-ear corner bookmark (Moon+ Reader style):
/// - Upper-right recessed triangle shows the bookmark accent color beneath the page
/// - Folded-down paper flap casts a soft shadow onto the reading page with a
///   paper-toned gradient and crisp diagonal fold crease.
class _DogEarCornerPainter extends CustomPainter {
  const _DogEarCornerPainter({
    required this.accentColor,
    required this.paperColor,
  });

  final Color accentColor;
  final Color paperColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final isDarkPaper = paperColor.computeLuminance() < 0.35;

    // 1. Revealed under-page corner triangle (top-right behind the fold).
    final underCorner = Path()
      ..moveTo(0, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h)
      ..close();
    final underGradient = LinearGradient(
      begin: Alignment.topRight,
      end: Alignment.bottomLeft,
      colors: [
        Color.lerp(accentColor, Colors.black, 0.14)!,
        accentColor,
      ],
    );
    canvas.drawPath(
      underCorner,
      Paint()
        ..shader = underGradient.createShader(Offset.zero & size),
    );

    // 2. Folded-down paper flap path (slightly organic paper curl on tip).
    final tipX = w * 0.14;
    final tipY = h * 0.86;
    final flap = Path()
      ..moveTo(0, 0)
      ..quadraticBezierTo(w * 0.04, h * 0.46, tipX, tipY)
      ..quadraticBezierTo(w * 0.54, h * 0.96, w, h)
      ..close();

    // Soft cast shadow underneath the folded paper flap onto the page.
    canvas.save();
    canvas.translate(-1.5, 3.0);
    canvas.drawPath(
      flap,
      Paint()
        ..color = Colors.black.withValues(alpha: isDarkPaper ? 0.48 : 0.22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.0),
    );
    canvas.restore();

    // 3. Paper-shaded folded flap surface.
    final flapGradient = LinearGradient(
      begin: Alignment.topRight,
      end: Alignment.bottomLeft,
      colors: isDarkPaper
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
    );
    canvas.drawPath(
      flap,
      Paint()
        ..shader = flapGradient.createShader(Offset.zero & size),
    );

    // 4. Subtle edge outline around the folded flap + crisp diagonal crease.
    canvas.drawPath(
      flap,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7
        ..color = (isDarkPaper ? Colors.white : Colors.black)
            .withValues(alpha: isDarkPaper ? 0.16 : 0.12),
    );
    canvas.drawLine(
      Offset.zero,
      Offset(w, h),
      Paint()
        ..strokeWidth = 1.0
        ..color = Colors.black.withValues(alpha: isDarkPaper ? 0.40 : 0.16),
    );
  }

  @override
  bool shouldRepaint(covariant _DogEarCornerPainter oldDelegate) =>
      oldDelegate.accentColor != accentColor ||
      oldDelegate.paperColor != paperColor;
}

class _GoToPositionDialog extends StatefulWidget {
  const _GoToPositionDialog({
    required this.currentChapter,
    required this.totalChapters,
    required this.currentPage,
    required this.totalPagesInChapter,
    required this.currentBookPercent,
  });

  final int currentChapter;
  final int totalChapters;
  final int currentPage;
  final int totalPagesInChapter;
  final double currentBookPercent;

  @override
  State<_GoToPositionDialog> createState() => _GoToPositionDialogState();
}

class _GoToPositionDialogState extends State<_GoToPositionDialog> {
  late final TextEditingController _pageCtrl;
  late double _percent;

  @override
  void initState() {
    super.initState();
    _pageCtrl = TextEditingController(text: '${widget.currentPage + 1}');
    _percent = (widget.currentBookPercent * 100).clamp(0, 100);
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Go to Page or Percentage'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const ValueKey('goto_page_input'),
            controller: _pageCtrl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Page in current chapter (1–${widget.totalPagesInChapter})',
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Text('Book %'),
              Expanded(
                child: Slider(
                  value: _percent,
                  min: 0,
                  max: 100,
                  divisions: 100,
                  label: '${_percent.round()}%',
                  onChanged: (v) => setState(() => _percent = v),
                ),
              ),
              Text('${_percent.round()}%'),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        OutlinedButton(
          key: const ValueKey('goto_percent_confirm'),
          onPressed: () {
            final targetCh = ((_percent / 100.0) * widget.totalChapters)
                .floor()
                .clamp(0, widget.totalChapters - 1);
            Navigator.of(context).pop(
              _ReaderPosition(chapterIndex: targetCh, pageIndex: 0),
            );
          },
          child: const Text('Jump %'),
        ),
        FilledButton(
          key: const ValueKey('goto_page_confirm'),
          onPressed: () {
            final pNum = int.tryParse(_pageCtrl.text.trim()) ?? 1;
            final targetPage =
                (pNum - 1).clamp(0, widget.totalPagesInChapter - 1);
            Navigator.of(context).pop(
              _ReaderPosition(
                chapterIndex: widget.currentChapter,
                pageIndex: targetPage,
              ),
            );
          },
          child: const Text('Go Page'),
        ),
      ],
    );
  }
}

class _InBookSearchSheet extends StatefulWidget {
  const _InBookSearchSheet({
    required this.doc,
    required this.onSelectChapter,
  });

  final ParsedBookDocument doc;
  final ValueChanged<int> onSelectChapter;

  @override
  State<_InBookSearchSheet> createState() => _InBookSearchSheetState();
}

class _InBookSearchSheetState extends State<_InBookSearchSheet> {
  final TextEditingController _ctrl = TextEditingController();
  String _query = '';
  List<({int chapterIndex, String chapterTitle, String snippet})> _matches =
      const [];

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _runSearch(String query) {
    final q = query.trim().toLowerCase();
    if (q.length < 2) {
      setState(() {
        _query = q;
        _matches = const [];
      });
      return;
    }

    final found = <({int chapterIndex, String chapterTitle, String snippet})>[];
    for (final ch in widget.doc.chapters) {
      final text = ch.plainText;
      final lower = text.toLowerCase();
      var start = 0;
      while (found.length < 100) {
        final idx = lower.indexOf(q, start);
        if (idx < 0) break;
        final snipStart = (idx - 36).clamp(0, text.length);
        final snipEnd = (idx + q.length + 54).clamp(0, text.length);
        final snippet = text.substring(snipStart, snipEnd).replaceAll('\n', ' ');
        found.add((
          chapterIndex: ch.index,
          chapterTitle: ch.title,
          snippet: '...$snippet...',
        ));
        start = idx + q.length;
      }
    }
    setState(() {
      _query = q;
      _matches = found;
    });
  }

  TextSpan _highlightedSnippet(String snippet, Color highlightBg) {
    if (_query.isEmpty) return TextSpan(text: snippet);
    final lower = snippet.toLowerCase();
    final spans = <InlineSpan>[];
    var start = 0;
    while (true) {
      final idx = lower.indexOf(_query, start);
      if (idx < 0) {
        spans.add(TextSpan(text: snippet.substring(start)));
        break;
      }
      if (idx > start) {
        spans.add(TextSpan(text: snippet.substring(start, idx)));
      }
      spans.add(
        TextSpan(
          text: snippet.substring(idx, idx + _query.length),
          style: TextStyle(
            fontWeight: FontWeight.w800,
            backgroundColor: highlightBg,
          ),
        ),
      );
      start = idx + _query.length;
    }
    return TextSpan(children: spans);
  }

  @override
  Widget build(BuildContext context) {
    final highlightBg = Theme.of(context).colorScheme.primary.withValues(alpha: 0.28);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      maxChildSize: 0.92,
      builder: (_, scrollCtrl) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          children: [
            TextField(
              controller: _ctrl,
              autofocus: true,
              onChanged: _runSearch,
              decoration: const InputDecoration(
                hintText: 'Search full book...',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _matches.isEmpty
                  ? const Center(
                      child: Text('Type at least 2 characters to search.'),
                    )
                  : ListView.separated(
                      controller: scrollCtrl,
                      itemCount: _matches.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, idx) {
                        final m = _matches[idx];
                        return ListTile(
                          title: Text(
                            m.chapterTitle,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text.rich(
                            _highlightedSnippet(m.snippet, highlightBg),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => widget.onSelectChapter(m.chapterIndex),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
