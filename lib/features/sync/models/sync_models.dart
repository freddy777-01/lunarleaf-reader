/// Joplin-inspired multi-target cloud & local-first sync providers.
enum CloudProviderType {
  webdav(
    'webdav',
    'WebDAV / Nextcloud',
    'Nextcloud, Synology, OwnCloud, or any WebDAV server',
  ),
  googleDrive(
    'google_drive',
    'Google Drive',
    'Sync progress & browse e-books stored in Google Drive',
  ),
  dropbox(
    'dropbox',
    'Dropbox',
    'Sync reading progress & browse e-books in Dropbox',
  ),
  localFolder(
    'local_folder',
    'Local Folder (Syncthing)',
    'Sync to any local or Syncthing-shared folder on device',
  );

  const CloudProviderType(this.id, this.label, this.subtitle);
  final String id;
  final String label;
  final String subtitle;

  static CloudProviderType fromId(String? id) =>
      CloudProviderType.values.firstWhere(
        (p) => p.id == id,
        orElse: () => CloudProviderType.webdav,
      );
}

/// Persisted configuration for a cloud / WebDAV / local-folder sync target.
class CloudSyncConfig {
  const CloudSyncConfig({
    this.provider = CloudProviderType.webdav,
    this.endpointUrl = '',
    this.username = '',
    this.passwordOrToken = '',
    this.refreshToken = '',
    this.tokenExpiresAt,
    this.accountName = '',
    this.accountEmail = '',
    this.remoteFolderPath = '/LunarLeaf',
    this.autoSyncEnabled = false,
    this.syncProgress = true,
    this.syncAnnotations = true,
    this.syncSettings = false,
    this.lastSyncedAt,
    this.lastSyncSummary,
  });

  static const String storageKey = 'cloud_sync_config_v1';

  final CloudProviderType provider;
  final String endpointUrl;
  final String username;
  final String passwordOrToken;
  final String refreshToken;
  final DateTime? tokenExpiresAt;
  final String accountName;
  final String accountEmail;
  final String remoteFolderPath;
  final bool autoSyncEnabled;
  final bool syncProgress;
  final bool syncAnnotations;
  final bool syncSettings;
  final DateTime? lastSyncedAt;
  final String? lastSyncSummary;

  bool get isOAuthProvider =>
      provider == CloudProviderType.googleDrive ||
      provider == CloudProviderType.dropbox;

  bool get hasConnectedOAuthAccount =>
      isOAuthProvider &&
      (passwordOrToken.trim().isNotEmpty ||
          refreshToken.trim().isNotEmpty ||
          accountEmail.trim().isNotEmpty);

  bool get isTokenExpiredOrExpiringSoon {
    final exp = tokenExpiresAt;
    if (exp == null) return false;
    return DateTime.now().isAfter(exp.subtract(const Duration(minutes: 4)));
  }

  String get displayAccountLabel {
    if (accountName.trim().isNotEmpty && accountEmail.trim().isNotEmpty) {
      return '${accountName.trim()} (${accountEmail.trim()})';
    }
    if (accountEmail.trim().isNotEmpty) return accountEmail.trim();
    if (accountName.trim().isNotEmpty) return accountName.trim();
    return hasConnectedOAuthAccount ? 'Connected account' : 'Not connected';
  }

  bool get isConfigured => switch (provider) {
        CloudProviderType.webdav => endpointUrl.trim().isNotEmpty,
        CloudProviderType.googleDrive => hasConnectedOAuthAccount,
        CloudProviderType.dropbox => hasConnectedOAuthAccount,
        CloudProviderType.localFolder => remoteFolderPath.trim().isNotEmpty,
      };

  CloudSyncConfig copyWith({
    CloudProviderType? provider,
    String? endpointUrl,
    String? username,
    String? passwordOrToken,
    String? refreshToken,
    DateTime? tokenExpiresAt,
    bool clearTokenExpiresAt = false,
    String? accountName,
    String? accountEmail,
    String? remoteFolderPath,
    bool? autoSyncEnabled,
    bool? syncProgress,
    bool? syncAnnotations,
    bool? syncSettings,
    DateTime? lastSyncedAt,
    String? lastSyncSummary,
  }) {
    return CloudSyncConfig(
      provider: provider ?? this.provider,
      endpointUrl: endpointUrl ?? this.endpointUrl,
      username: username ?? this.username,
      passwordOrToken: passwordOrToken ?? this.passwordOrToken,
      refreshToken: refreshToken ?? this.refreshToken,
      tokenExpiresAt:
          clearTokenExpiresAt ? null : (tokenExpiresAt ?? this.tokenExpiresAt),
      accountName: accountName ?? this.accountName,
      accountEmail: accountEmail ?? this.accountEmail,
      remoteFolderPath: remoteFolderPath ?? this.remoteFolderPath,
      autoSyncEnabled: autoSyncEnabled ?? this.autoSyncEnabled,
      syncProgress: syncProgress ?? this.syncProgress,
      syncAnnotations: syncAnnotations ?? this.syncAnnotations,
      syncSettings: syncSettings ?? this.syncSettings,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      lastSyncSummary: lastSyncSummary ?? this.lastSyncSummary,
    );
  }

  CloudSyncConfig clearOAuthSession() => copyWith(
        passwordOrToken: '',
        refreshToken: '',
        clearTokenExpiresAt: true,
        accountName: '',
        accountEmail: '',
      );

