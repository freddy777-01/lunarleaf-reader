import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:mobile_book_reader/app/app.dart';
import 'package:mobile_book_reader/core/database/database.dart';
import 'package:mobile_book_reader/core/models/models.dart';
import 'package:mobile_book_reader/core/services/external_file_open_service.dart';
import 'package:mobile_book_reader/core/services/home_widget_sync_service.dart';
import 'package:mobile_book_reader/core/theme/theme.dart';
import 'package:mobile_book_reader/features/home/presentation/home_shell_screen.dart';
import 'package:mobile_book_reader/features/privacy/models/privacy_lock_config.dart';
import 'package:mobile_book_reader/features/privacy/presentation/private_shelf_screen.dart';
import 'package:mobile_book_reader/features/privacy/services/biometric_auth_service.dart';
import 'package:mobile_book_reader/features/privacy/services/privacy_lock_controller.dart';
import 'package:mobile_book_reader/features/reader/presentation/reflowable_reader_screen.dart';
import 'package:mobile_book_reader/features/stats/models/reading_goal_config.dart';

void main() {
  sqfliteFfiInit();

  late AppDatabase db;

  setUp(() async {
    db = await AppDatabase.openInMemory(factory: databaseFactoryFfiNoIsolate);
  });

  tearDown(() async {
    await db.close();
  });

  Book makeBook({
    required String id,
    required String title,
    double progress = 0.25,
    ReadingStatus status = ReadingStatus.reading,
    bool isHidden = false,
    DateTime? lastReadAt,
  }) {
    final now = DateTime(2026, 12, 29, 10, 0);
    return Book(
      id: id,
      title: title,
      author: 'Author $id',
      filePath: '/books/$id.epub',
      fileName: '$id.epub',
      fileFormat: BookFormat.epub,
      progress: progress,
      readingStatus: status,
      isHidden: isHidden,
      lastReadAt: lastReadAt ?? now,
      addedAt: now,
      updatedAt: now,
    );
  }

  test('PrivacyLockConfig uses salted SHA-256 digests and serializes cleanly', () {
    final saltA = PrivacyLockConfig.generateSalt();
    final saltB = PrivacyLockConfig.generateSalt();
    expect(saltA, isNot(saltB));

    final hash = PrivacyLockConfig.hashPasscode('2468', saltA);
    expect(hash, isNot(contains('2468')));

    final cfg = PrivacyLockConfig(
      appLockEnabled: true,
      lockKind: AppLockKind.pin,
      passcodeSalt: saltA,
      passcodeHash: hash,
      biometricEnabled: true,
      relockTimeoutSeconds: 60,
      privateShelfEnabled: true,
      privateShelfSalt: saltB,
      privateShelfHash: PrivacyLockConfig.hashPasscode('9999', saltB),
    );

    final restored = PrivacyLockConfig.fromJson(cfg.toJson());
    expect(restored.isAppLockConfigured, isTrue);
    expect(restored.verifyAppPasscode('2468'), isTrue);
    expect(restored.verifyAppPasscode('0000'), isFalse);
    expect(restored.isPrivateShelfProtected, isTrue);
    expect(restored.verifyPrivateShelfPasscode('9999'), isTrue);
    expect(restored.verifyPrivateShelfPasscode('2468'), isFalse);
    expect(restored.relockTimeoutSeconds, 60);
  });

  test('PrivacyLockController enforces relock timeout on background/resume', () async {
    var now = DateTime(2026, 12, 29, 12, 0, 0);
    final ctrl = PrivacyLockController(
      settingsRepository: db.settings,
      biometricService: BiometricAuthService(
        availabilityOverride: () async => true,
        authenticateOverride: (_) async => true,
      ),
      clock: () => now,
    );
    await ctrl.load();
    await ctrl.enableAppLock(
      passcode: '1357',
      kind: AppLockKind.pin,
      biometricEnabled: true,
    );
    await ctrl.setRelockTimeoutSeconds(30);
    expect(ctrl.isAppLocked, isFalse);

    // Returning after 10s (< 30s timeout) should stay unlocked.
    ctrl.onAppBackgrounded();
    now = now.add(const Duration(seconds: 10));
    ctrl.onAppResumed();
    expect(ctrl.isAppLocked, isFalse);

    // Returning after 45s (>= 30s timeout) should re-lock.
    ctrl.onAppBackgrounded();
    now = now.add(const Duration(seconds: 45));
    ctrl.onAppResumed();
    expect(ctrl.isAppLocked, isTrue);

    // Biometric unlock clears lock state.
    expect(await ctrl.unlockAppWithBiometrics(), isTrue);
    expect(ctrl.isAppLocked, isFalse);

    ctrl.dispose();
  });

  testWidgets('AppLockGate blocks home shell until correct PIN is entered', (
    WidgetTester tester,
  ) async {
    final privacy = PrivacyLockController(
      settingsRepository: db.settings,
      biometricService: BiometricAuthService(
        availabilityOverride: () async => false,
        authenticateOverride: (_) async => false,
      ),
    );
    await privacy.load();
    await privacy.enableAppLock(passcode: '4321', kind: AppLockKind.pin);
    privacy.lockNow();
    addTearDown(privacy.dispose);

    await tester.pumpWidget(
      MobileBookReaderApp(
        database: db,
        privacyLockController: privacy,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('app_lock_screen')), findsOneWidget);
    expect(find.text('LunarLeaf Reader Locked'), findsOneWidget);

    // Enter wrong PIN "1111" and tap Unlock -> error shown, still locked.
    for (final d in ['1', '1', '1', '1']) {
      await tester.tap(find.byKey(ValueKey('pin_key_$d')));
      await tester.pump();
    }
    await tester.tap(find.byKey(const ValueKey('app_lock_submit_pin')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app_lock_error_text')), findsOneWidget);
    expect(find.byKey(const ValueKey('app_lock_screen')), findsOneWidget);

    // Enter correct PIN "4321" -> auto-unlocks into main Shelf shell!
    for (final d in ['4', '3', '2', '1']) {
      await tester.tap(find.byKey(ValueKey('pin_key_$d')));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app_lock_screen')), findsNothing);
    expect(find.text('LunarLeaf Reader'), findsOneWidget);
  });

  testWidgets(
    'Private Shelf Vault conceals hidden books from main Shelf & restores them on unhide',
    (WidgetTester tester) async {
      await db.books.upsert(
        makeBook(id: 'pub_1', title: 'Public Adventure'),
      );
      await db.books.upsert(
        makeBook(id: 'sec_1', title: 'Secret Diary', isHidden: true),
      );

      final privacy = PrivacyLockController(
        settingsRepository: db.settings,
        biometricService: BiometricAuthService(
          availabilityOverride: () async => false,
          authenticateOverride: (_) async => false,
        ),
      );
      await privacy.load();
      await privacy.configurePrivateShelf(
        enabled: true,
        passcode: '7788',
        kind: AppLockKind.pin,
      );
      addTearDown(privacy.dispose);

      await tester.pumpWidget(
        MobileBookReaderApp(
          database: db,
          privacyLockController: privacy,
        ),
      );
      await tester.pumpAndSettle();

      // Main Shelf shows Public Adventure, NOT Secret Diary.
      expect(find.text('Public Adventure'), findsWidgets);
      expect(find.text('Secret Diary'), findsNothing);

      // Long-press LunarLeaf logo -> passcode prompt -> unlock Private Shelf Vault.
      await tester.longPress(find.byKey(const ValueKey('home_logo_vault_trigger')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('verify_passcode_input')),
        '7788',
      );
      await tester.tap(find.byKey(const ValueKey('verify_passcode_confirm')));
      await tester.pumpAndSettle();

      expect(find.byType(PrivateShelfScreen), findsOneWidget);
      expect(find.text('Secret Diary'), findsOneWidget);

      // Restore Secret Diary back to main Shelf.
      await tester.tap(find.byKey(const ValueKey('unhide_book_sec_1')));
      await tester.pumpAndSettle();
      expect(find.text('Private Shelf is empty'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Secret Diary'), findsWidgets);
    },
  );

  test(
    'HomeWidgetSyncService builds recent books + streak snapshot while excluding hidden Private Shelf books',
    () async {
      final today = DateTime(2026, 12, 29, 14, 0);
      final yesterday = today.subtract(const Duration(days: 1));

      await db.books.upsert(
        makeBook(
          id: 'b_recent',
          title: 'Visible Book',
          progress: 0.62,
          lastReadAt: today,
        ),
      );
      await db.books.upsert(
        makeBook(
          id: 'b_done',
          title: 'Finished Classic',
          progress: 1.0,
          status: ReadingStatus.finished,
          lastReadAt: yesterday,
        ),
      );
      await db.books.upsert(
        makeBook(
          id: 'b_secret',
          title: 'Private Secret',
          progress: 0.90,
          isHidden: true,
          lastReadAt: today.add(const Duration(minutes: 5)),
        ),
      );

      await db.settings.setJsonMap(
        ReadingGoalConfig.storageKey,
        const ReadingGoalConfig(dailyGoalMinutes: 40).toJson(),
      );
      await db.stats.recordSession(
        ReadingSession(
          id: 's1',
          bookId: 'b_recent',
          startedAt: yesterday.subtract(const Duration(minutes: 20)),
          endedAt: yesterday,
          durationSeconds: 1200,
          pagesRead: 12,
          wordsRead: 3000,
          sessionDate: '2026-12-28',
        ),
      );
      await db.stats.recordSession(
        ReadingSession(
          id: 's2',
          bookId: 'b_recent',
          startedAt: today.subtract(const Duration(minutes: 25)),
          endedAt: today,
          durationSeconds: 1500,
          pagesRead: 15,
          wordsRead: 3800,
          sessionDate: '2026-12-29',
        ),
      );

      const testChannel = MethodChannel('com.lunarleaf/test_home_widgets');
      Map<Object?, Object?>? sentPayload;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(testChannel, (call) async {
        if (call.method == 'updateWidgets') {
          sentPayload = call.arguments as Map<Object?, Object?>?;
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(testChannel, null);
      });

      final snap = await HomeWidgetSyncService.syncFromDatabase(
        db,
        channel: testChannel,
        now: today,
      );

      // Private book MUST NOT appear in home screen widget snapshot.
      expect(snap.recentBooks.map((b) => b.id), isNot(contains('b_secret')));
      expect(snap.recentBooks.first.id, 'b_recent');
      expect(snap.recentBooks.first.progressPercent, 62);
      expect(snap.currentStreakDays, 2);
      expect(snap.todayMinutes, 25);
      expect(snap.dailyGoalMinutes, 40);
      expect(snap.totalBooksFinished, 1);
      expect(sentPayload, isNotNull);
      expect(sentPayload!['payloadJson'], isA<String>());
    },
  );

  test('ExternalFileOpenService parses OS Open-With file paths and widget deep links', () {
    final bookReq = ExternalFileOpenService.parsePayload(
      'lunarleaf://open-book?id=book_42',
    );
    expect(bookReq, isA<OpenBookByIdRequest>());
    expect((bookReq! as OpenBookByIdRequest).bookId, 'book_42');

    final statsReq = ExternalFileOpenService.parsePayload('lunarleaf://stats');
    expect(statsReq, isA<OpenStatsTabRequest>());

    final fileReq = ExternalFileOpenService.parsePayload(
      '/storage/emulated/0/Download/Sample_Book.epub',
    );
    expect(fileReq, isA<OpenBookFileRequest>());
    expect(
      (fileReq! as OpenBookFileRequest).filePath,
      '/storage/emulated/0/Download/Sample_Book.epub',
    );

    final mapReq = ExternalFileOpenService.parsePayload({
      'type': 'file',
      'path': '/tmp/Manual.pdf',
    });
    expect(mapReq, isA<OpenBookFileRequest>());
    expect((mapReq! as OpenBookFileRequest).filePath, '/tmp/Manual.pdf');
  });

  testWidgets(
    'HomeShellScreen routes Home Widget deep links and OS Open-With requests cleanly',
    (WidgetTester tester) async {
      final tempDir = Directory.systemTemp.createTempSync('lunarleaf_openwith_');
      addTearDown(() {
        try {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final externalTxt = File(p.join(tempDir.path, 'External_Essay.txt'))
        ..writeAsStringSync(
          'Chapter 1\n\nOpened directly from the OS file manager into LunarLeaf Reader.',
        );

      // Pre-register the file path so OpenBookFileRequest launches directly
      // without blocking FakeAsync on native path_provider channels.
      final now = DateTime(2026, 12, 29, 15, 0);
      await db.books.upsert(
        Book(
          id: 'b_ext_1',
          title: 'External Essay',
          author: 'OS Launch',
          filePath: externalTxt.path,
          fileName: 'External_Essay.txt',
          fileFormat: BookFormat.txt,
          addedAt: now,
          updatedAt: now,
        ),
      );

      final externalService = ExternalFileOpenService();
      addTearDown(externalService.dispose);
      final themeCtrl = ThemeController(settingsRepository: db.settings);
      final privacyCtrl = PrivacyLockController(settingsRepository: db.settings);
      addTearDown(themeCtrl.dispose);
      addTearDown(privacyCtrl.dispose);

      await tester.pumpWidget(
        AppDatabaseScope(
          database: db,
          child: ThemeControllerScope(
            controller: themeCtrl,
            child: PrivacyLockScope(
              controller: privacyCtrl,
              child: MaterialApp(
                home: HomeShellScreen(externalFileService: externalService),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1) Widget deep link to Stats switches to Stats tab.
      externalService.emitForTesting(const OpenStatsTabRequest());
      await tester.pumpAndSettle();
      expect(find.text('Stats'), findsNWidgets(2));

      // 2) OS Open-With file request launches ReflowableReaderScreen cleanly.
      externalService.emitForTesting(OpenBookFileRequest(externalTxt.path));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byType(ReflowableReaderScreen), findsOneWidget);
    },
  );
}
