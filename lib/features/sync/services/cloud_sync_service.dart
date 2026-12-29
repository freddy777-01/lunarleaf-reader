import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:xml/xml.dart';

import '../../../core/database/database.dart';
import '../../../core/models/models.dart';
import '../../library/data/book_import_service.dart';
import '../../stats/models/reading_goal_config.dart';
import '../models/sync_models.dart';
import 'cloud_oauth_service.dart';

/// Joplin-inspired local-first Cloud Storage & Position Sync engine supporting:
/// - **WebDAV** (Nextcloud, Synology, OwnCloud, generic WebDAV)
/// - **Google Drive** (REST API v3 with automatic OAuth token refresh)
/// - **Dropbox** (API v2 with automatic PKCE refresh-token rotation)
/// - **Local Folder** (Syncthing / shared device folder)
///
/// Matches books across devices by SHA-256 `fileHash`, falling back to
/// normalized `fileName` or `id`, so reading progress, bookmarks, and
/// highlights merge cleanly regardless of platform file paths.
class CloudSyncService {
  CloudSyncService({
    required AppDatabase database,
    http.Client? client,
    CloudOAuthService? oauthService,
    this.onConfigRefreshed,
  })  : _db = database,
        _client = client ?? http.Client(),
        _oauthService = oauthService ?? CloudOAuthService(client: client),
        _ownsOAuthService = oauthService == null;

  static const String syncSnapshotFileName = 'lunarleaf_sync_v1.json';

  final AppDatabase _db;
  final http.Client _client;
  final CloudOAuthService _oauthService;
  final bool _ownsOAuthService;
  final Future<void> Function(CloudSyncConfig refreshed)? onConfigRefreshed;

  /// Silently refreshes expired Google Drive or Dropbox access tokens before
  /// making cloud API requests and persists the refreshed config automatically.
  Future<CloudSyncConfig> ensureFreshConfig(
    CloudSyncConfig config, {
    bool forceRefresh = false,
  }) async {
    if (!config.isOAuthProvider) return config;

    final needsRefresh = forceRefresh ||
        config.passwordOrToken.trim().isEmpty ||
        config.isTokenExpiredOrExpiringSoon;
    if (!needsRefresh) return config;

    CloudOAuthTokenResult? refreshed;
    if (config.provider == CloudProviderType.googleDrive) {
      refreshed = await _oauthService.refreshGoogleToken(
        previousAccessToken: config.passwordOrToken,
        forceRefresh: forceRefresh,
      );
    } else if (config.provider == CloudProviderType.dropbox &&
        config.refreshToken.trim().isNotEmpty) {
      refreshed = await _oauthService.refreshDropboxToken(
        refreshToken: config.refreshToken,
        existingName: config.accountName,
        existingEmail: config.accountEmail,
      );
    }

    if (refreshed == null || refreshed.accessToken.isEmpty) {
      return config;
    }

    final updated = config.copyWith(
      passwordOrToken: refreshed.accessToken,
      refreshToken: refreshed.refreshToken.isNotEmpty
          ? refreshed.refreshToken
          : config.refreshToken,
      tokenExpiresAt: refreshed.expiresAt,
      accountName: refreshed.accountName.isNotEmpty
          ? refreshed.accountName
          : config.accountName,
      accountEmail: refreshed.accountEmail.isNotEmpty
          ? refreshed.accountEmail
          : config.accountEmail,
    );
    await _db.settings.setJsonMap(CloudSyncConfig.storageKey, updated.toJson());
    await onConfigRefreshed?.call(updated);
    return updated;
  }

  /// Lists remote folders and supported e-book files at [subPath] (relative to
  /// `config.remoteFolderPath`).
  Future<List<RemoteCloudFile>> listRemoteFiles(
    CloudSyncConfig config, {
    String subPath = '',
  }) async {
    final active = await ensureFreshConfig(config);
    try {
      return await _listRemoteFilesWithConfig(active, subPath: subPath);
    } on HttpException catch (e) {
      if (active.isOAuthProvider && e.message.contains('401')) {
        final retried = await ensureFreshConfig(active, forceRefresh: true);
        if (retried.passwordOrToken != active.passwordOrToken) {
          return _listRemoteFilesWithConfig(retried, subPath: subPath);
        }
      }
      rethrow;
    }
  }

  Future<List<RemoteCloudFile>> _listRemoteFilesWithConfig(
    CloudSyncConfig config, {
    String subPath = '',
  }) async {
    return switch (config.provider) {
      CloudProviderType.webdav => _listWebDav(config, subPath: subPath),
      CloudProviderType.googleDrive => _listGoogleDrive(config, subPath: subPath),
      CloudProviderType.dropbox => _listDropbox(config, subPath: subPath),
      CloudProviderType.localFolder => _listLocalFolder(config, subPath: subPath),
    };
  }

  /// Downloads a remote e-book from cloud storage into [downloadDir] and
  /// imports it into the LunarLeaf library.
  Future<ImportResult> downloadAndImportRemoteBook({
    required CloudSyncConfig config,
    required RemoteCloudFile file,
    required Directory downloadDir,
    required BookImportService importService,
  }) async {
    if (!await downloadDir.exists()) {
      await downloadDir.create(recursive: true);
    }
    final active = await ensureFreshConfig(config);
    List<int> bytes;
    try {
      bytes = await _downloadFileBytes(active, file);
    } on HttpException catch (e) {
      if (active.isOAuthProvider && e.message.contains('401')) {
        final retried = await ensureFreshConfig(active, forceRefresh: true);
        bytes = await _downloadFileBytes(retried, file);
      } else {
        rethrow;
      }
    }
    final safeName = p.basename(file.name).replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
    final targetPath = p.join(downloadDir.path, safeName);
    await File(targetPath).writeAsBytes(bytes, flush: true);
    return importService.importFile(targetPath);
  }

