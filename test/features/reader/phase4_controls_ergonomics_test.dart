import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:mobile_book_reader/core/database/database.dart';
import 'package:mobile_book_reader/core/models/models.dart';
import 'package:mobile_book_reader/features/reader/engines/parsed_document.dart';
import 'package:mobile_book_reader/features/reader/models/reader_controls_config.dart';
import 'package:mobile_book_reader/features/reader/models/reader_settings.dart';
import 'package:mobile_book_reader/features/reader/presentation/reflowable_reader_screen.dart';
import 'package:mobile_book_reader/features/reader/presentation/widgets/reader_chrome_theme.dart';
import 'package:mobile_book_reader/features/reader/presentation/widgets/reader_gesture_layer.dart';

void main() {
  sqfliteFfiInit();

  test('ReaderControlsConfig resolves 9-zone grid indices and serializes cleanly', () {
    const size = Size(300, 600);
    expect(ReaderControlsConfig.resolveZoneIndex(const Offset(10, 10), size), 0);
    expect(ReaderControlsConfig.resolveZoneIndex(const Offset(150, 300), size), 4);
    expect(ReaderControlsConfig.resolveZoneIndex(const Offset(290, 590), size), 8);

    final custom = const ReaderControlsConfig()
        .withZoneCommand(0, ReaderCommand.openToc)
        .copyWith(
          leftEdgeAction: EdgeGestureAction.blueLight,
          rightEdgeAction: EdgeGestureAction.fontSize,
          softwareBrightness: 0.4,
          swipeUpAction: ReaderCommand.toggleFullscreen,
          volumeKeysTurnPages: true,
          invertVolumeKeys: true,
          keepScreenAwakeMinutes: 30,
          eyeRestIntervalMinutes: 45,
        );

    final restored = ReaderControlsConfig.fromJson(custom.toJson());
    expect(restored.commandForZone(0), ReaderCommand.openToc);
    expect(restored.leftEdgeAction, EdgeGestureAction.blueLight);
    expect(restored.softwareBrightness, closeTo(0.4, 0.001));
    expect(restored.swipeUpAction, ReaderCommand.toggleFullscreen);
    expect(restored.invertVolumeKeys, isTrue);
    expect(restored.keepScreenAwakeMinutes, 30);
    expect(restored.eyeRestIntervalMinutes, 45);
  });

  testWidgets(
    'ReflowableReaderScreen handles 9-zone tap editor, edge dimmer slide, hardware keys, and eye-rest reminder',
    (WidgetTester tester) async {
      final db =
          await AppDatabase.openInMemory(factory: databaseFactoryFfiNoIsolate);
      addTearDown(db.close);

      final now = DateTime(2026, 12, 26);
      final book = Book(
        id: 'b_phase4',
        title: 'Control Test Book',
        filePath: '/virtual/controls.epub',
        fileName: 'controls.epub',
        fileFormat: BookFormat.epub,
        addedAt: now,
        updatedAt: now,
      );
      await db.books.upsert(book);

      final doc = ParsedBookDocument(
        title: 'Control Test Book',
        chapters: [
          DocumentChapter(
            index: 0,
            title: 'Chapter 1',
            blocks: [
              const DocumentBlock(
                type: DocumentBlockType.heading1,
                runs: [TextRun(text: 'Chapter 1')],
              ),
              DocumentBlock(
                type: DocumentBlockType.paragraph,
                runs: [
                  TextRun(
                    text: List.filled(
                      35,
                      'Testing custom 9-zone taps, edge brightness dimmer, and hardware page turning.',
                    ).join(' '),
                  ),
                ],
              ),
            ],
          ),
          const DocumentChapter(
            index: 1,
            title: 'Chapter 2',
            blocks: [
              DocumentBlock(
                type: DocumentBlockType.paragraph,
                runs: [TextRun(text: 'Second chapter arrived via controls.')],
              ),
            ],
          ),
        ],
        toc: const [
          TocEntry(title: 'Chapter 1', chapterIndex: 0),
          TocEntry(title: 'Chapter 2', chapterIndex: 1),
        ],
      );

      await tester.pumpWidget(
        AppDatabaseScope(
          database: db,
          child: MaterialApp(
            home: ReflowableReaderScreen(
              book: book,
              preloadedDocument: doc,
              initialSettings: const ReaderSettings(
                dualPageInLandscape: false,
                pageTurnAnimation: PageTurnAnimation.none,
              ),
              initialControlsConfig: const ReaderControlsConfig(
                softwareBrightness: 0.7,
                eyeRestIntervalMinutes: 15,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Ultra-dim software dimmer overlay is active at 0.7 brightness.
      expect(find.byKey(const ValueKey('software_dimmer_overlay')), findsOneWidget);

      // Hardware key (ArrowRight) turns to page 2.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.textContaining('P 2/'), findsOneWidget);

      // Open Controls sheet & customize Tap Zone 1 (top-left) to "TOC".
      await tester.tap(find.byKey(const ValueKey('reader_controls_button')));
      await tester.pumpAndSettle();
      expect(find.text('Controls, Gestures & Ergonomics'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('tap_zone_cell_0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('zone_cmd_open_toc')));
      await tester.pumpAndSettle();

      // Verify persistence in SQLite.
      final savedMap =
          await db.settings.getJsonMap(ReaderControlsConfig.storageKey);
      expect(savedMap, isNotNull);
      final savedConfig = ReaderControlsConfig.fromJson(savedMap!);
      expect(savedConfig.commandForZone(0), ReaderCommand.openToc);

      // Close controls sheet and verify Eye-Rest Reminder triggers after 15 minutes.
      Navigator.of(tester.element(find.text('Controls, Gestures & Ergonomics'))).pop();
      await tester.pumpAndSettle();

      await tester.pump(const Duration(minutes: 15));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('eye_rest_reminder_dialog')), findsOneWidget);
      await tester.tap(find.text('Continue Reading'));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'Single tap directly on paragraph text toggles full-screen view and bars in both Paginated and Continuous Scroll modes',
    (WidgetTester tester) async {
      final db =
          await AppDatabase.openInMemory(factory: databaseFactoryFfiNoIsolate);
      addTearDown(db.close);

      final now = DateTime(2026, 12, 27);
      final book = Book(
        id: 'b_tap_toggle',
        title: 'Tap Toggle Book',
        filePath: '/virtual/tap.epub',
        fileName: 'tap.epub',
        fileFormat: BookFormat.epub,
        addedAt: now,
        updatedAt: now,
      );
      await db.books.upsert(book);

      final doc = ParsedBookDocument(
        title: 'Tap Toggle Book',
        chapters: [
          DocumentChapter(
            index: 0,
            title: 'Chapter 1',
            blocks: [
              for (var i = 0; i < 8; i++)
                DocumentBlock(
                  type: DocumentBlockType.paragraph,
                  runs: [
                    TextRun(
                      text:
                          'Paragraph $i filled with readable sentences so taps land directly on book text rather than empty margins.',
                    ),
                  ],
                ),
            ],
          ),
        ],
        toc: const [TocEntry(title: 'Chapter 1', chapterIndex: 0)],
      );

      for (final mode in [
        ReaderScrollMode.paginated,
        ReaderScrollMode.verticalScroll,
      ]) {
        await tester.pumpWidget(
          AppDatabaseScope(
            database: db,
            child: MaterialApp(
              home: ReflowableReaderScreen(
                book: book,
                preloadedDocument: doc,
                initialSettings: ReaderSettings(
                  scrollMode: mode,
                  dualPageInLandscape: false,
                  pageTurnAnimation: PageTurnAnimation.none,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Bars start visible.
        expect(find.byKey(const ValueKey('reader_bookmark_toggle')), findsOneWidget);

        // 1 single tap in the center (directly on paragraph text) enters full view.
        await tester.tapAt(const Offset(400, 300));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('reader_bookmark_toggle')), findsNothing);

        // 1 single tap in the center brings the top & bottom bars back.
        await tester.tapAt(const Offset(400, 300));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('reader_bookmark_toggle')), findsOneWidget);

        // Dismiss bars first so the top paragraph isn't covered, then long-press
        // to verify the Moon+ Reader inline highlight toolbar + handles appear.
        await tester.tapAt(const Offset(400, 300));
        await tester.pumpAndSettle();
        await tester.longPress(find.textContaining('Paragraph 1').first);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('inline_highlight_toolbar')), findsOneWidget);
        expect(find.byKey(const ValueKey('reflow_sel_handle_start')), findsOneWidget);
        expect(find.byKey(const ValueKey('reflow_sel_handle_end')), findsOneWidget);
        // Tap outside selection to dismiss cleanly, then restore controls for next mode.
        await tester.tapAt(const Offset(400, 560));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('inline_highlight_toolbar')), findsNothing);
        await tester.tapAt(const Offset(400, 300));
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets(
    'Continuous Scroll mode supports thin left & right vertical edge brightness strips without breaking center scrolling',
    (WidgetTester tester) async {
      final db =
          await AppDatabase.openInMemory(factory: databaseFactoryFfiNoIsolate);
      addTearDown(db.close);

      final now = DateTime(2026, 12, 29);
      final book = Book(
        id: 'b_scroll_edge',
        title: 'Scroll Edge Book',
        filePath: '/virtual/scroll_edge.epub',
        fileName: 'scroll_edge.epub',
        fileFormat: BookFormat.epub,
        addedAt: now,
        updatedAt: now,
      );
      await db.books.upsert(book);

      final doc = ParsedBookDocument(
        title: 'Scroll Edge Book',
        chapters: [
          DocumentChapter(
            index: 0,
            title: 'Chapter 1',
            blocks: [
              for (var i = 0; i < 30; i++)
                DocumentBlock(
                  type: DocumentBlockType.paragraph,
                  runs: [
                    TextRun(
                      text:
                          'Scrollable paragraph $i with enough text so vertical scrolling works smoothly across multiple screens.',
                    ),
                  ],
                ),
            ],
          ),
        ],
        toc: const [TocEntry(title: 'Chapter 1', chapterIndex: 0)],
      );

      // 1) Default config: Left-Edge = brightness, Right-Edge = fontSize.
      await tester.pumpWidget(
        AppDatabaseScope(
          database: db,
          child: MaterialApp(
            home: ReflowableReaderScreen(
              book: book,
              preloadedDocument: doc,
              initialSettings: const ReaderSettings(
                scrollMode: ReaderScrollMode.verticalScroll,
                dualPageInLandscape: false,
                pageTurnAnimation: PageTurnAnimation.none,
              ),
              initialControlsConfig: const ReaderControlsConfig(
                leftEdgeAction: EdgeGestureAction.brightness,
                rightEdgeAction: EdgeGestureAction.fontSize,
                softwareBrightness: 1.0,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Dismiss top/bottom controls so full viewport is visible.
      await tester.tapAt(const Offset(400, 300));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('reader_left_edge_strip')), findsOneWidget);
      expect(find.byKey(const ValueKey('reader_right_edge_strip')), findsOneWidget);
      expect(find.byKey(const ValueKey('software_dimmer_overlay')), findsNothing);

      final scrollable = find.byType(Scrollable).first;
      final beforeOffset =
          tester.state<ScrollableState>(scrollable).position.pixels;

      // Slide down along the left edge strip (x = 12dp) -> dims screen without scrolling.
      final gesture = await tester.startGesture(const Offset(12, 200));
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump();
      await gesture.moveBy(const Offset(0, 150));
      await tester.pump();
      expect(find.byKey(const ValueKey('reader_gesture_hud')), findsOneWidget);
      expect(find.byKey(const ValueKey('software_dimmer_overlay')), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();

      // Bottom Lunar Lumina dock lingers interactively after finger lift.
      expect(find.byKey(const ValueKey('reader_gesture_hud')), findsOneWidget);
      expect(find.byKey(const ValueKey('brightness_dock_minus')), findsOneWidget);
      expect(find.byKey(const ValueKey('brightness_dock_plus')), findsOneWidget);

      final afterEdgeDragOffset =
          tester.state<ScrollableState>(scrollable).position.pixels;
      expect(afterEdgeDragOffset, closeTo(beforeOffset, 1.0));

      // Tap "Full" reset pill on the dock -> restores 100% brightness (no dimmer veil).
      await tester.tap(find.byKey(const ValueKey('brightness_dock_reset')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('software_dimmer_overlay')), findsNothing);

      // Dock auto-dismisses cleanly after linger timeout.
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('reader_gesture_hud')), findsNothing);

      // Dragging vertically in the middle of the page still scrolls normally.
      await tester.dragFrom(const Offset(400, 420), const Offset(0, -240));
      await tester.pumpAndSettle();
      final afterCenterScroll =
          tester.state<ScrollableState>(scrollable).position.pixels;
      expect(afterCenterScroll, greaterThan(beforeOffset + 50));

      // 2) Right-hand brightness config: Left = none, Right = brightness.
      await tester.pumpWidget(
        AppDatabaseScope(
          database: db,
          child: MaterialApp(
            home: ReflowableReaderScreen(
              key: const ValueKey('right_hand_reader'),
              book: book,
              preloadedDocument: doc,
              initialSettings: const ReaderSettings(
                scrollMode: ReaderScrollMode.verticalScroll,
                dualPageInLandscape: false,
                pageTurnAnimation: PageTurnAnimation.none,
              ),
              initialControlsConfig: const ReaderControlsConfig(
                leftEdgeAction: EdgeGestureAction.none,
                rightEdgeAction: EdgeGestureAction.brightness,
                softwareBrightness: 1.0,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(400, 300));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('reader_left_edge_strip')), findsNothing);
      expect(find.byKey(const ValueKey('reader_right_edge_strip')), findsOneWidget);

      final rightGesture = await tester.startGesture(const Offset(788, 200));
      await rightGesture.moveBy(const Offset(0, 30));
      await tester.pump();
      await rightGesture.moveBy(const Offset(0, 150));
      await tester.pump();
      expect(find.byKey(const ValueKey('software_dimmer_overlay')), findsOneWidget);
      await rightGesture.up();
      await tester.pumpAndSettle();

      // 3) PDF ReaderBrightnessEdgeStrips honors right-edge brightness config too.
      var pdfBrightness = 1.0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReaderBrightnessEdgeStrips(
              config: const ReaderControlsConfig(
                leftEdgeAction: EdgeGestureAction.none,
                rightEdgeAction: EdgeGestureAction.brightness,
                softwareBrightness: 1.0,
              ),
              onBrightnessChanged: (b) => pdfBrightness = b,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pdf_left_brightness_strip')), findsNothing);
      expect(find.byKey(const ValueKey('pdf_right_brightness_strip')), findsOneWidget);
      await tester.drag(
        find.byKey(const ValueKey('pdf_right_brightness_strip')),
        const Offset(0, 180),
      );
      await tester.pumpAndSettle();
      expect(pdfBrightness, lessThan(0.9));
    },
  );

  test(
    'ReaderChromeTheme inherits chosen App Theme accent for sliders, icons, and dark reader chrome',
    () {
      final crimsonBase = ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFE11D48),
          brightness: Brightness.light,
        ),
      );
      final skyBlueBase = ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF3B82F6),
          brightness: Brightness.light,
        ),
      );

      final crimsonNight = ReaderChromeTheme.resolve(
        crimsonBase,
        isDarkPage: true,
        pageBgColor: const Color(0xFF1F1E1C),
      );
      final skyBlueNight = ReaderChromeTheme.resolve(
        skyBlueBase,
        isDarkPage: true,
        pageBgColor: const Color(0xFF1F1E1C),
      );

      // Night-mode primary, slider, and icons reflect the chosen app theme color.
      expect(crimsonNight.colorScheme.primary, isNot(skyBlueNight.colorScheme.primary));
      expect(
        crimsonNight.sliderTheme.activeTrackColor,
        crimsonNight.colorScheme.primary,
      );
      expect(crimsonNight.iconTheme.color, isNot(skyBlueNight.iconTheme.color));

      // Light-mode slider and icons also tint from the chosen app theme color.
      final crimsonDay = ReaderChromeTheme.resolve(
        crimsonBase,
        isDarkPage: false,
        pageBgColor: Colors.white,
      );
      expect(
        crimsonDay.sliderTheme.activeTrackColor,
        crimsonBase.colorScheme.primary,
      );
      expect(crimsonDay.iconTheme.color, isNotNull);
    },
  );
}