  Map<String, dynamic> toJson() => {
        'provider': provider.id,
        'endpointUrl': endpointUrl,
        'username': username,
        'passwordOrToken': passwordOrToken,
        'refreshToken': refreshToken,
        'tokenExpiresAt': tokenExpiresAt?.millisecondsSinceEpoch,
        'accountName': accountName,
        'accountEmail': accountEmail,
        'remoteFolderPath': remoteFolderPath,
        'autoSyncEnabled': autoSyncEnabled,
        'syncProgress': syncProgress,
        'syncAnnotations': syncAnnotations,
        'syncSettings': syncSettings,
        'lastSyncedAt': lastSyncedAt?.millisecondsSinceEpoch,
        'lastSyncSummary': lastSyncSummary,
      };

  factory CloudSyncConfig.fromJson(Map<String, dynamic> json) {
    final ts = json['lastSyncedAt'] as int?;
    final expTs = json['tokenExpiresAt'] as int?;
    return CloudSyncConfig(
      provider: CloudProviderType.fromId(json['provider'] as String?),
      endpointUrl: (json['endpointUrl'] as String?) ?? '',
      username: (json['username'] as String?) ?? '',
      passwordOrToken: (json['passwordOrToken'] as String?) ?? '',
      refreshToken: (json['refreshToken'] as String?) ?? '',
      tokenExpiresAt:
          expTs != null ? DateTime.fromMillisecondsSinceEpoch(expTs) : null,
      accountName: (json['accountName'] as String?) ?? '',
      accountEmail: (json['accountEmail'] as String?) ?? '',
      remoteFolderPath: (json['remoteFolderPath'] as String?) ?? '/LunarLeaf',
      autoSyncEnabled: (json['autoSyncEnabled'] as bool?) ?? false,
      syncProgress: (json['syncProgress'] as bool?) ?? true,
      syncAnnotations: (json['syncAnnotations'] as bool?) ?? true,
      syncSettings: (json['syncSettings'] as bool?) ?? false,
      lastSyncedAt:
          ts != null ? DateTime.fromMillisecondsSinceEpoch(ts) : null,
      lastSyncSummary: json['lastSyncSummary'] as String?,
    );
  }
}

/// A remote file or folder entry discovered on WebDAV, Google Drive, Dropbox,
/// or a synced local folder.
class RemoteCloudFile {
  const RemoteCloudFile({
    required this.name,
    required this.path,
    required this.isDirectory,
    this.sizeBytes = 0,
    this.modifiedAt,
    this.downloadId,
  });

  final String name;
  final String path;
  final bool isDirectory;
  final int sizeBytes;
  final DateTime? modifiedAt;
  final String? downloadId;
}

/// Result summary from a cross-device position & annotation sync cycle.
class SyncMergeReport {
  const SyncMergeReport({
    required this.booksUpdated,
    required this.bookmarksMerged,
    required this.highlightsMerged,
    this.shelvesMerged = 0,
    this.tagsMerged = 0,
    this.sessionsMerged = 0,
    required this.uploadedToRemote,
    required this.timestamp,
    this.note,
  });

  final int booksUpdated;
  final int bookmarksMerged;
  final int highlightsMerged;
  final int shelvesMerged;
  final int tagsMerged;
  final int sessionsMerged;
  final bool uploadedToRemote;
  final DateTime timestamp;
  final String? note;

  String get summary {
    final parts = <String>[
      if (booksUpdated > 0) '$booksUpdated book progress updated',
      if (shelvesMerged > 0) '$shelvesMerged shelves synced',
      if (tagsMerged > 0) '$tagsMerged tags synced',
      if (sessionsMerged > 0) '$sessionsMerged reading sessions synced',
      if (bookmarksMerged > 0) '$bookmarksMerged bookmarks synced',
      if (highlightsMerged > 0) '$highlightsMerged highlights synced',
    ];
    if (parts.isEmpty) {
      return uploadedToRemote ? 'Up to date (snapshot uploaded)' : 'Up to date';
    }
    return parts.join(' · ');
  }
}

/// Restore strategy when importing a complete backup archive.
enum BackupRestoreMode {
  merge('merge', 'Merge with existing library'),
  replace('replace', 'Replace existing library');

  const BackupRestoreMode(this.id, this.label);
  final String id;
  final String label;
}

/// Summary returned after exporting or restoring a LunarLeaf backup archive.
class BackupArchiveReport {
  const BackupArchiveReport({
    required this.booksCount,
    required this.shelvesCount,
    required this.tagsCount,
    required this.bookmarksCount,
    required this.highlightsCount,
    required this.sessionsCount,
    required this.themesCount,
    required this.coversCount,
    this.archivePath,
    this.archiveSizeBytes = 0,
  });

  final int booksCount;
  final int shelvesCount;
  final int tagsCount;
  final int bookmarksCount;
  final int highlightsCount;
  final int sessionsCount;
  final int themesCount;
  final int coversCount;
  final String? archivePath;
  final int archiveSizeBytes;

  String get summary =>
      '$booksCount books · $bookmarksCount bookmarks · $highlightsCount highlights · $sessionsCount sessions';
}

/// Record of an e-book received through the local Wi-Fi Transfer HTTP server.
class WifiTransferredBook {
  const WifiTransferredBook({
    required this.fileName,
    required this.title,
    required this.sizeBytes,
    required this.receivedAt,
    required this.wasDuplicate,
  });

  final String fileName;
  final String title;
  final int sizeBytes;
  final DateTime receivedAt;
  final bool wasDuplicate;
}
