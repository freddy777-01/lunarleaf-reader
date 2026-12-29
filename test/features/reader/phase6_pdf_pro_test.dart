import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';

import 'package:mobile_book_reader/features/reader/pdf/pdf_annotation_overlay.dart';
import 'package:mobile_book_reader/features/reader/pdf/pdf_margin_crop_sheet.dart';
import 'package:mobile_book_reader/features/reader/pdf/pdf_pro_models.dart';
import 'package:mobile_book_reader/features/reader/pdf/pdf_reflow_view.dart';
import 'package:mobile_book_reader/features/reader/pdf/pdf_text_highlight_helper.dart';

void main() {
  test('PdfColorMode provides filters and PdfMarginCrop computes Smart Auto-Crop and Odd/Even margins', () {
    expect(PdfColorMode.original.colorFilter, isNull);
    expect(PdfColorMode.sepia.colorFilter, isNotNull);
    expect(PdfColorMode.eyeCareGreen.colorFilter, isNotNull);
    expect(PdfColorMode.darkInvert.colorFilter, isNotNull);
    expect(PdfColorMode.amoledDark.colorFilter, isNotNull);

    // Content occupies central box on a 100x200 page (15% margin left/right, 10% top/bottom).
    final autoCrop = PdfMarginCrop.fromContentBounds(
      contentBounds: const Rect.fromLTRB(15, 20, 85, 180),
      pageSize: const Size(100, 200),
      safetyPadding: 0.02,
    );
    expect(autoCrop.left, closeTo(0.13, 0.001));
    expect(autoCrop.right, closeTo(0.13, 0.001));
    expect(autoCrop.top, closeTo(0.08, 0.001));
    expect(autoCrop.bottom, closeTo(0.08, 0.001));

    const oddEven = PdfMarginCrop(
      left: 0.12,
      right: 0.05,
      oddEvenSeparate: true,
      evenLeft: 0.05,
      evenRight: 0.12,
    );
    expect(oddEven.forPage(1).left, 0.12);
    expect(oddEven.forPage(2).left, 0.05);

    final restored = PdfMarginCrop.fromJson(oddEven.toJson());
    expect(restored.oddEvenSeparate, isTrue);
    expect(restored.evenRight, 0.12);
  });

  test('PdfBookProState persists strokes, shapes, sticky notes, text boxes, form fields, and supports erasing', () {
    const pageAnn = PdfPageAnnotations(
      strokes: [
        PdfStrokeAnnotation(
          id: 'st1',
          tool: PdfAnnotationTool.pen,
          colorValue: 0xFFEF4444,
          strokeWidth: 3.0,
          points: [Offset(0.1, 0.1), Offset(0.2, 0.2)],
        ),
      ],
      shapes: [
        PdfShapeAnnotation(
          id: 'sh1',
          tool: PdfAnnotationTool.rectangle,
          colorValue: 0xFF3B82F6,
          strokeWidth: 2.5,
          start: Offset(0.3, 0.3),
          end: Offset(0.5, 0.5),
        ),
      ],
      notes: [
        PdfNoteAnnotation(
          id: 'n1',
          position: Offset(0.7, 0.7),
          text: 'Check equation',
          colorValue: 0xFFF59E0B,
        ),
      ],
      formFields: [
        PdfFormFieldEntry(
          id: 'f1',
          position: Offset(0.2, 0.8),
          label: 'Agreed',
          isCheckbox: true,
          checked: true,
        ),
      ],
    );

    final state = const PdfBookProState(
      colorMode: PdfColorMode.sepia,
    ).withPageAnnotations(3, pageAnn);

    final restored = PdfBookProState.fromJson(state.toJson());
    expect(restored.colorMode, PdfColorMode.sepia);
    final p3 = restored.annotationsForPage(3);
    expect(p3.totalCount, 4);
    expect(p3.notes.first.text, 'Check equation');
    expect(p3.formFields.first.checked, isTrue);

    // Erase near the sticky note at (0.7, 0.7)
    final afterErase = p3.eraseNear(const Offset(0.71, 0.69));
    expect(afterErase.notes, isEmpty);
    expect(afterErase.totalCount, 3);
  });

  testWidgets('PdfPageAnnotationOverlay captures ink strokes and toggles form checkboxes', (
    WidgetTester tester,
  ) async {
    var current = const PdfPageAnnotations(
      formFields: [
        PdfFormFieldEntry(
          id: 'cb1',
          position: Offset(0.1, 0.1),
          label: 'Accept',
          isCheckbox: true,
          checked: false,
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SizedBox(
              width: 300,
              height: 400,
              child: PdfPageAnnotationOverlay(
                pageSize: const Size(300, 400),
                annotations: current,
                activeTool: PdfAnnotationTool.pen,
                activeColor: const Color(0xFFEF4444),
                strokeWidth: 3.0,
                onChanged: (next) => setState(() => current = next),
                onTapNoteOrTextBox: (_, {existing}) {},
                onTapFormField: (_, {existing}) {},
              ),
            ),
          ),
        ),
      ),
    );

    // Draw an ink stroke across the page overlay.
    await tester.drag(
      find.byKey(const ValueKey('pdf_annotation_gesture_layer')),
      const Offset(80, 60),
    );
    await tester.pumpAndSettle();
    expect(current.strokes.length, 1);

    // Tap checkbox form field to toggle it checked.
    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();
    expect(current.formFields.first.checked, isTrue);
  });

  testWidgets('PdfReflowView scales fonts & switches themes, and PdfMarginCropSheet triggers Smart Auto-Crop', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PdfReflowView(
            pageNumber: 1,
            totalPages: 5,
            extractedText: 'First reflowable PDF paragraph.\n\nSecond paragraph here.',
            loading: false,
            onPrevPage: null,
            onNextPage: () {},
          ),
        ),
      ),
    );

    expect(find.text('First reflowable PDF paragraph.'), findsOneWidget);
    expect(find.text('18pt'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reflow_font_inc')));
    await tester.pumpAndSettle();
    expect(find.text('20pt'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('reflow_theme_amoled')));
    await tester.pumpAndSettle();

    // Verify PdfMarginCropSheet Smart Auto-Crop & Odd/Even toggle.
    var latestCrop = const PdfMarginCrop();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PdfMarginCropSheet(
            crop: latestCrop,
            onChanged: (c) => latestCrop = c,
            onAutoCrop: () async =>
                const PdfMarginCrop(left: 0.12, right: 0.12, top: 0.08, bottom: 0.08),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('pdf_smart_autocrop_button')));
    await tester.pumpAndSettle();
    expect(latestCrop.left, closeTo(0.12, 0.001));

    await tester.tap(find.byKey(const ValueKey('pdf_odd_even_crop_switch')));
    await tester.pumpAndSettle();
    expect(latestCrop.oddEvenSeparate, isTrue);
  });

  test('PdfTextHighlightHelper extracts words, matches multi-line PDF text, and merges line rects', () {
    const pageText =
        'Mike Singletary is as disciplined a student of\r\nthe game as any who have ever played it.';

    final word = PdfTextHighlightHelper.expandToWordAt(pageText, 25);
    expect(word, isNotNull);
    expect(word!.text, 'disciplined');

    // Multi-line match across PDF \r\n wrap.
    final range = PdfTextHighlightHelper.findTextRange(
      pageText,
      'student of the game',
    );
    expect(range, isNotNull);
    expect(
      pageText.substring(range!.start, range.end).replaceAll(RegExp(r'\s+'), ' '),
      'student of the game',
    );

    // Adjacent boxes on the same line merge into 1 smooth rect; next line stays separate.
    final merged = PdfTextHighlightHelper.mergeLineRects(const [
      PdfRect(10, 500, 40, 486),
      PdfRect(42, 500, 95, 486),
      PdfRect(10, 470, 60, 456),
    ]);
    expect(merged.length, 2);
    expect(merged[0].left, 10);
    expect(merged[0].right, 95);
    expect(merged[1].left, 10);
    expect(merged[1].right, 60);
  });
}
