import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/database/database.dart';
import '../../library/data/book_import_service.dart';
import '../../library/presentation/library_controller.dart';
import '../models/sync_models.dart';
import '../services/cloud_oauth_service.dart';
import '../services/cloud_sync_service.dart';
import 'backup_restore_sheet.dart';

/// Joplin-inspired multi-target Cloud Storage & Cross-Device Position Sync UI
/// supporting WebDAV/Nextcloud, one-tap Google Drive Sign-In, one-tap Dropbox
/// PKCE Sign-In, and Local Folder (Syncthing) sync.
class CloudSyncPanel extends StatefulWidget {
  const CloudSyncPanel({
    super.key,
    required this.libraryController,
    this.syncServiceOverride,
    this.oauthServiceOverride,
  });

  final LibraryController libraryController;
  final CloudSyncService? syncServiceOverride;
  final CloudOAuthService? oauthServiceOverride;

  @override
  State<CloudSyncPanel> createState() => _CloudSyncPanelState();
}

class _CloudSyncPanelState extends State<CloudSyncPanel> {
  CloudSyncConfig _config = const CloudSyncConfig();
  late final TextEditingController _endpointCtrl;
  late final TextEditingController _usernameCtrl;
  late final TextEditingController _webDavPasswordCtrl;
  late final TextEditingController _folderCtrl;