  /// Runs a full bidirectional local-first sync cycle:
  /// 1. Silently refreshes OAuth access token if needed.
  /// 2. Pulls remote `lunarleaf_sync_v1.json` (if present), retrying on HTTP 401.
  /// 3. Merges newer reading positions, shelves, tags, reading stats/sessions,
  ///    bookmarks, highlights, and optional settings into local SQLite.
  /// 4. Builds the merged snapshot (preserving unmatched remote entries for books
  ///    not yet imported on this device) and pushes it back to the remote target.
  Future<SyncMergeReport> syncNow(CloudSyncConfig config) async {
    var active = await ensureFreshConfig(config);
    Map<String, dynamic>? remoteJson;
    try {
      List<int>? remoteBytes;
      try {
        remoteBytes = await _readSyncSnapshotBytes(active);
      } on HttpException catch (e) {
        if (active.isOAuthProvider && e.message.contains('401')) {
          final retried = await ensureFreshConfig(active, forceRefresh: true);
          if (retried.passwordOrToken != active.passwordOrToken) {
            active = retried;
            remoteBytes = await _readSyncSnapshotBytes(active);
          } else {
            rethrow;
          }
        } else {
          rethrow;
        }
      }
      if (remoteBytes != null && remoteBytes.isNotEmpty) {
        final decoded = jsonDecode(utf8.decode(remoteBytes));
        if (decoded is Map<String, dynamic>) {
          remoteJson = decoded;
        }
      }
    } catch (_) {
      remoteJson = null;
    }

    var booksUpdated = 0;
    var bookmarksMerged = 0;
    var highlightsMerged = 0;
    var shelvesMerged = 0;
    var tagsMerged = 0;
    var sessionsMerged = 0;

    if (remoteJson != null) {
      final merged = await mergeSnapshotIntoDatabase(
        remoteJson,
        syncProgress: active.syncProgress,
        syncAnnotations: active.syncAnnotations,
        syncSettings: active.syncSettings,
      );
      booksUpdated = merged.booksUpdated;
      bookmarksMerged = merged.bookmarksMerged;
      highlightsMerged = merged.highlightsMerged;
      shelvesMerged = merged.shelvesMerged;
      tagsMerged = merged.tagsMerged;
      sessionsMerged = merged.sessionsMerged;
    }

    final localSnapshot = await buildLocalSnapshot(
      includeProgress: active.syncProgress,
      includeAnnotations: active.syncAnnotations,
      includeSettings: active.syncSettings,
    );
    final outgoingSnapshot = remoteJson != null
        ? _preserveUnmatchedRemoteEntries(localSnapshot, remoteJson)
        : localSnapshot;

    final payloadBytes = utf8.encode(
      const JsonEncoder.withIndent('  ').convert(outgoingSnapshot),
    );
    try {
      await _writeSyncSnapshotBytes(active, payloadBytes);
    } on HttpException catch (e) {
      if (active.isOAuthProvider && e.message.contains('401')) {
        active = await ensureFreshConfig(active, forceRefresh: true);
        await _writeSyncSnapshotBytes(active, payloadBytes);
      } else {
        rethrow;
      }
    }

    return SyncMergeReport(
      booksUpdated: booksUpdated,
      bookmarksMerged: bookmarksMerged,
      highlightsMerged: highlightsMerged,
      shelvesMerged: shelvesMerged,
      tagsMerged: tagsMerged,
      sessionsMerged: sessionsMerged,
      uploadedToRemote: true,
      timestamp: DateTime.now(),
    );
  }

  /// Builds a portable JSON snapshot of local reading positions, shelves,
  /// tags, reading sessions/stats, bookmarks, highlights, and optional settings.
  Future<Map<String, dynamic>> buildLocalSnapshot({
    bool includeProgress = true,
    bool includeAnnotations = true,
    bool includeSettings = false,
  }) async {
    final books = await _db.books.query(
      const BookQueryFilter(includeHidden: true),
    );
    final syncKeyByBookId = <String, String>{};
    final progressItems = <Map<String, dynamic>>[];
    final bookmarksList = <Map<String, dynamic>>[];
    final highlightsList = <Map<String, dynamic>>[];

    for (final book in books) {
      final matchKey = _bookSyncKey(book);
      syncKeyByBookId[book.id] = matchKey;

      if (includeProgress) {
        progressItems.add({
          'syncKey': matchKey,
          'bookId': book.id,
          'fileHash': book.fileHash,
          'fileName': book.fileName,
          'title': book.title,
          'progress': book.progress,
          'readingStatus': book.readingStatus.name,
          'currentChapterIndex': book.currentChapterIndex,
          'currentChapterTitle': book.currentChapterTitle,
          'currentPage': book.currentPage,
          'totalPages': book.totalPages,
          'locatorJson': book.locatorJson,
          'totalReadingSeconds': book.totalReadingSeconds,
          'isFavorite': book.isFavorite,
          'rating': book.rating,
          'lastReadAt': book.lastReadAt?.millisecondsSinceEpoch,
          'updatedAt': book.updatedAt.millisecondsSinceEpoch,
        });
      }

      if (includeAnnotations) {
        final bms = await _db.annotations.getBookmarksForBook(book.id);
        for (final bm in bms) {
          bookmarksList.add({
            'syncKey': matchKey,
            'fileHash': book.fileHash,
            'fileName': book.fileName,
            'bookmark': bm.toMap(),
          });
        }
        final hls = await _db.annotations.getHighlightsForBook(book.id);
        for (final hl in hls) {
          highlightsList.add({
            'syncKey': matchKey,
            'fileHash': book.fileHash,
            'fileName': book.fileName,
            'highlight': hl.toMap(),
          });
        }
      }
    }

    // Export shelves, tags, and book assignments + reading sessions/stats.
    final shelvesList = <Map<String, dynamic>>[];
    final bookShelvesList = <Map<String, dynamic>>[];
    final tagsList = <Map<String, dynamic>>[];
    final bookTagsList = <Map<String, dynamic>>[];
    final readingSessionsList = <Map<String, dynamic>>[];
    Map<String, dynamic>? readingGoalMap;

    if (includeProgress) {
      final allShelves = await _db.shelves.getAllShelves(includePrivate: true);
      final shelfNameById = <String, String>{};
      for (final shelf in allShelves) {
        shelfNameById[shelf.id] = shelf.name;
        shelvesList.add(shelf.toMap());
      }

      final rawBookShelves = await _db.rawDatabase.query('book_shelves');
      for (final row in rawBookShelves) {
        final bookId = row['book_id'] as String?;
        final shelfId = row['shelf_id'] as String?;
        final syncKey = bookId != null ? syncKeyByBookId[bookId] : null;
        if (syncKey == null || shelfId == null) continue;
        bookShelvesList.add({
          'syncKey': syncKey,
          'shelfId': shelfId,
          'shelfName': shelfNameById[shelfId],
          'addedAt': row['added_at'],
        });
      }

      final allTags = await _db.shelves.getAllTags();
      final tagNameById = <String, String>{};
      for (final tag in allTags) {
        tagNameById[tag.id] = tag.name;
        tagsList.add(tag.toMap());
      }

      final rawBookTags = await _db.rawDatabase.query('book_tags');
      for (final row in rawBookTags) {
        final bookId = row['book_id'] as String?;
        final tagId = row['tag_id'] as String?;
        final syncKey = bookId != null ? syncKeyByBookId[bookId] : null;
        if (syncKey == null || tagId == null) continue;
        bookTagsList.add({
          'syncKey': syncKey,
          'tagId': tagId,
          'tagName': tagNameById[tagId],
        });
      }

      final rawSessions = await _db.rawDatabase.query('reading_sessions');
      for (final row in rawSessions) {
        final bookId = row['book_id'] as String?;
        final syncKey = bookId != null ? syncKeyByBookId[bookId] : null;
        if (syncKey == null) continue;
        readingSessionsList.add({
          'syncKey': syncKey,
          'session': Map<String, dynamic>.from(row),
        });
      }

      readingGoalMap =
          await _db.settings.getJsonMap(ReadingGoalConfig.storageKey);
    }

    Map<String, String>? settingsMap;
    if (includeSettings) {
      final raw = await _db.rawDatabase.query('app_settings');
      settingsMap = {
        for (final row in raw)
          if ((row['key'] as String) != CloudSyncConfig.storageKey)
            row['key'] as String: row['value'] as String,
      };
    }

    return {
      'format': 'lunarleaf_sync',
      'version': 2,
      'exportedAt': DateTime.now().millisecondsSinceEpoch,
      'booksProgress': progressItems,
      'bookmarks': bookmarksList,
      'highlights': highlightsList,
      'shelves': shelvesList,
      'bookShelves': bookShelvesList,
      'tags': tagsList,
      'bookTags': bookTagsList,
      'readingSessions': readingSessionsList,
      'readingGoal': ?readingGoalMap,
      'settings': ?settingsMap,
    };
  }

