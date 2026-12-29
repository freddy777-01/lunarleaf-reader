import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:mobile_book_reader/core/database/database.dart';
import 'package:mobile_book_reader/core/models/models.dart';
import 'package:mobile_book_reader/features/library/presentation/library_controller.dart';
import 'package:mobile_book_reader/features/opds/presentation/net_library_screen.dart';
import 'package:mobile_book_reader/features/opds/services/opds_service.dart';
import 'package:mobile_book_reader/features/sync/models/sync_models.dart';
import 'package:mobile_book_reader/features/sync/presentation/cloud_sync_panel.dart';
import 'package:mobile_book_reader/features/sync/services/backup_restore_service.dart';
import 'package:mobile_book_reader/features/sync/services/cloud_oauth_service.dart';
import 'package:mobile_book_reader/features/sync/services/cloud_sync_service.dart';
import 'package:mobile_book_reader/features/sync/services/wifi_transfer_service.dart';

void main() {
  sqfliteFfiInit();

  test('OpdsService parses OPDS 1.2 Atom XML, OPDS 2.0 JSON, and OpenSearch', () {
    const atomXml = '''
<?xml version="1.0" encoding="utf-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <title>Standard Ebooks</title>
  <subtitle>Free public domain editions</subtitle>
  <link rel="search" type="application/opensearchdescription+xml" href="/opds/search.xml" />
  <link rel="next" type="application/atom+xml" href="/opds?page=2" />
  <entry>
    <id>urn:uuid:nav-1</id>
    <title>New Releases</title>
    <link rel="subsection" type="application/atom+xml" href="/opds/new" />
  </entry>
  <entry>
    <id>urn:uuid:book-1</id>
    <title>Pride and Prejudice</title>
    <author><name>Jane Austen</name></author>
    <summary>&lt;b&gt;A classic&lt;/b&gt; novel of manners.</summary>
    <link rel="http://opds-spec.org/image/thumbnail" type="image/jpeg" href="/covers/pride_thumb.jpg" />
    <link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="/books/pride.epub" />
    <link rel="http://opds-spec.org/acquisition" type="application/pdf" href="/books/pride.pdf" />
  </entry>
</feed>
''';

    final feed1 = OpdsService.parseFeed(
      atomXml,
      baseUrl: 'https://standardebooks.org/feeds/opds',
    );
    expect(feed1.title, 'Standard Ebooks');
    expect(feed1.isOpds2, isFalse);
    expect(feed1.nextPageUrl, 'https://standardebooks.org/opds?page=2');
    expect(feed1.supportsSearch, isTrue);
    expect(feed1.entries.length, 2);
    expect(feed1.entries[0].isNavigation, isTrue);
    expect(feed1.entries[0].navigationUrl, 'https://standardebooks.org/opds/new');
    expect(feed1.entries[1].title, 'Pride and Prejudice');
    expect(feed1.entries[1].author, 'Jane Austen');
    expect(feed1.entries[1].summary, contains('A classic novel of manners.'));
    expect(feed1.entries[1].summary, isNot(contains('<b>')));
    expect(feed1.entries[1].preferredDownload?.formatLabel, 'EPUB');
    expect(
      feed1.entries[1].preferredDownload?.href,
      'https://standardebooks.org/books/pride.epub',
    );

    const openSearchXml = '''
<OpenSearchDescription xmlns="http://a9.com/-/spec/opensearch/1.1/">
  <Url type="application/atom+xml" template="/opds/search?q={searchTerms}" />
</OpenSearchDescription>
''';
    expect(
      OpdsService.parseOpenSearchTemplate(
        openSearchXml,
        baseUrl: 'https://standardebooks.org/feeds/opds',
      ),
      'https://standardebooks.org/opds/search?q={searchTerms}',
    );

    final opds2Json = jsonEncode({
      'metadata': {'title': 'Readium OPDS 2'},
      'links': [
        {'rel': 'search', 'href': '/search?q={searchTerms}'},
        {'rel': 'next', 'href': '/feed?page=2'},
      ],
      'navigation': [
        {'title': 'Science Fiction', 'href': '/scifi'},
      ],
      'publications': [
        {
          'metadata': {
            'identifier': 'pub-42',
            'title': 'The Time Machine',
            'author': {'name': 'H. G. Wells'},
          },
          'images': [
            {'href': '/img/time.jpg', 'width': 240},
          ],
          'links': [
            {
              'rel': 'http://opds-spec.org/acquisition/open-access',
              'href': '/dl/time_machine.epub',
              'type': 'application/epub+zip',
            },
          ],
        },
      ],
    });

    final feed2 = OpdsService.parseFeed(
      opds2Json,
      baseUrl: 'https://catalog.example.org/opds2.json',
      contentType: 'application/opds+json',
    );
    expect(feed2.isOpds2, isTrue);
    expect(feed2.entries.length, 2);
    expect(feed2.entries[0].isNavigation, isTrue);
    expect(feed2.entries[1].title, 'The Time Machine');
    expect(feed2.entries[1].author, 'H. G. Wells');
    expect(
      feed2.entries[1].preferredDownload?.href,
      'https://catalog.example.org/dl/time_machine.epub',
    );
  });

  test('CloudSyncService parses WebDAV PROPFIND XML and merges cross-device progress, bookmarks, and highlights', () async {
    const webDavXml = '''
<?xml version="1.0" encoding="utf-8"?>
<d:multistatus xmlns:d="DAV:">
  <d:response>
    <d:href>/dav/LunarLeaf/</d:href>
    <d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat>
  </d:response>
  <d:response>
    <d:href>/dav/LunarLeaf/SciFi/</d:href>
    <d:propstat><d:prop><d:displayname>SciFi</d:displayname><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat>
  </d:response>
  <d:response>
    <d:href>/dav/LunarLeaf/Dune.epub</d:href>
    <d:propstat><d:prop><d:displayname>Dune.epub</d:displayname><d:getcontentlength>524288</d:getcontentlength></d:prop></d:propstat>
  </d:response>
  <d:response>
    <d:href>/dav/LunarLeaf/notes.png</d:href>
    <d:propstat><d:prop><d:displayname>notes.png</d:displayname><d:getcontentlength>1024</d:getcontentlength></d:prop></d:propstat>
  </d:response>
</d:multistatus>
''';
    final listed = CloudSyncService.parseWebDavPropfindXml(
      webDavXml,
      requestPath: '/dav/LunarLeaf',
    );
    expect(listed.length, 2);
    expect(listed[0].isDirectory, isTrue);
    expect(listed[0].name, 'SciFi');
    expect(listed[1].isDirectory, isFalse);
    expect(listed[1].name, 'Dune.epub');

    // Cross-device Local Folder Sync round-trip between Device A and Device B
    final syncDir = Directory.systemTemp.createTempSync('lunarleaf_sync_test_');
    addTearDown(() {
      if (syncDir.existsSync()) syncDir.deleteSync(recursive: true);
    });

    final dbA =
        await AppDatabase.openInMemory(factory: databaseFactoryFfiNoIsolate);
    final dbB =
        await AppDatabase.openInMemory(factory: databaseFactoryFfiNoIsolate);
    addTearDown(() async {
      await dbA.close();
      await dbB.close();
    });

    final older = DateTime(2026, 12, 27, 10, 0);
    final newer = DateTime(2026, 12, 28, 18, 30);

    // Device A has newer progress (62%), a bookmark, and a highlight
    await dbA.books.upsert(
      Book(
        id: 'book_a',
        title: 'Dune',
        author: 'Frank Herbert',
        filePath: '/android/Books/Dune.epub',
        fileName: 'Dune.epub',
        fileFormat: BookFormat.epub,
        fileHash: 'sha_dune_123',
        progress: 0.62,
        readingStatus: ReadingStatus.reading,
        currentChapterIndex: 8,
        currentPage: 14,
        lastReadAt: newer,
        addedAt: older,
        updatedAt: newer,
      ),
    );
    await dbA.annotations.upsertBookmark(
      Bookmark(
        id: 'bm_device_a',
        bookId: 'book_a',
        title: 'Arrakis Arrival',
        chapterIndex: 8,
        pageNumber: 14,
        progress: 0.62,
        createdAt: newer,
      ),
    );
    await dbA.annotations.upsertHighlight(
      Highlight(
        id: 'hl_device_a',
        bookId: 'book_a',
        chapterIndex: 8,
        pageNumber: 14,
        selectedText: 'Fear is the mind-killer.',
        note: 'Litany against fear',
        colorValue: 0xFFFDE047,
        createdAt: newer,
        updatedAt: newer,
      ),
    );

    // Device B has the same book (different path & ID, same SHA-256 hash) at older progress (15%)
    await dbB.books.upsert(
      Book(
        id: 'book_b',
        title: 'Dune',
        author: 'Frank Herbert',
        filePath: '/ios/Documents/Dune.epub',
        fileName: 'Dune.epub',
        fileFormat: BookFormat.epub,
        fileHash: 'sha_dune_123',
        progress: 0.15,
        readingStatus: ReadingStatus.reading,
        currentChapterIndex: 2,
        currentPage: 3,
        lastReadAt: older,
        addedAt: older,
        updatedAt: older,
      ),
    );

    final cfg = CloudSyncConfig(
      provider: CloudProviderType.localFolder,
      remoteFolderPath: syncDir.path,
    );

    final syncA = CloudSyncService(database: dbA);
    final syncB = CloudSyncService(database: dbB);
    addTearDown(() {
      syncA.dispose();
      syncB.dispose();
    });

    await syncA.syncNow(cfg);
    final reportB = await syncB.syncNow(cfg);

    expect(reportB.booksUpdated, 1);
    expect(reportB.bookmarksMerged, 1);
    expect(reportB.highlightsMerged, 1);

    final syncedBookB = await dbB.books.findById('book_b');
    expect(syncedBookB?.progress, closeTo(0.62, 0.001));
    expect(syncedBookB?.currentChapterIndex, 8);
    expect(syncedBookB?.currentPage, 14);

    final bmsB = await dbB.annotations.getBookmarksForBook('book_b');
    expect(bmsB.length, 1);
    expect(bmsB.first.title, 'Arrakis Arrival');

    final hlsB = await dbB.annotations.getHighlightsForBook('book_b');
    expect(hlsB.length, 1);
    expect(hlsB.first.selectedText, 'Fear is the mind-killer.');
  });

  test('BackupRestoreService exports and restores complete library, annotations, stats, themes, and covers', () async {
    final tempDir = Directory.systemTemp.createTempSync('lunarleaf_backup_');
    addTearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    final srcCoversDir = Directory(p.join(tempDir.path, 'src_covers'))
      ..createSync(recursive: true);
    final dstCoversDir = Directory(p.join(tempDir.path, 'dst_covers'))
      ..createSync(recursive: true);
    final coverFile = File(p.join(srcCoversDir.path, 'cover_b1.png'))
      ..writeAsBytesSync([137, 80, 78, 71, 13, 10, 26, 10]);

    final dbSrc =
        await AppDatabase.openInMemory(factory: databaseFactoryFfiNoIsolate);
    final dbDst =
        await AppDatabase.openInMemory(factory: databaseFactoryFfiNoIsolate);
    addTearDown(() async {
      await dbSrc.close();
      await dbDst.close();
    });

    final now = DateTime(2026, 12, 28, 12, 0);
    await dbSrc.books.upsert(
      Book(
        id: 'b_bak_1',
        title: 'Atomic Habits',
        author: 'James Clear',
        filePath: '/books/atomic.epub',
        fileName: 'atomic.epub',
        fileFormat: BookFormat.epub,
        coverPath: coverFile.path,
        progress: 0.48,
        addedAt: now,
        updatedAt: now,
      ),
    );
    await dbSrc.shelves.upsertShelf(
      Shelf(id: 'sh_1', name: 'Favorites Shelf', createdAt: now),
    );
    await dbSrc.shelves.addBookToShelf(bookId: 'b_bak_1', shelfId: 'sh_1');
    await dbSrc.annotations.upsertBookmark(
      Bookmark(
        id: 'bm_bak_1',
        bookId: 'b_bak_1',
        title: 'Chapter 4',
        chapterIndex: 3,
        pageNumber: 12,
        progress: 0.48,
        createdAt: now,
      ),
    );
    await dbSrc.annotations.upsertHighlight(
      Highlight(
        id: 'hl_bak_1',
        bookId: 'b_bak_1',
        selectedText: 'You do not rise to the level of your goals.',
        colorValue: 0xFF86EFAC,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await dbSrc.stats.recordSession(
      ReadingSession(
        id: 'sess_1',
        bookId: 'b_bak_1',
        sessionDate: '2026-12-28',
        startedAt: now.subtract(const Duration(minutes: 25)),
        endedAt: now,
        durationSeconds: 1500,
        pagesRead: 18,
        wordsRead: 4500,
      ),
    );
    await dbSrc.settings.setString('custom_pref_key', 'lunarleaf_ok');

    final exporter = BackupRestoreService(
      database: dbSrc,
      coversDirectoryProvider: () async => srcCoversDir,
    );
    final exportReport = await exporter.exportBackupArchive(
      outputDirectory: tempDir,
    );
    expect(exportReport.booksCount, 1);
    expect(exportReport.shelvesCount, 1);
    expect(exportReport.bookmarksCount, 1);
    expect(exportReport.highlightsCount, 1);
    expect(exportReport.sessionsCount, 1);
    expect(exportReport.coversCount, 1);
    expect(File(exportReport.archivePath!).existsSync(), isTrue);

    final restorer = BackupRestoreService(
      database: dbDst,
      coversDirectoryProvider: () async => dstCoversDir,
    );
    final restoreReport = await restorer.restoreFromFile(
      exportReport.archivePath!,
      mode: BackupRestoreMode.replace,
    );
    expect(restoreReport.booksCount, 1);
    expect(restoreReport.coversCount, 1);

    final restoredBook = await dbDst.books.findById('b_bak_1');
    expect(restoredBook?.title, 'Atomic Habits');
    expect(restoredBook?.progress, closeTo(0.48, 0.001));
    expect(restoredBook?.coverPath, p.join(dstCoversDir.path, 'cover_b1.png'));
    expect(File(restoredBook!.coverPath!).existsSync(), isTrue);
    expect((await dbDst.annotations.getHighlightsForBook('b_bak_1')).length, 1);
    expect(await dbDst.settings.getString('custom_pref_key'), 'lunarleaf_ok');
  });

  test('WifiTransferService serves upload web page and imports uploaded e-books over HTTP', () async {
    final tempDir = Directory.systemTemp.createTempSync('lunarleaf_wifi_');
    addTearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    final db =
        await AppDatabase.openInMemory(factory: databaseFactoryFfiNoIsolate);
    addTearDown(db.close);

    var importedCallbackCount = 0;
    final wifi = WifiTransferService(
      database: db,
      uploadDirectoryProvider: () async => Directory(p.join(tempDir.path, 'uploads')),
      coversDirectoryProvider: () async => Directory(p.join(tempDir.path, 'covers')),
      onBookImported: () => importedCallbackCount++,
    );
    addTearDown(() async => wifi.stop());

    await wifi.start(preferredPort: 0);
    expect(wifi.isRunning, isTrue);
    expect(wifi.port, isNotNull);

    final prevOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = prevOverrides);

    final base = 'http://127.0.0.1:${wifi.port}';
    final pageResp = await http.get(Uri.parse('$base/'));
    expect(pageResp.statusCode, 200);
    expect(pageResp.body, contains('LunarLeaf Reader'));

    final uploadResp = await http.post(
      Uri.parse('$base/upload?filename=Wireless_Story.txt'),
      body: utf8.encode('Chapter 1\n\nSent wirelessly over local Wi-Fi.'),
    );
    expect(uploadResp.statusCode, 200);
    final uploadJson = jsonDecode(uploadResp.body) as Map<String, dynamic>;
    expect(uploadJson['ok'], isTrue);
    expect(importedCallbackCount, 1);
    expect(wifi.receivedBooks.length, 1);

    final apiResp = await http.get(Uri.parse('$base/api/books'));
    expect(apiResp.statusCode, 200);
    expect(apiResp.body, contains('Wireless Story'));
  });

  testWidgets('NetLibraryScreen shows OPDS catalogs, adds custom feed, and switches to Cloud Sync & Wi-Fi Transfer', (
    WidgetTester tester,
  ) async {
    final db =
        await AppDatabase.openInMemory(factory: databaseFactoryFfiNoIsolate);
    addTearDown(db.close);

    final libCtrl = LibraryController(db);
    await libCtrl.initialize();

    await tester.pumpWidget(
      AppDatabaseScope(
        database: db,
        child: MaterialApp(
          home: Scaffold(
            body: NetLibraryScreen(libraryController: libCtrl),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Standard Ebooks'), findsOneWidget);
    expect(find.text('Project Gutenberg'), findsOneWidget);
    expect(find.text('Feedbooks Public Domain'), findsOneWidget);

    // Add a custom OPDS feed
    await tester.tap(find.byKey(const ValueKey('add_custom_opds_button')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('opds_name_field')),
      'My Calibre Library',
    );
    await tester.enterText(
      find.byKey(const ValueKey('opds_url_field')),
      'http://192.168.1.50:8083/opds',
    );
    await tester.tap(find.byKey(const ValueKey('opds_save_catalog_button')));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('My Calibre Library'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('My Calibre Library'), findsOneWidget);

    // Switch to Cloud Sync tab
    await tester.tap(find.text('Cloud Sync'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sync_provider_webdav')), findsOneWidget);
    expect(find.byKey(const ValueKey('sync_provider_google_drive')), findsOneWidget);
    expect(find.byKey(const ValueKey('sync_provider_dropbox')), findsOneWidget);
    expect(find.byKey(const ValueKey('sync_provider_local_folder')), findsOneWidget);

    // Switch to Wi-Fi tab
    await tester.tap(find.text('Wi-Fi'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('wifi_transfer_toggle_button')), findsOneWidget);
  });

  test('CloudOAuthService generates RFC 7636 PKCE pairs, builds Dropbox auth URI, exchanges code, and refreshes tokens', () async {
    final pkce = CloudOAuthService.generatePkcePair();
    expect(pkce.codeVerifier.length, greaterThanOrEqualTo(43));
    expect(pkce.codeChallenge.length, greaterThanOrEqualTo(43));
    expect(pkce.codeVerifier.contains('='), isFalse);
    expect(pkce.codeChallenge.contains('='), isFalse);

    final authUri = CloudOAuthService.buildDropboxAuthUri(
      appKey: 'demo_dropbox_key',
      codeChallenge: pkce.codeChallenge,
      state: 'xyz_state',
    );
    expect(authUri.host, 'www.dropbox.com');
    expect(authUri.queryParameters['client_id'], 'demo_dropbox_key');
    expect(authUri.queryParameters['token_access_type'], 'offline');
    expect(authUri.queryParameters['code_challenge_method'], 'S256');
    expect(authUri.queryParameters['redirect_uri'], 'lunarleaf://oauth/dropbox');

    final mockClient = MockClient((req) async {
      if (req.url.path == '/oauth2/token') {
        final grant = req.bodyFields['grant_type'];
        if (grant == 'authorization_code') {
          return http.Response(
            jsonEncode({
              'access_token': 'dbx_access_1',
              'refresh_token': 'dbx_refresh_1',
              'expires_in': 14400,
            }),
            200,
          );
        }
        if (grant == 'refresh_token') {
          return http.Response(
            jsonEncode({
              'access_token': 'dbx_access_2',
              'expires_in': 14400,
            }),
            200,
          );
        }
      }
      if (req.url.path == '/2/users/get_current_account') {
        return http.Response(
          jsonEncode({
            'name': {'display_name': 'Jane Reader'},
            'email': 'jane@example.com',
          }),
          200,
        );
      }
      return http.Response('Not found', 404);
    });

    final oauth = CloudOAuthService(client: mockClient);
    addTearDown(oauth.dispose);

    final exchanged = await oauth.exchangeDropboxCode(
      appKey: 'demo_dropbox_key',
      code: 'auth_code_123',
      codeVerifier: pkce.codeVerifier,
    );
    expect(exchanged.accessToken, 'dbx_access_1');
    expect(exchanged.refreshToken, 'dbx_refresh_1');
    expect(exchanged.accountName, 'Jane Reader');
    expect(exchanged.accountEmail, 'jane@example.com');

    final refreshed = await oauth.refreshDropboxToken(
      refreshToken: exchanged.refreshToken,
      appKeyOverride: 'demo_dropbox_key',
      existingName: exchanged.accountName,
      existingEmail: exchanged.accountEmail,
    );
    expect(refreshed?.accessToken, 'dbx_access_2');
    expect(refreshed?.accountEmail, 'jane@example.com');
  });

  testWidgets('CloudSyncPanel provides 1-tap Sign in with Google and Connect Dropbox without raw token fields', (
    WidgetTester tester,
  ) async {
    final db =
        await AppDatabase.openInMemory(factory: databaseFactoryFfiNoIsolate);
    addTearDown(db.close);

    final libCtrl = LibraryController(db);
    await libCtrl.initialize();

    final fakeOAuth = _FakeCloudOAuthService();

    await tester.pumpWidget(
      AppDatabaseScope(
        database: db,
        child: MaterialApp(
          home: Scaffold(
            body: CloudSyncPanel(
              libraryController: libCtrl,
              oauthServiceOverride: fakeOAuth,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Switch to Google Drive -> should show 1-tap Sign in with Google button (no token box)
    await tester.tap(find.byKey(const ValueKey('sync_provider_google_drive')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('oauth_google_signin_button')), findsOneWidget);
    expect(find.text('Sign in with Google'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('oauth_google_signin_button')));
    await tester.pumpAndSettle();
    expect(find.text('Google Drive Connected'), findsOneWidget);
    expect(find.textContaining('jane@gmail.com'), findsWidgets);

    // Sign out
    await tester.tap(find.byKey(const ValueKey('oauth_signout_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('oauth_google_signin_button')), findsOneWidget);

    // Switch to Dropbox -> should show 1-tap Connect Dropbox button
    await tester.tap(find.byKey(const ValueKey('sync_provider_dropbox')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('oauth_dropbox_signin_button')), findsOneWidget);
    expect(find.text('Connect Dropbox'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('oauth_dropbox_signin_button')));
    await tester.pumpAndSettle();
    expect(find.text('Dropbox Connected'), findsOneWidget);
    expect(find.textContaining('jane@dropbox.example'), findsWidgets);
  });

  test(
    'CloudSyncService restores progress, highlights, custom shelves, tags, and reading stats after uninstall/reinstall',
    () async {
      final syncDir =
          await Directory.systemTemp.createTemp('lunarleaf_reinstall_sync_');
      addTearDown(() async {
        if (await syncDir.exists()) await syncDir.delete(recursive: true);
      });

      final syncCfg = CloudSyncConfig(
        provider: CloudProviderType.localFolder,
        remoteFolderPath: syncDir.path,
        syncProgress: true,
        syncAnnotations: true,
        syncSettings: false,
      );

      // --- Device 1 (Before Uninstall) ---
      final db1 = await AppDatabase.openInMemory(
        factory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(db1.close);

      final tRead = DateTime(2026, 12, 29, 18, 0);
      final book1 = Book(
        id: 'old_book_1',
        title: 'Deep Focus',
        author: 'A. Author',
        filePath: '/old/deep_focus.epub',
        fileName: 'deep_focus.epub',
        fileFormat: BookFormat.epub,
        fileHash: 'hash_deep_focus_123',
        progress: 0.42,
        readingStatus: ReadingStatus.reading,
        currentChapterIndex: 3,
        currentPage: 58,
        totalPages: 140,
        totalReadingSeconds: 1800,
        isFavorite: true,
        lastReadAt: tRead,
        addedAt: tRead.subtract(const Duration(days: 2)),
        updatedAt: tRead,
      );
      final book2 = Book(
        id: 'old_book_2',
        title: 'Unreimported Novel',
        filePath: '/old/other.epub',
        fileName: 'other.epub',
        fileFormat: BookFormat.epub,
        fileHash: 'hash_other_999',
        progress: 0.75,
        readingStatus: ReadingStatus.reading,
        currentPage: 90,
        lastReadAt: tRead,
        addedAt: tRead.subtract(const Duration(days: 2)),
        updatedAt: tRead,
      );
      await db1.books.upsert(book1);
      await db1.books.upsert(book2);

      final shelf = Shelf(
        id: 'shelf_study',
        name: 'Study Shelf',
        createdAt: tRead,
      );
      await db1.shelves.upsertShelf(shelf);
      await db1.shelves.addBookToShelf(bookId: book1.id, shelfId: shelf.id);

      const tag = BookTag(id: 'tag_focus', name: 'Productivity');
      await db1.shelves.upsertTag(tag);
      await db1.shelves.addTagToBook(bookId: book1.id, tagId: tag.id);

      await db1.annotations.upsertHighlight(
        Highlight(
          id: 'hl_reinstall_1',
          bookId: book1.id,
          selectedText: 'Deep work creates rare value.',
          colorValue: 0xFF86EFAC,
          createdAt: tRead,
          updatedAt: tRead,
        ),
      );
      await db1.stats.recordSession(
        ReadingSession(
          id: 'sess_reinstall_1',
          bookId: book1.id,
          startedAt: tRead.subtract(const Duration(minutes: 25)),
          endedAt: tRead,
          durationSeconds: 1500,
          pagesRead: 18,
          wordsRead: 4200,
          sessionDate: '2026-12-29',
        ),
      );

      final svc1 = CloudSyncService(database: db1);
      await svc1.syncNow(syncCfg);
      svc1.dispose();
      // Close DB #1 completely to simulate uninstalling the app.
      await db1.close();

      // --- Device 2 (After Uninstall & Reinstall, 1 hour later) ---
      final db2 = await AppDatabase.openInMemory(
        factory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(db2.close);

      // Re-import ONLY book1 as a brand new unread entry with a newer updatedAt!
      final tReinstall = DateTime(2026, 12, 29, 19, 30);
      final reimported = Book(
        id: 'brand_new_uuid_1',
        title: 'Deep Focus',
        author: 'A. Author',
        filePath: '/new/deep_focus.epub',
        fileName: 'deep_focus.epub',
        fileFormat: BookFormat.epub,
        fileHash: 'hash_deep_focus_123',
        progress: 0.0,
        readingStatus: ReadingStatus.unread,
        currentPage: 0,
        lastReadAt: null,
        addedAt: tReinstall,
        updatedAt: tReinstall,
      );
      await db2.books.upsert(reimported);

      final svc2 = CloudSyncService(database: db2);
      addTearDown(svc2.dispose);
      final report = await svc2.syncNow(syncCfg);

      expect(report.booksUpdated, 1);
      expect(report.shelvesMerged, 1);
      expect(report.tagsMerged, 1);
      expect(report.highlightsMerged, 1);
      expect(report.sessionsMerged, 1);

      final restoredBook = await db2.books.findById('brand_new_uuid_1');
      expect(restoredBook!.progress, closeTo(0.42, 0.001));
      expect(restoredBook.currentPage, 58);
      expect(restoredBook.currentChapterIndex, 3);
      expect(restoredBook.isFavorite, isTrue);

      final restoredShelves =
          await db2.shelves.getShelvesForBook(restoredBook.id);
      expect(restoredShelves.map((s) => s.name), contains('Study Shelf'));

      final restoredTags = await db2.shelves.getTagsForBook(restoredBook.id);
      expect(restoredTags.map((t) => t.name), contains('Productivity'));

      final restoredHighlights =
          await db2.annotations.getHighlightsForBook(restoredBook.id);
      expect(restoredHighlights.length, 1);
      expect(
        restoredHighlights.first.selectedText,
        'Deep work creates rare value.',
      );

      final restoredSessions =
          await db2.stats.getSessionsForBook(restoredBook.id);
      expect(restoredSessions.length, 1);
      expect(restoredSessions.first.durationSeconds, 1500);
      expect(restoredSessions.first.pagesRead, 18);

      // Verify unmatched book2 was NOT wiped from the cloud snapshot!
      final cloudJson = jsonDecode(
        await File('${syncDir.path}/${CloudSyncService.syncSnapshotFileName}')
            .readAsString(),
      ) as Map<String, dynamic>;
      final cloudBooks = (cloudJson['booksProgress'] as List).cast<Map>();
      expect(
        cloudBooks.any((b) => b['fileHash'] == 'hash_other_999'),
        isTrue,
      );
    },
  );

  test(
    'BackupRestoreService merge restore remaps re-imported books and preserves existing shelves/highlights without cascade loss',
    () async {
      final tempDir =
          await Directory.systemTemp.createTemp('lunarleaf_backup_merge_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      // 1. Export backup from DB #1
      final db1 = await AppDatabase.openInMemory(
        factory: databaseFactoryFfiNoIsolate,
      );
      final t1 = DateTime(2026, 12, 29, 10, 0);
      await db1.books.upsert(
        Book(
          id: 'orig_book_1',
          title: 'Clean Craft',
          author: 'Author One',
          filePath: '/old_phone/clean_craft.epub',
          fileName: 'clean_craft.epub',
          fileFormat: BookFormat.epub,
          fileHash: 'hash_clean_craft_abc',
          progress: 0.65,
          readingStatus: ReadingStatus.reading,
          currentPage: 120,
          totalReadingSeconds: 3600,
          lastReadAt: t1,
          addedAt: t1,
          updatedAt: t1,
        ),
      );
      await db1.shelves.upsertShelf(
        Shelf(id: 'shelf_orig', name: 'Favorites', createdAt: t1),
      );
      await db1.shelves.addBookToShelf(
        bookId: 'orig_book_1',
        shelfId: 'shelf_orig',
      );
      await db1.annotations.upsertHighlight(
        Highlight(
          id: 'hl_orig_1',
          bookId: 'orig_book_1',
          selectedText: 'Craftsmanship matters.',
          colorValue: 0xFFFDE047,
          createdAt: t1,
          updatedAt: t1,
        ),
      );
      await db1.stats.recordSession(
        ReadingSession(
          id: 'rs_orig_1',
          bookId: 'orig_book_1',
          startedAt: t1.subtract(const Duration(minutes: 30)),
          endedAt: t1,
          durationSeconds: 1800,
          pagesRead: 22,
          wordsRead: 5000,
          sessionDate: '2026-12-29',
        ),
      );

      final svc1 = BackupRestoreService(
        database: db1,
        coversDirectoryProvider: () async => Directory('${tempDir.path}/c1'),
      );
      final exported = await svc1.exportBackupArchive(
        outputDirectory: tempDir,
      );
      await db1.close();

      // 2. Reinstall DB #2 with book already re-imported under a NEW UUID and
      //    a shelf with the same name ("Favorites") already present!
      final db2 = await AppDatabase.openInMemory(
        factory: databaseFactoryFfiNoIsolate,
      );
      addTearDown(db2.close);

      final t2 = DateTime(2026, 12, 29, 20, 0);
      await db2.books.upsert(
        Book(
          id: 'new_phone_uuid',
          title: 'Clean Craft',
          author: 'Author One',
          filePath: '/new_phone/clean_craft.epub',
          fileName: 'clean_craft.epub',
          fileFormat: BookFormat.epub,
          fileHash: 'hash_clean_craft_abc',
          progress: 0.0,
          addedAt: t2,
          updatedAt: t2,
        ),
      );
      await db2.shelves.upsertShelf(
        Shelf(id: 'shelf_new_uuid', name: 'Favorites', createdAt: t2),
      );

      final svc2 = BackupRestoreService(
        database: db2,
        coversDirectoryProvider: () async => Directory('${tempDir.path}/c2'),
      );
      await svc2.restoreFromFile(
        exported.archivePath!,
        mode: BackupRestoreMode.merge,
      );

      // Should remap cleanly to `new_phone_uuid`, keeping new path AND restoring
      // progress, shelf link, highlight, and reading session!
      final restoredBook = await db2.books.findById('new_phone_uuid');
      expect(restoredBook, isNotNull);
      expect(restoredBook!.filePath, '/new_phone/clean_craft.epub');
      expect(restoredBook.progress, closeTo(0.65, 0.001));
      expect(restoredBook.currentPage, 120);

      final shelves = await db2.shelves.getShelvesForBook('new_phone_uuid');
      expect(shelves.map((s) => s.name), contains('Favorites'));

      final highlights =
          await db2.annotations.getHighlightsForBook('new_phone_uuid');
      expect(highlights.length, 1);
      expect(highlights.first.selectedText, 'Craftsmanship matters.');

      final sessions = await db2.stats.getSessionsForBook('new_phone_uuid');
      expect(sessions.length, 1);
      expect(sessions.first.durationSeconds, 1800);
    },
  );
}

class _FakeCloudOAuthService extends CloudOAuthService {
  @override
  Future<CloudOAuthTokenResult> signInWithGoogle() async {
    return CloudOAuthTokenResult(
      accessToken: 'fake_google_token',
      expiresAt: DateTime.now().add(const Duration(minutes: 55)),
      accountName: 'Jane Reader',
      accountEmail: 'jane@gmail.com',
    );
  }

  @override
  Future<CloudOAuthTokenResult> signInWithDropbox({
    String? appKeyOverride,
  }) async {
    return CloudOAuthTokenResult(
      accessToken: 'fake_dropbox_token',
      refreshToken: 'fake_dropbox_refresh',
      expiresAt: DateTime.now().add(const Duration(hours: 4)),
      accountName: 'Jane Reader',
      accountEmail: 'jane@dropbox.example',
    );
  }

  @override
  Future<void> signOut(
    CloudProviderType provider, {
    String? currentAccessToken,
  }) async {}
}
