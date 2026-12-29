import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:mobile_book_reader/core/database/database.dart';
import 'package:mobile_book_reader/core/models/models.dart';
import 'package:mobile_book_reader/features/reader/engines/parsed_document.dart';
import 'package:mobile_book_reader/features/reader/models/reader_settings.dart';
import 'package:mobile_book_reader/features/reader/models/tts_autoscroll_models.dart';
import 'package:mobile_book_reader/features/reader/presentation/reflowable_reader_screen.dart';
import 'package:mobile_book_reader/features/reader/services/tts_controller.dart';

class _FakeTtsAdapter implements TtsEngineAdapter {
  VoidCallback? _onComplete;
  final List<String> spoken = [];
  bool stopped = false;

  void finishCurrentUtterance() => _onComplete?.call();

  @override
  void setCompletionHandler(VoidCallback onComplete) {
    _onComplete = onComplete;
  }

  @override
  Future<void> configure({
    required double speechRate,
    required double pitch,
    required String language,
    String? voiceName,
  }) async {}

  @override
  Future<List<String>> getLanguages() async => const ['en-US', 'en-GB'];

  @override
  Future<List<Map<String, String>>> getVoices() async => const [];

  @override
  Future<void> speak(String text) async {
    stopped = false;
    spoken.add(text);
  }

  @override
  Future<void> stop() async {
    stopped = true;
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  sqfliteFfiInit();

  test('TtsTextProcessor splits sentences and applies plain and regex pronunciation rules safely', () {
    final sentences = TtsTextProcessor.splitIntoSentences(
      'Dr. Vance opened SQL. Was it fast? Yes!',
    );
    expect(sentences, [
      'Dr. Vance opened SQL.',
      'Was it fast?',
      'Yes!',
    ]);

    const rules = [
      TtsPronunciationRule(
        id: 'r1',
        pattern: 'Dr.',
        replacement: 'Doctor',
      ),
      TtsPronunciationRule(
        id: 'r2',
        pattern: r'\bSQL\b',
        replacement: 'Sequel',
        isRegex: true,
        caseSensitive: true,
      ),
      TtsPronunciationRule(
        id: 'r3',
        pattern: '[invalid-regex',
        replacement: 'ignored',
        isRegex: true,
      ),
    ];

    final transformed = TtsTextProcessor.applyPronunciationRules(
      sentences.first,
      rules,
    );
    expect(transformed, 'Doctor Vance opened Sequel.');

    // Settings JSON round-trip check
    const settings = TtsSettings(
      speechRate: 0.65,
      pitch: 1.1,
      shakeToSpeak: true,
      sleepTimerMinutes: 30,
      pronunciationRules: rules,
    );
    final restored = TtsSettings.fromJson(settings.toJson());
    expect(restored.speechRate, closeTo(0.65, 0.001));
    expect(restored.shakeToSpeak, isTrue);
    expect(restored.pronunciationRules.length, 3);
  });

  test('ReaderTtsController advances sentences, auto-turns pages, and applies pronunciation rules', () async {
    final adapter = _FakeTtsAdapter();
    final ctrl = ReaderTtsController(
      adapter: adapter,
      initialSettings: const TtsSettings(
        pronunciationRules: [
          TtsPronunciationRule(id: '1', pattern: 'AI', replacement: 'A I'),
        ],
      ),
    );
    addTearDown(ctrl.dispose);

    var nextPageRequests = 0;
    ctrl.onRequestNextPageSentences = () async {
      nextPageRequests++;
      return nextPageRequests == 1 ? const ['Page two begins.'] : const [];
    };

    await ctrl.startReadingSentences(const ['Hello AI.', 'Second sentence.']);
    expect(ctrl.isPlaying, isTrue);
    expect(adapter.spoken, ['Hello A I.']);

    adapter.finishCurrentUtterance();
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.sentenceIndex, 1);
    expect(adapter.spoken.last, 'Second sentence.');

    // Completing last sentence triggers auto page-turn callback.
    adapter.finishCurrentUtterance();
    await Future<void>.delayed(Duration.zero);
    expect(nextPageRequests, 1);
    expect(adapter.spoken.last, 'Page two begins.');

    // Completing final page stops cleanly.
    adapter.finishCurrentUtterance();
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.isActive, isFalse);
  });

  testWidgets(
    'ReflowableReaderScreen launches Rolling Blind Auto-Scroll and TTS Studio with Pronunciation Rules',
    (WidgetTester tester) async {
      final db =
          await AppDatabase.openInMemory(factory: databaseFactoryFfiNoIsolate);
      addTearDown(db.close);

      final fakeTts = _FakeTtsAdapter();
      final now = DateTime(2026, 12, 26);
      final book = Book(
        id: 'b_phase7',
        title: 'Audio Odyssey',
        filePath: '/virtual/audio.epub',
        fileName: 'audio.epub',
        fileFormat: BookFormat.epub,
        addedAt: now,
        updatedAt: now,
      );
      await db.books.upsert(book);

      const doc = ParsedBookDocument(
        title: 'Audio Odyssey',
        chapters: [
          DocumentChapter(
            index: 0,
            title: 'Chapter 1',
            blocks: [
              DocumentBlock(
                type: DocumentBlockType.paragraph,
                runs: [
                  TextRun(
                    text: 'First sentence for TTS. Second sentence follows cleanly.',
                  ),
                ],
              ),
            ],
          ),
        ],
        toc: [TocEntry(title: 'Chapter 1', chapterIndex: 0)],
      );

      await tester.pumpWidget(
        AppDatabaseScope(
          database: db,
          child: MaterialApp(
            home: ReflowableReaderScreen(
              book: book,
              preloadedDocument: doc,
              initialSettings: const ReaderSettings(dualPageInLandscape: false),
              ttsAdapter: fakeTts,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Start Auto-Scroll (defaults to Rolling Blind) -> curtain + control bar appear!
      await tester.tap(find.byKey(const ValueKey('reader_autoscroll_button')));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byKey(const ValueKey('rolling_blind_curtain')), findsOneWidget);
      expect(find.byKey(const ValueKey('autoscroll_control_bar')), findsOneWidget);

      // Stop Auto-Scroll.
      await tester.tap(find.byKey(const ValueKey('autoscroll_stop_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('rolling_blind_curtain')), findsNothing);

      // Reveal menu (center tap) and open Read Aloud Studio.
      await tester.tapAt(const Offset(400, 300));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('reader_tts_button')));
      await tester.pumpAndSettle();
      expect(find.text('Read Aloud (TTS)'), findsOneWidget);

      // Scroll to Pronunciation Rules section and add a rule.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('add_pronunciation_rule_button')),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('add_pronunciation_rule_button')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('pronunciation_pattern_input')),
        'TTS',
      );
      await tester.enterText(
        find.byKey(const ValueKey('pronunciation_replacement_input')),
        'Text To Speech',
      );
      await tester.tap(
        find.byKey(const ValueKey('save_pronunciation_rule_button')),
      );
      await tester.pumpAndSettle();
      expect(find.text('TTS  →  Text To Speech'), findsOneWidget);

      // Scroll back to top of studio and start speaking -> floating TTS mini-bar appears & rule is applied!
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('tts_studio_start_button')),
        -200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tts_studio_start_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tts_floating_mini_bar')), findsOneWidget);
      expect(fakeTts.spoken.first, 'First sentence for Text To Speech.');

      // Clean stop.
      await tester.tap(find.byKey(const ValueKey('tts_stop_button')));
      await tester.pumpAndSettle();
    },
  );
}