  /// Keeps remote records for books not currently present in the local DB so
  /// reinstalling and re-importing a subset of books never wipes cloud data
  /// for the rest of the user's library.
  Map<String, dynamic> _preserveUnmatchedRemoteEntries(
    Map<String, dynamic> local,
    Map<String, dynamic> remote,
  ) {
    final localProgress =
        List<Map<String, dynamic>>.from(
          ((local['booksProgress'] as List?) ?? const [])
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m)),
        );
    final localKeys = <String>{
      for (final item in localProgress)
        if (item['syncKey'] is String) item['syncKey'] as String,
    };

    for (final raw in (remote['booksProgress'] as List?) ?? const []) {
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      final key = item['syncKey'] as String?;
      if (key != null && !localKeys.contains(key)) {
        localProgress.add(item);
      }
    }

    List<Map<String, dynamic>> preserveList(
      String field, {
      String? nestedIdField,
    }) {
      final merged = <Map<String, dynamic>>[
        for (final raw in (local[field] as List?) ?? const [])
          if (raw is Map) Map<String, dynamic>.from(raw),
      ];
      final existingIds = <String>{};
      if (nestedIdField != null) {
        for (final item in merged) {
          final nested = item[nestedIdField];
          if (nested is Map && nested['id'] is String) {
            existingIds.add(nested['id'] as String);
          }
        }
      }
      for (final raw in (remote[field] as List?) ?? const []) {
        if (raw is! Map) continue;
        final item = Map<String, dynamic>.from(raw);
        final key = item['syncKey'] as String?;
        if (key == null || localKeys.contains(key)) continue;
        if (nestedIdField != null) {
          final nested = item[nestedIdField];
          final id = nested is Map ? nested['id'] as String? : null;
          if (id != null && !existingIds.add(id)) continue;
        }
        merged.add(item);
      }
      return merged;
    }

    return {
      ...local,
      'booksProgress': localProgress,
      'bookmarks': preserveList('bookmarks', nestedIdField: 'bookmark'),
      'highlights': preserveList('highlights', nestedIdField: 'highlight'),
      'readingSessions':
          preserveList('readingSessions', nestedIdField: 'session'),
      'bookShelves': preserveList('bookShelves'),
      'bookTags': preserveList('bookTags'),
    };
  }

  /// Deterministically merges a remote sync snapshot into local SQLite.
  ///
  /// - Matches local books by SHA-256 `fileHash`, then lowercase `fileName`, then `bookId`.
  /// - Reading progress compares `lastReadAt` (so freshly re-imported unread books
  ///   with `lastReadAt == null` always restore cloud progress instead of overwriting it).
  /// - Shelves, tags, book-shelf/tag assignments, reading sessions, bookmarks, and
  ///   highlights union-merge cleanly without losing local data.
  Future<SyncMergeReport> mergeSnapshotIntoDatabase(
    Map<String, dynamic> snapshot, {
    bool syncProgress = true,
    bool syncAnnotations = true,
    bool syncSettings = false,
  }) async {
    final localBooks = await _db.books.query(
      const BookQueryFilter(includeHidden: true),
    );
    final byHash = <String, Book>{};
    final byFileName = <String, Book>{};
    final byId = <String, Book>{};

    for (final book in localBooks) {
      byId[book.id] = book;
      if (book.fileHash != null && book.fileHash!.isNotEmpty) {
        byHash[book.fileHash!] = book;
      }
      byFileName[book.fileName.toLowerCase()] = book;
    }

    Book? matchLocalBook({
      String? syncKey,
      String? fileHash,
      String? fileName,
      String? bookId,
    }) {
      if (fileHash != null &&
          fileHash.isNotEmpty &&
          byHash.containsKey(fileHash)) {
        return byHash[fileHash];
      }
      if (syncKey != null && syncKey.startsWith('sha256:')) {
        final h = syncKey.substring(7);
        if (byHash.containsKey(h)) return byHash[h];
      }
      if (fileName != null &&
          fileName.isNotEmpty &&
          byFileName.containsKey(fileName.toLowerCase())) {
        return byFileName[fileName.toLowerCase()];
      }
      if (syncKey != null && syncKey.startsWith('name:')) {
        final n = syncKey.substring(5).toLowerCase();
        if (byFileName.containsKey(n)) return byFileName[n];
      }
      if (bookId != null && byId.containsKey(bookId)) {
        return byId[bookId];
      }
      return null;
    }

    var booksUpdated = 0;
    var bookmarksMerged = 0;
    var highlightsMerged = 0;
    var shelvesMerged = 0;
    var tagsMerged = 0;
    var sessionsMerged = 0;

    if (syncProgress) {
      // 1. Merge reading progress & status per book.
      final rawProgress = (snapshot['booksProgress'] as List?) ?? const [];
      for (final raw in rawProgress.whereType<Map>()) {
        final item = raw.cast<String, dynamic>();
        final local = matchLocalBook(
          syncKey: item['syncKey'] as String?,
          fileHash: item['fileHash'] as String?,
          fileName: item['fileName'] as String?,
          bookId: item['bookId'] as String?,
        );
        if (local == null) continue;

        final remoteLastReadMs = (item['lastReadAt'] as num?)?.toInt();
        final remoteUpdatedMs = (item['updatedAt'] as num?)?.toInt() ?? 0;
        final remoteProgress = (item['progress'] as num?)?.toDouble() ?? 0.0;
        final remoteSeconds =
            (item['totalReadingSeconds'] as num?)?.toInt() ?? 0;
        final remoteFavorite = (item['isFavorite'] as bool?) ?? false;
        final remoteRating = (item['rating'] as num?)?.toDouble();

        // Compare actual reading timestamps (not import updatedAt) so a freshly
        // re-imported unread book on a reinstalled app always restores cloud progress.
        final localReadMs = local.lastReadAt?.millisecondsSinceEpoch ?? 0;
        final remoteReadMs = remoteLastReadMs ?? 0;
        final localIsUnreadImport =
            local.lastReadAt == null &&
            local.progress <= 0.0 &&
            local.totalReadingSeconds == 0;
        final remoteHasReadingData =
            remoteReadMs > 0 ||
            remoteProgress > 0.0 ||
            remoteSeconds > 0 ||
            remoteFavorite ||
            (remoteRating != null && remoteRating > 0);

        final shouldTakeRemote =
            (localIsUnreadImport && remoteHasReadingData) ||
            remoteReadMs > localReadMs ||
            (remoteReadMs == localReadMs && remoteProgress > local.progress) ||
            remoteSeconds > local.totalReadingSeconds;

        if (shouldTakeRemote) {
          final mergedSeconds = remoteSeconds > local.totalReadingSeconds
              ? remoteSeconds
              : local.totalReadingSeconds;
          final takePosition =
              (localIsUnreadImport && remoteHasReadingData) ||
              remoteReadMs > localReadMs ||
              (remoteReadMs == localReadMs && remoteProgress > local.progress);
          final updated = local.copyWith(
            progress: takePosition
                ? remoteProgress.clamp(0.0, 1.0)
                : local.progress,
            readingStatus: takePosition
                ? ReadingStatus.fromName(
                    (item['readingStatus'] as String?) ??
                        local.readingStatus.name,
                  )
                : local.readingStatus,
            currentChapterIndex: takePosition
                ? ((item['currentChapterIndex'] as num?)?.toInt() ??
                    local.currentChapterIndex)
                : local.currentChapterIndex,
            currentChapterTitle: takePosition
                ? ((item['currentChapterTitle'] as String?) ??
                    local.currentChapterTitle)
                : local.currentChapterTitle,
            currentPage: takePosition
                ? ((item['currentPage'] as num?)?.toInt() ?? local.currentPage)
                : local.currentPage,
            totalPages: takePosition
                ? ((item['totalPages'] as num?)?.toInt() ?? local.totalPages)
                : local.totalPages,
            locatorJson: takePosition
                ? ((item['locatorJson'] as String?) ?? local.locatorJson)
                : local.locatorJson,
            totalReadingSeconds: mergedSeconds,
            isFavorite: local.isFavorite || remoteFavorite,
            rating: local.rating <= 0
                ? (remoteRating ?? local.rating)
                : local.rating,
            lastReadAt: remoteReadMs > localReadMs
                ? DateTime.fromMillisecondsSinceEpoch(remoteReadMs)
                : local.lastReadAt,
            updatedAt: DateTime.fromMillisecondsSinceEpoch(
              remoteUpdatedMs > local.updatedAt.millisecondsSinceEpoch
                  ? remoteUpdatedMs
                  : DateTime.now().millisecondsSinceEpoch,
            ),
          );
          await _db.books.upsert(updated);
          byId[local.id] = updated;
          booksUpdated++;
        }
      }

      // 2. Merge custom shelves & book-to-shelf memberships.
      final existingShelves =
          await _db.shelves.getAllShelves(includePrivate: true);
      final localShelfIdById = <String, String>{
        for (final s in existingShelves) s.id: s.id,
      };
      final localShelfIdByLowerName = <String, String>{
        for (final s in existingShelves) s.name.trim().toLowerCase(): s.id,
      };
      final remoteShelfIdToLocalId = <String, String>{};

      final rawShelves = (snapshot['shelves'] as List?) ?? const [];
      for (final raw in rawShelves.whereType<Map>()) {
        final m = raw.cast<String, dynamic>();
        final remoteId = m['id'] as String?;
        final name = (m['name'] as String?)?.trim() ?? '';
        if (remoteId == null || name.isEmpty) continue;

        final lower = name.toLowerCase();
        if (localShelfIdById.containsKey(remoteId)) {
          remoteShelfIdToLocalId[remoteId] = remoteId;
        } else if (localShelfIdByLowerName.containsKey(lower)) {
          remoteShelfIdToLocalId[remoteId] = localShelfIdByLowerName[lower]!;
        } else {
          final shelf = Shelf(
            id: remoteId,
            name: name,
            iconName: m['icon_name'] as String?,
            colorValue: (m['color_value'] as num?)?.toInt(),
            isPrivate: ((m['is_private'] as num?)?.toInt() ?? 0) == 1,
            sortOrder: (m['sort_order'] as num?)?.toInt() ?? 0,
            createdAt: DateTime.fromMillisecondsSinceEpoch(
              (m['created_at'] as num?)?.toInt() ??
                  DateTime.now().millisecondsSinceEpoch,
            ),
          );
          await _db.shelves.upsertShelf(shelf);
          localShelfIdById[shelf.id] = shelf.id;
          localShelfIdByLowerName[lower] = shelf.id;
          remoteShelfIdToLocalId[remoteId] = shelf.id;
          shelvesMerged++;
        }
      }

      final rawBookShelves = (snapshot['bookShelves'] as List?) ?? const [];
      for (final raw in rawBookShelves.whereType<Map>()) {
        final item = raw.cast<String, dynamic>();
        final local = matchLocalBook(syncKey: item['syncKey'] as String?);
        if (local == null) continue;
        final remoteShelfId = item['shelfId'] as String?;
        final shelfName = (item['shelfName'] as String?)?.trim().toLowerCase();
        final resolvedShelfId =
            (remoteShelfId != null
                ? remoteShelfIdToLocalId[remoteShelfId] ??
                    localShelfIdById[remoteShelfId]
                : null) ??
            (shelfName != null ? localShelfIdByLowerName[shelfName] : null);
        if (resolvedShelfId == null) continue;

        final addedAtMs = (item['addedAt'] as num?)?.toInt();
        await _db.shelves.addBookToShelf(
          bookId: local.id,
          shelfId: resolvedShelfId,
          addedAt: addedAtMs != null
              ? DateTime.fromMillisecondsSinceEpoch(addedAtMs)
              : null,
        );
      }

      // 3. Merge custom tags & book-to-tag memberships.
      final existingTags = await _db.shelves.getAllTags();
      final localTagIdById = <String, String>{
        for (final t in existingTags) t.id: t.id,
      };
      final localTagIdByLowerName = <String, String>{
        for (final t in existingTags) t.name.trim().toLowerCase(): t.id,
      };
      final remoteTagIdToLocalId = <String, String>{};

      final rawTags = (snapshot['tags'] as List?) ?? const [];
      for (final raw in rawTags.whereType<Map>()) {
        final m = raw.cast<String, dynamic>();
        final remoteId = m['id'] as String?;
        final name = (m['name'] as String?)?.trim() ?? '';
        if (remoteId == null || name.isEmpty) continue;

        final lower = name.toLowerCase();
        if (localTagIdById.containsKey(remoteId)) {
          remoteTagIdToLocalId[remoteId] = remoteId;
        } else if (localTagIdByLowerName.containsKey(lower)) {
          remoteTagIdToLocalId[remoteId] = localTagIdByLowerName[lower]!;
        } else {
          final tag = BookTag(
            id: remoteId,
            name: name,
            colorValue: (m['color_value'] as num?)?.toInt(),
          );
          await _db.shelves.upsertTag(tag);
          localTagIdById[tag.id] = tag.id;
          localTagIdByLowerName[lower] = tag.id;
          remoteTagIdToLocalId[remoteId] = tag.id;
          tagsMerged++;
        }
      }

      final rawBookTags = (snapshot['bookTags'] as List?) ?? const [];
      for (final raw in rawBookTags.whereType<Map>()) {
        final item = raw.cast<String, dynamic>();
        final local = matchLocalBook(syncKey: item['syncKey'] as String?);
        if (local == null) continue;
        final remoteTagId = item['tagId'] as String?;
        final tagName = (item['tagName'] as String?)?.trim().toLowerCase();
        final resolvedTagId =
            (remoteTagId != null
                ? remoteTagIdToLocalId[remoteTagId] ??
                    localTagIdById[remoteTagId]
                : null) ??
            (tagName != null ? localTagIdByLowerName[tagName] : null);
        if (resolvedTagId == null) continue;

        await _db.shelves.addTagToBook(
          bookId: local.id,
          tagId: resolvedTagId,
        );
      }

      // 4. Merge reading statistics (reading_sessions) & daily reading goal.
      final existingSessionRows = await _db.rawDatabase.query(
        'reading_sessions',
        columns: const ['id'],
      );
      final existingSessionIds = <String>{
        for (final row in existingSessionRows)
          if (row['id'] is String) row['id']! as String,
      };
      final rawSessions = (snapshot['readingSessions'] as List?) ?? const [];
      final booksWithNewSessions = <String>{};
      for (final raw in rawSessions.whereType<Map>()) {
        final wrapper = raw.cast<String, dynamic>();
        final sMap = (wrapper['session'] as Map?)?.cast<String, dynamic>();
        if (sMap == null) continue;
        final sessionId = sMap['id'] as String?;
        if (sessionId == null || existingSessionIds.contains(sessionId)) {
          continue;
        }
        final local = matchLocalBook(
          syncKey: wrapper['syncKey'] as String?,
          bookId: sMap['book_id'] as String?,
        );
        if (local == null) continue;

        final startedAtMs = (sMap['started_at'] as num?)?.toInt();
        final endedAtMs = (sMap['ended_at'] as num?)?.toInt();
        final sessionDate = sMap['session_date'] as String?;
        if (startedAtMs == null || endedAtMs == null || sessionDate == null) {
          continue;
        }

        await _db.rawDatabase.insert(
          'reading_sessions',
          {
            'id': sessionId,
            'book_id': local.id,
            'started_at': startedAtMs,
            'ended_at': endedAtMs,
            'duration_seconds': (sMap['duration_seconds'] as num?)?.toInt() ?? 0,
            'pages_read': (sMap['pages_read'] as num?)?.toInt() ?? 0,
            'words_read': (sMap['words_read'] as num?)?.toInt() ?? 0,
            'session_date': sessionDate,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        existingSessionIds.add(sessionId);
        booksWithNewSessions.add(local.id);
        sessionsMerged++;
      }

      // Ensure each book's total_reading_seconds is at least the sum of its synced sessions.
      for (final bookId in booksWithNewSessions) {
        final sumRows = await _db.rawDatabase.rawQuery(
          'SELECT COALESCE(SUM(duration_seconds), 0) AS total, MAX(ended_at) AS latest FROM reading_sessions WHERE book_id = ?',
          [bookId],
        );
        if (sumRows.isEmpty) continue;
        final sessionSum = (sumRows.first['total'] as num?)?.toInt() ?? 0;
        final latestEnd = (sumRows.first['latest'] as num?)?.toInt();
        final current = await _db.books.findById(bookId);
        if (current == null) continue;
        final needsSecs = sessionSum > current.totalReadingSeconds;
        final needsLastRead =
            latestEnd != null &&
            (current.lastReadAt == null ||
                latestEnd > current.lastReadAt!.millisecondsSinceEpoch);
        if (needsSecs || needsLastRead) {
          await _db.books.upsert(
            current.copyWith(
              totalReadingSeconds: needsSecs
                  ? sessionSum
                  : current.totalReadingSeconds,
              lastReadAt: needsLastRead
                  ? DateTime.fromMillisecondsSinceEpoch(latestEnd)
                  : current.lastReadAt,
            ),
          );
        }
      }

      if (snapshot['readingGoal'] is Map) {
        final existingGoal =
            await _db.settings.getJsonMap(ReadingGoalConfig.storageKey);
        if (existingGoal == null) {
          await _db.settings.setJsonMap(
            ReadingGoalConfig.storageKey,
            Map<String, dynamic>.from(snapshot['readingGoal'] as Map),
          );
        }
      }
    }

    if (syncAnnotations) {
      final rawBookmarks = (snapshot['bookmarks'] as List?) ?? const [];
      for (final raw in rawBookmarks.whereType<Map>()) {
        final wrapper = raw.cast<String, dynamic>();
        final bmMap = (wrapper['bookmark'] as Map?)?.cast<String, dynamic>();
        if (bmMap == null) continue;
        final local = matchLocalBook(
          syncKey: wrapper['syncKey'] as String?,
          fileHash: wrapper['fileHash'] as String?,
          fileName: wrapper['fileName'] as String?,
          bookId: bmMap['book_id'] as String?,
        );
        if (local == null) continue;

        final existingList =
            await _db.annotations.getBookmarksForBook(local.id);
        final remoteBm = Bookmark.fromMap({...bmMap, 'book_id': local.id});
        final alreadyExists = existingList.any((b) => b.id == remoteBm.id);
        if (!alreadyExists) {
          await _db.annotations.upsertBookmark(remoteBm);
          bookmarksMerged++;
        }
      }

      final rawHighlights = (snapshot['highlights'] as List?) ?? const [];
      for (final raw in rawHighlights.whereType<Map>()) {
        final wrapper = raw.cast<String, dynamic>();
        final hlMap = (wrapper['highlight'] as Map?)?.cast<String, dynamic>();
        if (hlMap == null) continue;
        final local = matchLocalBook(
          syncKey: wrapper['syncKey'] as String?,
          fileHash: wrapper['fileHash'] as String?,
          fileName: wrapper['fileName'] as String?,
          bookId: hlMap['book_id'] as String?,
        );
        if (local == null) continue;

        final existingList =
            await _db.annotations.getHighlightsForBook(local.id);
        final remoteHl = Highlight.fromMap({...hlMap, 'book_id': local.id});
        final existing =
            existingList.where((h) => h.id == remoteHl.id).firstOrNull;
        if (existing == null ||
            remoteHl.updatedAt.isAfter(existing.updatedAt)) {
          await _db.annotations.upsertHighlight(remoteHl);
          highlightsMerged++;
        }
      }
    }

    if (syncSettings && snapshot['settings'] is Map) {
      final settingsMap = (snapshot['settings'] as Map).cast<String, dynamic>();
      for (final entry in settingsMap.entries) {
        if (entry.key == CloudSyncConfig.storageKey) continue;
        final val = entry.value?.toString();
        if (val != null) {
          await _db.settings.setString(entry.key, val);
        }
      }
    }

    return SyncMergeReport(
      booksUpdated: booksUpdated,
      bookmarksMerged: bookmarksMerged,
      highlightsMerged: highlightsMerged,
      shelvesMerged: shelvesMerged,
      tagsMerged: tagsMerged,
      sessionsMerged: sessionsMerged,
      uploadedToRemote: false,
      timestamp: DateTime.now(),
    );
  }

  static String _bookSyncKey(Book book) {
    if (book.fileHash != null && book.fileHash!.isNotEmpty) {
      return 'sha256:${book.fileHash}';
    }
    return 'name:${book.fileName.toLowerCase()}';
  }

  // --- WebDAV implementation ---

  Map<String, String> _webDavHeaders(CloudSyncConfig config) {
    final headers = <String, String>{
      'User-Agent': 'LunarLeafReader/1.0 (WebDAV)',
    };
    if (config.username.trim().isNotEmpty) {
      final token = base64Encode(
        utf8.encode('${config.username.trim()}:${config.passwordOrToken}'),
      );
      headers['Authorization'] = 'Basic $token';
    }
    return headers;
  }

  Uri _buildWebDavUri(CloudSyncConfig config, String relativePath) {
    var base = config.endpointUrl.trim();
    if (!base.endsWith('/')) base = '$base/';
    final rootFolder = config.remoteFolderPath
        .trim()
        .replaceAll(RegExp(r'^/+|/+$'), '');
    final sub = relativePath.trim().replaceAll(RegExp(r'^/+'), '');
    final segments = <String>[
      if (rootFolder.isNotEmpty) ...rootFolder.split('/'),
      if (sub.isNotEmpty) ...sub.split('/'),
    ].where((s) => s.isNotEmpty).map(Uri.encodeComponent).join('/');
    return Uri.parse('$base$segments');
  }

  Future<List<RemoteCloudFile>> _listWebDav(
    CloudSyncConfig config, {
    String subPath = '',
  }) async {
    final uri = _buildWebDavUri(config, subPath);
    final req = http.Request('PROPFIND', uri);
    req.headers.addAll({
      ..._webDavHeaders(config),
      'Depth': '1',
      'Content-Type': 'application/xml; charset=utf-8',
    });
    req.body =
        '<?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:"><d:prop><d:displayname/><d:resourcetype/><d:getcontentlength/><d:getlastmodified/></d:prop></d:propfind>';

    final streamed =
        await _client.send(req).timeout(const Duration(seconds: 25));
    final bodyBytes = await streamed.stream.toBytes();
    if (streamed.statusCode == 401 || streamed.statusCode == 403) {
      throw const HttpException('WebDAV authentication failed (401/403).');
    }
    if (streamed.statusCode == 404) {
      return const [];
    }
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw HttpException('WebDAV PROPFIND failed (HTTP ${streamed.statusCode}).');
    }

    return parseWebDavPropfindXml(
      utf8.decode(bodyBytes, allowMalformed: true),
      requestPath: uri.path,
    );
  }

  /// Pure WebDAV `PROPFIND` XML parser (namespace-agnostic).
  static List<RemoteCloudFile> parseWebDavPropfindXml(
    String xmlText, {
    required String requestPath,
  }) {
    final doc = XmlDocument.parse(xmlText);
    final normalizedReqPath =
        Uri.decodeFull(requestPath).replaceAll(RegExp(r'/+$'), '');
    final files = <RemoteCloudFile>[];

    for (final respEl in doc.descendants
        .whereType<XmlElement>()
        .where((e) => e.localName.toLowerCase() == 'response')) {
      final hrefEl = respEl.children
          .whereType<XmlElement>()
          .where((e) => e.localName.toLowerCase() == 'href')
          .firstOrNull;
      if (hrefEl == null) continue;
      final rawHref = hrefEl.innerText.trim();
      final decodedHref = Uri.decodeFull(
        Uri.tryParse(rawHref)?.path ?? rawHref,
      ).replaceAll(RegExp(r'/+$'), '');

      // Skip the directory itself
      if (decodedHref == normalizedReqPath || decodedHref.isEmpty) continue;

      final isCollection = respEl.descendants
          .whereType<XmlElement>()
          .any((e) => e.localName.toLowerCase() == 'collection');

      final displayName = respEl.descendants
          .whereType<XmlElement>()
          .where((e) => e.localName.toLowerCase() == 'displayname')
          .firstOrNull
          ?.innerText
          .trim();

      final sizeText = respEl.descendants
          .whereType<XmlElement>()
          .where((e) => e.localName.toLowerCase() == 'getcontentlength')
          .firstOrNull
          ?.innerText
          .trim();

      final name = (displayName != null && displayName.isNotEmpty)
          ? displayName
          : p.basename(decodedHref);
      if (name.isEmpty || name == syncSnapshotFileName) continue;
      if (!isCollection && !BookImportService.isSupportedFilePath(name)) {
        continue;
      }

      files.add(
        RemoteCloudFile(
          name: name,
          path: decodedHref,
          isDirectory: isCollection,
          sizeBytes: int.tryParse(sizeText ?? '') ?? 0,
        ),
      );
    }

    files.sort((a, b) {
      if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return files;
  }

  Future<void> _ensureWebDavFolder(CloudSyncConfig config) async {
    final uri = _buildWebDavUri(config, '');
    try {
      final req = http.Request('MKCOL', uri);
      req.headers.addAll(_webDavHeaders(config));
      await _client.send(req).timeout(const Duration(seconds: 15));
    } catch (_) {
      // Ignore if folder already exists (HTTP 405) or server doesn't need MKCOL.
    }
  }

  // --- Google Drive REST API v3 implementation ---

  Future<List<RemoteCloudFile>> _listGoogleDrive(
    CloudSyncConfig config, {
    String subPath = '',
  }) async {
    final token = config.passwordOrToken.trim();
    if (token.isEmpty) {
      throw const HttpException('Google Drive OAuth access token is required.');
    }
    final query = subPath.isEmpty
        ? "trashed = false and (mimeType = 'application/vnd.google-apps.folder' or name contains '.epub' or name contains '.pdf' or name contains '.txt' or name contains '.cbz' or name contains '.fb2' or name contains '.mobi')"
        : "'$subPath' in parents and trashed = false";
    final uri = Uri.https('www.googleapis.com', '/drive/v3/files', {
      'q': query,
      'fields': 'files(id,name,mimeType,size,modifiedTime)',
      'pageSize': '100',
    });
    final resp = await _client.get(
      uri,
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 25));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw HttpException(
        'Google Drive returned HTTP ${resp.statusCode}. Check OAuth token.',
      );
    }
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final rawFiles = (decoded['files'] as List?) ?? const [];
    final out = <RemoteCloudFile>[];
    for (final raw in rawFiles.whereType<Map>()) {
      final f = raw.cast<String, dynamic>();
      final name = (f['name'] as String?) ?? '';
      final id = (f['id'] as String?) ?? '';
      final mime = (f['mimeType'] as String?) ?? '';
      final isDir = mime == 'application/vnd.google-apps.folder';
      if (!isDir && !BookImportService.isSupportedFilePath(name)) continue;
      out.add(
        RemoteCloudFile(
          name: name,
          path: id,
          downloadId: id,
          isDirectory: isDir,
          sizeBytes: int.tryParse('${f['size'] ?? 0}') ?? 0,
          modifiedAt: DateTime.tryParse('${f['modifiedTime'] ?? ''}'),
        ),
      );
    }
    return out;
  }

  // --- Dropbox API v2 implementation ---

  Future<List<RemoteCloudFile>> _listDropbox(
    CloudSyncConfig config, {
    String subPath = '',
  }) async {
    final token = config.passwordOrToken.trim();
    if (token.isEmpty) {
      throw const HttpException('Dropbox access token is required.');
    }
    final folder = _joinCloudPath(config.remoteFolderPath, subPath);
    final resp = await _client
        .post(
          Uri.parse('https://api.dropboxapi.com/2/files/list_folder'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'path': folder == '/' ? '' : folder}),
        )
        .timeout(const Duration(seconds: 25));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw HttpException(
        'Dropbox returned HTTP ${resp.statusCode}. Check access token & folder path.',
      );
    }

    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final entries = (decoded['entries'] as List?) ?? const [];
    final out = <RemoteCloudFile>[];
    for (final raw in entries.whereType<Map>()) {
      final e = raw.cast<String, dynamic>();
      final tag = e['.tag'] as String?;
      final name = (e['name'] as String?) ?? '';
      final pathDisplay = (e['path_display'] as String?) ?? '';
      final isDir = tag == 'folder';
      if (!isDir && !BookImportService.isSupportedFilePath(name)) continue;
      out.add(
        RemoteCloudFile(
          name: name,
          path: pathDisplay,
          downloadId: pathDisplay,
          isDirectory: isDir,
          sizeBytes: (e['size'] as num?)?.toInt() ?? 0,
          modifiedAt: DateTime.tryParse('${e['server_modified'] ?? ''}'),
        ),
      );
    }
    return out;
  }

  // --- Local Folder (Joplin-style File System / Syncthing) implementation ---

  Future<List<RemoteCloudFile>> _listLocalFolder(
    CloudSyncConfig config, {
    String subPath = '',
  }) async {
    final rootPath = config.remoteFolderPath.trim();
    if (rootPath.isEmpty) return const [];
    final targetDir =
        Directory(subPath.isEmpty ? rootPath : p.join(rootPath, subPath));
    if (!await targetDir.exists()) return const [];

    final out = <RemoteCloudFile>[];
    await for (final entity in targetDir.list(followLinks: false)) {
      final name = p.basename(entity.path);
      if (name.startsWith('.') || name == syncSnapshotFileName) continue;
      if (entity is Directory) {
        out.add(
          RemoteCloudFile(
            name: name,
            path: p.relative(entity.path, from: rootPath),
            isDirectory: true,
          ),
        );
      } else if (entity is File && BookImportService.isSupportedFilePath(name)) {
        final stat = await entity.stat();
        out.add(
          RemoteCloudFile(
            name: name,
            path: entity.path,
            downloadId: entity.path,
            isDirectory: false,
            sizeBytes: stat.size,
            modifiedAt: stat.modified,
          ),
        );
      }
    }
    out.sort((a, b) {
      if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return out;
  }

  // --- Snapshot read/write & file download dispatch ---

  Future<List<int>?> _readSyncSnapshotBytes(CloudSyncConfig config) async {
    switch (config.provider) {
      case CloudProviderType.webdav:
        final uri = _buildWebDavUri(config, syncSnapshotFileName);
        final resp = await _client
            .get(uri, headers: _webDavHeaders(config))
            .timeout(const Duration(seconds: 20));
        if (resp.statusCode == 404) return null;
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          throw HttpException('WebDAV GET failed (HTTP ${resp.statusCode}).');
        }
        return resp.bodyBytes;

      case CloudProviderType.googleDrive:
        final token = config.passwordOrToken.trim();
        final listUri = Uri.https('www.googleapis.com', '/drive/v3/files', {
          'q': "name = '$syncSnapshotFileName' and trashed = false",
          'fields': 'files(id)',
          'orderBy': 'modifiedTime desc',
        });
        final listResp = await _client
            .get(listUri, headers: {'Authorization': 'Bearer $token'})
            .timeout(const Duration(seconds: 20));
        if (listResp.statusCode == 401) {
          throw const HttpException('Google Drive GET failed (HTTP 401).');
        }
        if (listResp.statusCode < 200 || listResp.statusCode >= 300) return null;
        final files =
            ((jsonDecode(listResp.body) as Map)['files'] as List?) ?? const [];
        if (files.isEmpty) return null;
        final fileId = (files.first as Map)['id'] as String;
        final dlResp = await _client.get(
          Uri.https('www.googleapis.com', '/drive/v3/files/$fileId', {
            'alt': 'media',
          }),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 25));
        if (dlResp.statusCode == 401) {
          throw const HttpException('Google Drive download failed (HTTP 401).');
        }
        return dlResp.statusCode >= 200 && dlResp.statusCode < 300
            ? dlResp.bodyBytes
            : null;

      case CloudProviderType.dropbox:
        final token = config.passwordOrToken.trim();
        final remotePath =
            _joinCloudPath(config.remoteFolderPath, syncSnapshotFileName);
        final resp = await _client.post(
          Uri.parse('https://content.dropboxapi.com/2/files/download'),
          headers: {
            'Authorization': 'Bearer $token',
            'Dropbox-API-Arg': jsonEncode({'path': remotePath}),
          },
        ).timeout(const Duration(seconds: 25));
        if (resp.statusCode == 401) {
          throw const HttpException('Dropbox download failed (HTTP 401).');
        }
        return resp.statusCode >= 200 && resp.statusCode < 300
            ? resp.bodyBytes
            : null;

      case CloudProviderType.localFolder:
        final f =
            File(p.join(config.remoteFolderPath.trim(), syncSnapshotFileName));
        if (!await f.exists()) return null;
        return f.readAsBytes();
    }
  }

  Future<void> _writeSyncSnapshotBytes(
    CloudSyncConfig config,
    List<int> bytes,
  ) async {
    switch (config.provider) {
      case CloudProviderType.webdav:
        await _ensureWebDavFolder(config);
        final uri = _buildWebDavUri(config, syncSnapshotFileName);
        final resp = await _client
            .put(
              uri,
              headers: {
                ..._webDavHeaders(config),
                'Content-Type': 'application/json; charset=utf-8',
              },
              body: bytes,
            )
            .timeout(const Duration(seconds: 25));
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          throw HttpException('WebDAV PUT failed (HTTP ${resp.statusCode}).');
        }

      case CloudProviderType.googleDrive:
        final token = config.passwordOrToken.trim();
        final listUri = Uri.https('www.googleapis.com', '/drive/v3/files', {
          'q': "name = '$syncSnapshotFileName' and trashed = false",
          'fields': 'files(id)',
          'orderBy': 'modifiedTime desc',
        });
        final listResp = await _client
            .get(listUri, headers: {'Authorization': 'Bearer $token'})
            .timeout(const Duration(seconds: 20));
        if (listResp.statusCode == 401) {
          throw const HttpException('Google Drive list failed (HTTP 401).');
        }
        final files = listResp.statusCode >= 200 && listResp.statusCode < 300
            ? (((jsonDecode(listResp.body) as Map)['files'] as List?) ?? const [])
            : const [];
        if (files.isNotEmpty) {
          final fileId = (files.first as Map)['id'] as String;
          final patchResp = await _client
              .patch(
                Uri.https('www.googleapis.com', '/upload/drive/v3/files/$fileId', {
                  'uploadType': 'media',
                }),
                headers: {
                  'Authorization': 'Bearer $token',
                  'Content-Type': 'application/json',
                },
                body: bytes,
              )
              .timeout(const Duration(seconds: 25));
          if (patchResp.statusCode < 200 || patchResp.statusCode >= 300) {
            throw HttpException(
              'Google Drive update failed (HTTP ${patchResp.statusCode}).',
            );
          }
        } else {
          // Simple multipart upload creating lunarleaf_sync_v1.json in Drive root
          const boundary = 'lunarleaf_sync_boundary';
          final meta = jsonEncode({
            'name': syncSnapshotFileName,
            'mimeType': 'application/json',
          });
          final bodyStr = '--$boundary\r\n'
              'Content-Type: application/json; charset=UTF-8\r\n\r\n'
              '$meta\r\n'
              '--$boundary\r\n'
              'Content-Type: application/json\r\n\r\n'
              '${utf8.decode(bytes)}\r\n'
              '--$boundary--';
          final postResp = await _client
              .post(
                Uri.https('www.googleapis.com', '/upload/drive/v3/files', {
                  'uploadType': 'multipart',
                }),
                headers: {
                  'Authorization': 'Bearer $token',
                  'Content-Type': 'multipart/related; boundary=$boundary',
                },
                body: bodyStr,
              )
              .timeout(const Duration(seconds: 25));
          if (postResp.statusCode < 200 || postResp.statusCode >= 300) {
            throw HttpException(
              'Google Drive upload failed (HTTP ${postResp.statusCode}).',
            );
          }
        }

      case CloudProviderType.dropbox:
        final token = config.passwordOrToken.trim();
        final remotePath =
            _joinCloudPath(config.remoteFolderPath, syncSnapshotFileName);
        final resp = await _client
            .post(
              Uri.parse('https://content.dropboxapi.com/2/files/upload'),
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/octet-stream',
                'Dropbox-API-Arg': jsonEncode({
                  'path': remotePath,
                  'mode': 'overwrite',
                  'mute': true,
                }),
              },
              body: bytes,
            )
            .timeout(const Duration(seconds: 25));
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          throw HttpException('Dropbox upload failed (HTTP ${resp.statusCode}).');
        }

      case CloudProviderType.localFolder:
        final dir = Directory(config.remoteFolderPath.trim());
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        final f = File(p.join(dir.path, syncSnapshotFileName));
        await f.writeAsBytes(bytes, flush: true);
    }
  }

  Future<List<int>> _downloadFileBytes(
    CloudSyncConfig config,
    RemoteCloudFile file,
  ) async {
    switch (config.provider) {
      case CloudProviderType.webdav:
        final baseUri = Uri.parse(config.endpointUrl.trim());
        final targetUri = baseUri.resolve(file.path);
        final resp = await _client
            .get(targetUri, headers: _webDavHeaders(config))
            .timeout(const Duration(seconds: 45));
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          throw HttpException('WebDAV download failed (HTTP ${resp.statusCode}).');
        }
        return resp.bodyBytes;

      case CloudProviderType.googleDrive:
        final token = config.passwordOrToken.trim();
        final resp = await _client.get(
          Uri.https(
            'www.googleapis.com',
            '/drive/v3/files/${file.downloadId ?? file.path}',
            {'alt': 'media'},
          ),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 45));
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          throw HttpException(
            'Google Drive download failed (HTTP ${resp.statusCode}).',
          );
        }
        return resp.bodyBytes;

      case CloudProviderType.dropbox:
        final token = config.passwordOrToken.trim();
        final resp = await _client.post(
          Uri.parse('https://content.dropboxapi.com/2/files/download'),
          headers: {
            'Authorization': 'Bearer $token',
            'Dropbox-API-Arg': jsonEncode({'path': file.downloadId ?? file.path}),
          },
        ).timeout(const Duration(seconds: 45));
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          throw HttpException(
            'Dropbox download failed (HTTP ${resp.statusCode}).',
          );
        }
        return resp.bodyBytes;

      case CloudProviderType.localFolder:
        return File(file.downloadId ?? file.path).readAsBytes();
    }
  }

  static String _joinCloudPath(String root, String sub) {
    final cleanRoot = root.trim().replaceAll(RegExp(r'/+$'), '');
    final cleanSub = sub.trim().replaceAll(RegExp(r'^/+'), '');
    if (cleanRoot.isEmpty && cleanSub.isEmpty) return '/';
    if (cleanRoot.isEmpty) return '/$cleanSub';
    if (cleanSub.isEmpty) {
      return cleanRoot.startsWith('/') ? cleanRoot : '/$cleanRoot';
    }
    final prefixedRoot = cleanRoot.startsWith('/') ? cleanRoot : '/$cleanRoot';
    return '$prefixedRoot/$cleanSub';
  }

  void dispose() {
    if (_ownsOAuthService) {
      _oauthService.dispose();
    }
    _client.close();
  }
}