  CloudSyncService? _service;
  CloudOAuthService? _oauthService;
  bool _ownsService = false;
  bool _ownsOAuthService = false;
  bool _loadingConfig = true;
  bool _syncing = false;
  bool _authenticating = false;
  bool _obscurePassword = true;
  String? _statusMessage;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _endpointCtrl = TextEditingController();
    _usernameCtrl = TextEditingController();
    _webDavPasswordCtrl = TextEditingController();
    _folderCtrl = TextEditingController(text: '/LunarLeaf');
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_service == null) {
      final db = AppDatabaseScope.maybeOf(context);
      if (widget.oauthServiceOverride != null) {
        _oauthService = widget.oauthServiceOverride;
        _ownsOAuthService = false;
      } else {
        _oauthService = CloudOAuthService();
        _ownsOAuthService = true;
      }

      if (widget.syncServiceOverride != null) {
        _service = widget.syncServiceOverride;
        _ownsService = false;
      } else if (db != null) {
        _service = CloudSyncService(
          database: db,
          oauthService: _oauthService,
          onConfigRefreshed: (updated) async {
            if (mounted) {
              setState(() => _config = updated);
            }
          },
        );
        _ownsService = true;
      }
      _loadConfig();
    }
  }

  Future<void> _loadConfig() async {
    final db = AppDatabaseScope.maybeOf(context);
    final saved = await db?.settings.getJsonMap(CloudSyncConfig.storageKey);
    if (!mounted) return;
    if (saved != null) {
      _config = CloudSyncConfig.fromJson(saved);
    }
    _endpointCtrl.text = _config.endpointUrl;
    _usernameCtrl.text = _config.username;
    if (_config.provider == CloudProviderType.webdav) {
      _webDavPasswordCtrl.text = _config.passwordOrToken;
    }
    _folderCtrl.text = _config.remoteFolderPath;
    setState(() => _loadingConfig = false);
  }

  CloudSyncConfig _collectFormConfig() {
    final isWebDav = _config.provider == CloudProviderType.webdav;
    return _config.copyWith(
      endpointUrl: _endpointCtrl.text.trim(),
      username: _usernameCtrl.text.trim(),
      passwordOrToken:
          isWebDav ? _webDavPasswordCtrl.text.trim() : _config.passwordOrToken,
      remoteFolderPath: _folderCtrl.text.trim().isEmpty
          ? '/LunarLeaf'
          : _folderCtrl.text.trim(),
    );
  }

  Future<void> _saveConfig([CloudSyncConfig? override]) async {
    final next = override ?? _collectFormConfig();
    setState(() => _config = next);
    final db = AppDatabaseScope.maybeOf(context);
    await db?.settings.setJsonMap(CloudSyncConfig.storageKey, next.toJson());
  }

  Future<void> _connectOAuthAccount(CloudProviderType provider) async {
    final oauth = _oauthService;
    if (oauth == null) return;
    setState(() {
      _authenticating = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      final result = provider == CloudProviderType.googleDrive
          ? await oauth.signInWithGoogle()
          : await oauth.signInWithDropbox();

      final updated = _collectFormConfig().copyWith(
        provider: provider,
        passwordOrToken: result.accessToken,
        refreshToken: result.refreshToken,
        tokenExpiresAt: result.expiresAt,
        accountName: result.accountName,
        accountEmail: result.accountEmail,
      );
      await _saveConfig(updated);
      if (!mounted) return;
      setState(() {
        _authenticating = false;
        _statusMessage =
            'Connected to ${provider.label} as ${updated.displayAccountLabel}';
      });
    } on CloudOAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _authenticating = false;
        if (!e.isUserCanceled) {
          _errorMessage = e.message;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _authenticating = false;
        _errorMessage = 'Sign-in failed: $e';
      });
    }
  }

  Future<void> _disconnectOAuthAccount() async {
    final oauth = _oauthService;
    final provider = _config.provider;
    setState(() {
      _authenticating = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      await oauth?.signOut(
        provider,
        currentAccessToken: _config.passwordOrToken,
      );
    } finally {
      final cleared = _config.clearOAuthSession();
      await _saveConfig(cleared);
      if (mounted) {
        setState(() {
          _authenticating = false;
          _statusMessage = 'Disconnected from ${provider.label}.';
        });
      }
    }
  }

  Future<void> _syncNow() async {
    final service = _service;
    if (service == null) return;
    final current = _collectFormConfig();
    if (!current.isConfigured) {
      setState(() {
        _errorMessage = current.isOAuthProvider
            ? 'Tap ${current.provider == CloudProviderType.googleDrive ? '"Sign in with Google"' : '"Connect Dropbox"'} first to link your account.'
            : 'Please enter your connection details before syncing.';
      });
      return;
    }

    setState(() {
      _syncing = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      await _saveConfig(current);
      final report = await service.syncNow(current);
      final updatedCfg = _config.copyWith(
        lastSyncedAt: report.timestamp,
        lastSyncSummary: report.summary,
      );
      await _saveConfig(updatedCfg);
      await widget.libraryController.refresh();
      if (!mounted) return;
      setState(() {
        _statusMessage = report.summary;
        _syncing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Sync failed: $e';
        _syncing = false;
      });
    }
  }

  Future<void> _pickLocalSyncFolder() async {
    final selected = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Select Sync Folder (e.g., Syncthing)',
    );
    if (selected != null && mounted) {
      _folderCtrl.text = selected;
      await _saveConfig();
    }
  }

  Future<void> _openCloudBrowser() async {
    final service = _service;
    if (service == null) return;
    final current = _collectFormConfig();
    if (!current.isConfigured) {
      setState(() {
        _errorMessage = current.isOAuthProvider
            ? 'Connect your ${current.provider.label} account first to browse books.'
            : 'Configure your cloud target first to browse books.';
      });
      return;
    }
    await _saveConfig(current);
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _CloudFilesBrowserScreen(
          config: current,
          syncService: service,
          libraryController: widget.libraryController,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _endpointCtrl.dispose();
    _usernameCtrl.dispose();
    _webDavPasswordCtrl.dispose();
    _folderCtrl.dispose();
    if (_ownsService) {
      _service?.dispose();
    }
    if (_ownsOAuthService) {
      _oauthService?.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_loadingConfig) {
      return const Center(child: CircularProgressIndicator());
    }

    final provider = _config.provider;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
      children: [
        // Provider picker (Joplin-style multi-target)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sync Target',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Sync reading progress, bookmarks, and highlights across devices with any provider.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final pType in CloudProviderType.values)
                      ChoiceChip(
                        key: ValueKey('sync_provider_${pType.id}'),
                        label: Text(pType.label),
                        selected: provider == pType,
                        onSelected: (_) {
                          if (provider == pType) return;
                          setState(() {
                            final switchingOAuth =
                                _config.isOAuthProvider ||
                                    pType == CloudProviderType.googleDrive ||
                                    pType == CloudProviderType.dropbox;
                            _config = (switchingOAuth
                                    ? _config.clearOAuthSession()
                                    : _config)
                                .copyWith(provider: pType);
                            _errorMessage = null;
                            _statusMessage = null;
                          });
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 16),

                if (provider == CloudProviderType.webdav) ...[
                  TextField(
                    key: const ValueKey('sync_webdav_url_field'),
                    controller: _endpointCtrl,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'WebDAV Server URL',
                      hintText:
                          'https://cloud.example.com/remote.php/dav/files/user/',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _usernameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Username',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _webDavPasswordCtrl,
                    obscureText: _obscurePassword,
                    decoration: InputDecoration(
                      labelText: 'Password / App Password',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ] else if (provider == CloudProviderType.googleDrive ||
                    provider == CloudProviderType.dropbox) ...[
                  _buildOAuthAccountCard(theme, provider),
                  const SizedBox(height: 12),
                ],

                if (provider != CloudProviderType.googleDrive) ...[
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('sync_folder_field'),
                          controller: _folderCtrl,
                          decoration: InputDecoration(
                            labelText: provider == CloudProviderType.localFolder
                                ? 'Local Sync Folder Path'
                                : 'Remote Sync Folder',
                            hintText: provider == CloudProviderType.localFolder
                                ? '/storage/emulated/0/Sync/LunarLeaf'
                                : '/LunarLeaf',
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                      if (provider == CloudProviderType.localFolder) ...[
                        const SizedBox(width: 8),
                        IconButton.filledTonal(
                          tooltip: 'Choose folder',
                          onPressed: _pickLocalSyncFolder,
                          icon: const Icon(Icons.folder_open_rounded),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                ],

                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Sync reading progress, shelves & stats',
                  ),
                  value: _config.syncProgress,
                  onChanged: (v) => _saveConfig(
                    _collectFormConfig().copyWith(syncProgress: v),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Sync bookmarks & highlights'),
                  value: _config.syncAnnotations,
                  onChanged: (v) => _saveConfig(
                    _collectFormConfig().copyWith(syncAnnotations: v),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Sync reader settings & preferences'),
                  value: _config.syncSettings,
                  onChanged: (v) => _saveConfig(
                    _collectFormConfig().copyWith(syncSettings: v),
                  ),
                ),

                if (_errorMessage != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _errorMessage!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
                if (_statusMessage != null ||
                    _config.lastSyncSummary != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer
                          .withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _statusMessage ??
                          'Last sync: ${_config.lastSyncSummary}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        key: const ValueKey('cloud_sync_now_button'),
                        onPressed:
                            (_syncing || _authenticating) ? null : _syncNow,
                        icon: _syncing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.sync_rounded, size: 18),
                        label: Text(_syncing ? 'Syncing…' : 'Sync Now'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      key: const ValueKey('cloud_browse_books_button'),
                      onPressed: (_syncing || _authenticating)
                          ? null
                          : _openCloudBrowser,
                      icon: const Icon(Icons.cloud_download_outlined, size: 18),
                      label: const Text('Browse Books'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 14),

        // Quick jump to Complete Backup & Restore Archive
        Card(
          child: ListTile(
            key: const ValueKey('open_backup_restore_tile'),
            leading: const Icon(Icons.archive_outlined),
            title: const Text('Complete Backup & Restore Archive'),
            subtitle: const Text(
              'Export or restore books metadata, highlights, bookmarks, stats, themes, and covers (.llbackup)',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => BackupRestoreSheet.show(
              context,
              libraryController: widget.libraryController,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildOAuthAccountCard(ThemeData theme, CloudProviderType provider) {
    final isGoogle = provider == CloudProviderType.googleDrive;
    final connected = _config.hasConnectedOAuthAccount;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: connected
              ? const Color(0xFF16A34A).withValues(alpha: 0.45)
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: connected
                    ? const Color(0xFF16A34A).withValues(alpha: 0.14)
                    : theme.colorScheme.primaryContainer,
                child: Icon(
                  connected
                      ? Icons.verified_user_rounded
                      : (isGoogle
                          ? Icons.add_to_drive_rounded
                          : Icons.cloud_outlined),
                  size: 20,
                  color: connected
                      ? const Color(0xFF16A34A)
                      : theme.colorScheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      connected
                          ? '${provider.label} Connected'
                          : 'Connect ${provider.label}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      connected
                          ? _config.displayAccountLabel
                          : (isGoogle
                              ? 'Sign in once with your Google account. Access refreshes automatically.'
                              : 'Sign in once with Dropbox. Your session refreshes automatically in the background.'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (connected)
            Row(
              children: [
                OutlinedButton.icon(
                  key: const ValueKey('oauth_signout_button'),
                  onPressed: _authenticating ? null : _disconnectOAuthAccount,
                  icon: const Icon(Icons.logout_rounded, size: 17),
                  label: Text(isGoogle ? 'Sign Out' : 'Disconnect'),
                ),
                const SizedBox(width: 10),
                TextButton.icon(
                  onPressed: _authenticating
                      ? null
                      : () => _connectOAuthAccount(provider),
                  icon: const Icon(Icons.switch_account_outlined, size: 17),
                  label: const Text('Switch Account'),
                ),
              ],
            )
          else
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                key: ValueKey(
                  isGoogle
                      ? 'oauth_google_signin_button'
                      : 'oauth_dropbox_signin_button',
                ),
                onPressed: _authenticating
                    ? null
                    : () => _connectOAuthAccount(provider),
                icon: _authenticating
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        isGoogle ? Icons.login_rounded : Icons.cloud_done_outlined,
                        size: 18,
                      ),
                label: Text(
                  _authenticating
                      ? 'Connecting…'
                      : (isGoogle ? 'Sign in with Google' : 'Connect Dropbox'),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Standalone screen wrapper for launching Cloud Sync from Settings.
class CloudSyncScreen extends StatelessWidget {
  const CloudSyncScreen({
    super.key,
    required this.libraryController,
  });

  final LibraryController libraryController;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Cloud Storage & Sync')),
      body: CloudSyncPanel(libraryController: libraryController),
    );
  }
}

class _CloudFilesBrowserScreen extends StatefulWidget {
  const _CloudFilesBrowserScreen({
    required this.config,
    required this.syncService,
    required this.libraryController,
  });

  final CloudSyncConfig config;
  final CloudSyncService syncService;
  final LibraryController libraryController;

  @override
  State<_CloudFilesBrowserScreen> createState() =>
      _CloudFilesBrowserScreenState();
}

class _CloudFilesBrowserScreenState extends State<_CloudFilesBrowserScreen> {
  final List<String> _pathStack = [''];
  List<RemoteCloudFile> _files = const [];
  bool _loading = true;
  String? _error;
  final Set<String> _downloadingPaths = {};

  @override
  void initState() {
    super.initState();
    _loadCurrentFolder();
  }

  Future<void> _loadCurrentFolder() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await widget.syncService.listRemoteFiles(
        widget.config,
        subPath: _pathStack.last,
      );
      if (!mounted) return;
      setState(() {
        _files = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _downloadBook(RemoteCloudFile file) async {
    final db = AppDatabaseScope.maybeOf(context);
    if (db == null) return;
    setState(() => _downloadingPaths.add(file.path));
    try {
      final docs = await getApplicationDocumentsDirectory();
      final downloadDir = Directory(p.join(docs.path, 'books', 'cloud'));
      final importService = BookImportService(
        database: db,
        coversDirectoryProvider: () async =>
            Directory(p.join(docs.path, 'covers')),
      );
      final res = await widget.syncService.downloadAndImportRemoteBook(
        config: widget.config,
        file: file,
        downloadDir: downloadDir,
        importService: importService,
      );
      await widget.libraryController.refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.wasDuplicate
                ? '"${file.name}" is already in your shelf.'
                : 'Imported "${res.book?.title ?? file.name}" to Shelf!',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Download failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _downloadingPaths.remove(file.path));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.config.provider.label),
        actions: [
          if (_pathStack.length > 1)
            IconButton(
              tooltip: 'Parent folder',
              onPressed: () {
                _pathStack.removeLast();
                _loadCurrentFolder();
              },
              icon: const Icon(Icons.arrow_upward_rounded),
            ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loadCurrentFolder,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_error!, textAlign: TextAlign.center),
                  ),
                )
              : _files.isEmpty
                  ? const Center(
                      child:
                          Text('No folders or supported e-books found here.'),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: _files.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (context, idx) {
                        final item = _files[idx];
                        final busy = _downloadingPaths.contains(item.path);
                        return Card(
                          margin: EdgeInsets.zero,
                          child: ListTile(
                            leading: Icon(
                              item.isDirectory
                                  ? Icons.folder_outlined
                                  : Icons.menu_book_outlined,
                            ),
                            title: Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: item.isDirectory
                                ? const Text('Folder')
                                : Text(
                                    '${(item.sizeBytes / 1024).toStringAsFixed(0)} KB',
                                  ),
                            trailing: item.isDirectory
                                ? const Icon(Icons.chevron_right_rounded)
                                : busy
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : FilledButton.tonal(
                                        onPressed: () => _downloadBook(item),
                                        child: const Text('Download'),
                                      ),
                            onTap: item.isDirectory
                                ? () {
                                    _pathStack.add(
                                      widget.config.provider ==
                                              CloudProviderType.googleDrive
                                          ? item.path
                                          : item.name,
                                    );
                                    _loadCurrentFolder();
                                  }
                                : null,
                          ),
                        );
                      },
                    ),
    );
  }
}
