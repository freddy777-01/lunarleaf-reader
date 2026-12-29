import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/database/database.dart';
import '../../library/data/book_import_service.dart';
import '../../library/presentation/library_controller.dart';
import '../../sync/presentation/cloud_sync_panel.dart';
import '../../sync/presentation/wifi_transfer_panel.dart';
import '../models/opds_models.dart';
import '../services/opds_service.dart';

enum _NetLibrarySection { opds, cloud, wifi }

/// Complete Phase 9 Net Library screen combining:
/// 1. **OPDS 1.2 / 2.0 Catalogs** (preloaded + custom feeds with Basic Auth, search, direct download)
/// 2. **Cloud & Sync** (WebDAV, Google Drive, Dropbox, Local Folder Sync + Backup/Restore)
/// 3. **Wi-Fi Transfer** (local HTTP upload server for wireless desktop transfers)
class NetLibraryScreen extends StatefulWidget {
  const NetLibraryScreen({
    super.key,
    required this.libraryController,
    this.opdsServiceOverride,
  });

  final LibraryController libraryController;
  final OpdsService? opdsServiceOverride;

  @override
  State<NetLibraryScreen> createState() => _NetLibraryScreenState();
}

class _NetLibraryScreenState extends State<NetLibraryScreen> {
  _NetLibrarySection _section = _NetLibrarySection.opds;
  List<OpdsCatalogConfig> _customCatalogs = const [];
  OpdsService? _opdsService;
  bool _ownsOpdsService = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_opdsService == null) {
      if (widget.opdsServiceOverride != null) {
        _opdsService = widget.opdsServiceOverride;
        _ownsOpdsService = false;
      } else {
        _opdsService = OpdsService();
        _ownsOpdsService = true;
      }
      _loadCustomCatalogs();
    }
  }

  Future<void> _loadCustomCatalogs() async {
    final db = AppDatabaseScope.maybeOf(context);
    final raw =
        await db?.settings.getString(OpdsCatalogConfig.customCatalogsStorageKey);
    if (!mounted || raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        setState(() {
          _customCatalogs = decoded
              .whereType<Map>()
              .map(
                (m) => OpdsCatalogConfig.fromJson(
                  m.map((k, v) => MapEntry(k.toString(), v)),
                ),
              )
              .toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _persistCustomCatalogs(List<OpdsCatalogConfig> list) async {
    setState(() => _customCatalogs = list);
    final db = AppDatabaseScope.maybeOf(context);
    await db?.settings.setString(
      OpdsCatalogConfig.customCatalogsStorageKey,
      jsonEncode(list.map((c) => c.toJson()).toList()),
    );
  }

  Future<void> _showAddOrEditCatalogDialog({
    OpdsCatalogConfig? existing,
  }) async {
    final saved = await showDialog<OpdsCatalogConfig>(
      context: context,
      builder: (_) => _OpdsCatalogDialog(existing: existing),
    );

    if (saved == null) return;
    final updated = List<OpdsCatalogConfig>.from(_customCatalogs);
    final idx = updated.indexWhere((c) => c.id == saved.id);
    if (idx >= 0) {
      updated[idx] = saved;
    } else {
      updated.add(saved);
    }
    await _persistCustomCatalogs(updated);
  }

  Future<void> _deleteCustomCatalog(OpdsCatalogConfig catalog) async {
    final updated = _customCatalogs.where((c) => c.id != catalog.id).toList();
    await _persistCustomCatalogs(updated);
  }

  void _openCatalog(OpdsCatalogConfig catalog) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => OpdsCatalogBrowserScreen(
          catalog: catalog,
          opdsService: _opdsService!,
          libraryController: widget.libraryController,
        ),
      ),
    );
  }

  @override
  void dispose() {
    if (_ownsOpdsService) {
      _opdsService?.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<_NetLibrarySection>(
              segments: const [
                ButtonSegment(
                  value: _NetLibrarySection.opds,
                  icon: Icon(Icons.public_rounded, size: 17),
                  label: Text('OPDS'),
                ),
                ButtonSegment(
                  value: _NetLibrarySection.cloud,
                  icon: Icon(Icons.cloud_sync_outlined, size: 17),
                  label: Text('Cloud Sync'),
                ),
                ButtonSegment(
                  value: _NetLibrarySection.wifi,
                  icon: Icon(Icons.wifi_rounded, size: 17),
                  label: Text('Wi-Fi'),
                ),
              ],
              selected: {_section},
              onSelectionChanged: (set) => setState(() => _section = set.first),
            ),
          ),
        ),
        Expanded(
          child: switch (_section) {
            _NetLibrarySection.opds => _buildOpdsCatalogsList(theme),
            _NetLibrarySection.cloud => CloudSyncPanel(
                libraryController: widget.libraryController,
              ),
            _NetLibrarySection.wifi => WifiTransferPanel(
                libraryController: widget.libraryController,
              ),
          },
        ),
      ],
    );
  }

  Widget _buildOpdsCatalogsList(ThemeData theme) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 36),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Public OPDS Libraries',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            FilledButton.tonalIcon(
              key: const ValueKey('add_custom_opds_button'),
              onPressed: () => _showAddOrEditCatalogDialog(),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add Feed'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (final cat in OpdsCatalogConfig.builtInCatalogs)
          _CatalogCard(
            key: ValueKey('opds_catalog_${cat.id}'),
            catalog: cat,
            onTap: () => _openCatalog(cat),
          ),
        if (_customCatalogs.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text(
            'My Custom OPDS Feeds (${_customCatalogs.length})',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          for (final cat in _customCatalogs)
            _CatalogCard(
              key: ValueKey('opds_catalog_${cat.id}'),
              catalog: cat,
              onTap: () => _openCatalog(cat),
              onEdit: () => _showAddOrEditCatalogDialog(existing: cat),
              onDelete: () => _deleteCustomCatalog(cat),
            ),
        ],
      ],
    );
  }
}

class _CatalogCard extends StatelessWidget {
  const _CatalogCard({
    super.key,
    required this.catalog,
    required this.onTap,
    this.onEdit,
    this.onDelete,
  });

  final OpdsCatalogConfig catalog;
  final VoidCallback onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: CircleAvatar(
          backgroundColor: theme.colorScheme.primaryContainer,
          foregroundColor: theme.colorScheme.onPrimaryContainer,
          child: Icon(
            catalog.hasCredentials ? Icons.lock_outline : Icons.rss_feed_rounded,
            size: 20,
          ),
        ),
        title: Text(
          catalog.name,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        subtitle: Text(
          catalog.description.isNotEmpty ? catalog.description : catalog.url,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: catalog.isBuiltIn
            ? const Icon(Icons.chevron_right_rounded)
            : PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'edit') onEdit?.call();
                  if (v == 'delete') onDelete?.call();
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
        onTap: onTap,
      ),
    );
  }
}

/// Interactive OPDS 1.2 / 2.0 catalog browser with nested navigation,
/// OpenSearch, pagination, and 1-tap direct download + library import.
class OpdsCatalogBrowserScreen extends StatefulWidget {
  const OpdsCatalogBrowserScreen({
    super.key,
    required this.catalog,
    required this.opdsService,
    required this.libraryController,
  });

  final OpdsCatalogConfig catalog;
  final OpdsService opdsService;
  final LibraryController libraryController;

  @override
  State<OpdsCatalogBrowserScreen> createState() =>
      _OpdsCatalogBrowserScreenState();
}

class _OpdsCatalogBrowserScreenState extends State<OpdsCatalogBrowserScreen> {
  final List<OpdsFeed> _feedStack = [];
  final TextEditingController _searchCtrl = TextEditingController();
  bool _loading = true;
  bool _loadingMore = false;
  bool _showSearch = false;
  String? _error;
  final Map<String, double?> _downloadProgress = {};

  OpdsFeed? get _currentFeed => _feedStack.isEmpty ? null : _feedStack.last;

  @override
  void initState() {
    super.initState();
    _loadFeed(widget.catalog.url, pushToStack: true);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadFeed(String url, {required bool pushToStack}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final feed = await widget.opdsService.fetchFeed(
        url,
        username: widget.catalog.username,
        password: widget.catalog.password,
      );
      if (!mounted) return;
      setState(() {
        if (pushToStack) {
          _feedStack.add(feed);
        } else if (_feedStack.isNotEmpty) {
          _feedStack[_feedStack.length - 1] = feed;
        } else {
          _feedStack.add(feed);
        }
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

  Future<void> _loadNextPage() async {
    final current = _currentFeed;
    final nextUrl = current?.nextPageUrl;
    if (current == null || nextUrl == null || _loadingMore) return;

    setState(() => _loadingMore = true);
    try {
      final nextFeed = await widget.opdsService.fetchFeed(
        nextUrl,
        username: widget.catalog.username,
        password: widget.catalog.password,
      );
      if (!mounted) return;
      setState(() {
        _feedStack[_feedStack.length - 1] = OpdsFeed(
          title: current.title,
          subtitle: current.subtitle,
          url: current.url,
          entries: [...current.entries, ...nextFeed.entries],
          nextPageUrl: nextFeed.nextPageUrl,
          prevPageUrl: current.prevPageUrl,
          searchTemplateUrl:
              current.searchTemplateUrl ?? nextFeed.searchTemplateUrl,
          openSearchDescriptorUrl: current.openSearchDescriptorUrl ??
              nextFeed.openSearchDescriptorUrl,
          isOpds2: current.isOpds2,
        );
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load more items: $e')),
      );
    }
  }

  Future<void> _submitSearch(String query) async {
    final current = _currentFeed;
    if (current == null || query.trim().isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final searchUrl = await widget.opdsService.resolveSearchUrl(
      current,
      query,
      username: widget.catalog.username,
      password: widget.catalog.password,
    );
    if (!mounted) return;
    if (searchUrl == null) {
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This catalog feed does not advertise search support.'),
        ),
      );
      return;
    }
    await _loadFeed(searchUrl, pushToStack: true);
  }

  Future<void> _downloadEntry(
    OpdsEntry entry,
    OpdsAcquisitionLink link,
  ) async {
    final db = AppDatabaseScope.maybeOf(context);
    if (db == null) return;
    setState(() => _downloadProgress[entry.id] = 0.0);
    try {
      final docs = await getApplicationDocumentsDirectory();
      final downloadDir = Directory(p.join(docs.path, 'books', 'opds'));
      final importService = BookImportService(
        database: db,
        coversDirectoryProvider: () async =>
            Directory(p.join(docs.path, 'covers')),
      );
      final res = await widget.opdsService.downloadAndImportBook(
        entry: entry,
        link: link,
        downloadDir: downloadDir,
        importService: importService,
        username: widget.catalog.username,
        password: widget.catalog.password,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _downloadProgress[entry.id] =
                total != null && total > 0 ? received / total : null;
          });
        },
      );
      await widget.libraryController.refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.wasDuplicate
                ? '"${entry.title}" is already in your Shelf.'
                : 'Downloaded & added "${res.book?.title ?? entry.title}" to Shelf!',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Download failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _downloadProgress.remove(entry.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final feed = _currentFeed;
    final theme = Theme.of(context);

    return PopScope(
      canPop: _feedStack.length <= 1,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _feedStack.length > 1) {
          setState(() => _feedStack.removeLast());
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: _showSearch
              ? TextField(
                  controller: _searchCtrl,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    hintText: 'Search catalog…',
                    border: InputBorder.none,
                  ),
                  onSubmitted: _submitSearch,
                )
              : Text(feed?.title ?? widget.catalog.name),
          actions: [
            if (feed?.supportsSearch ?? false)
              IconButton(
                tooltip: _showSearch ? 'Close search' : 'Search catalog',
                onPressed: () {
                  setState(() {
                    _showSearch = !_showSearch;
                    if (!_showSearch) _searchCtrl.clear();
                  });
                },
                icon: Icon(
                  _showSearch ? Icons.close_rounded : Icons.search_rounded,
                ),
              ),
            IconButton(
              tooltip: 'Refresh',
              onPressed: () => _loadFeed(
                feed?.url ?? widget.catalog.url,
                pushToStack: false,
              ),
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
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.cloud_off_rounded, size: 44),
                          const SizedBox(height: 12),
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 14),
                          FilledButton(
                            onPressed: () => _loadFeed(
                              feed?.url ?? widget.catalog.url,
                              pushToStack: false,
                            ),
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  )
                : feed == null || feed.entries.isEmpty
                    ? const Center(
                        child: Text('No books or categories in this feed.'),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
                        itemCount:
                            feed.entries.length + (feed.nextPageUrl != null ? 1 : 0),
                        itemBuilder: (context, idx) {
                          if (idx >= feed.entries.length) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              child: Center(
                                child: OutlinedButton.icon(
                                  onPressed:
                                      _loadingMore ? null : _loadNextPage,
                                  icon: _loadingMore
                                      ? const SizedBox(
                                          width: 14,
                                          height: 14,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.expand_more_rounded),
                                  label: const Text('Load More'),
                                ),
                              ),
                            );
                          }

                          final entry = feed.entries[idx];
                          if (entry.isNavigation) {
                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                leading: const Icon(Icons.folder_outlined),
                                title: Text(
                                  entry.title,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: entry.summary.isNotEmpty
                                    ? Text(
                                        entry.summary,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      )
                                    : null,
                                trailing:
                                    const Icon(Icons.chevron_right_rounded),
                                onTap: () => _loadFeed(
                                  entry.navigationUrl!,
                                  pushToStack: true,
                                ),
                              ),
                            );
                          }

                          final preferred = entry.preferredDownload;
                          final isDownloading =
                              _downloadProgress.containsKey(entry.id);
                          final progressVal = _downloadProgress[entry.id];

                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(6),
                                    child: Container(
                                      width: 56,
                                      height: 82,
                                      color: theme
                                          .colorScheme.surfaceContainerHighest,
                                      child: entry.displayImageUrl != null
                                          ? Image.network(
                                              entry.displayImageUrl!,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, _, _) =>
                                                  const Icon(
                                                Icons.menu_book_outlined,
                                              ),
                                            )
                                          : const Icon(
                                              Icons.menu_book_outlined,
                                            ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          entry.title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.titleSmall
                                              ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        if (entry.author.isNotEmpty) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            entry.author,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                              color: theme
                                                  .colorScheme.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                        if (entry.summary.isNotEmpty) ...[
                                          const SizedBox(height: 6),
                                          Text(
                                            entry.summary,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodySmall,
                                          ),
                                        ],
                                        if (preferred != null) ...[
                                          const SizedBox(height: 8),
                                          if (isDownloading)
                                            LinearProgressIndicator(
                                              value: progressVal,
                                            )
                                          else
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 6,
                                              children: [
                                                for (final link in entry
                                                    .acquisitionLinks
                                                    .take(3))
                                                  FilledButton.tonalIcon(
                                                    style: FilledButton
                                                        .styleFrom(
                                                      visualDensity:
                                                          VisualDensity.compact,
                                                    ),
                                                    onPressed: () =>
                                                        _downloadEntry(
                                                      entry,
                                                      link,
                                                    ),
                                                    icon: const Icon(
                                                      Icons.download_rounded,
                                                      size: 16,
                                                    ),
                                                    label:
                                                        Text(link.formatLabel),
                                                  ),
                                              ],
                                            ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
      ),
    );
  }
}

class _OpdsCatalogDialog extends StatefulWidget {
  const _OpdsCatalogDialog({this.existing});

  final OpdsCatalogConfig? existing;

  @override
  State<_OpdsCatalogDialog> createState() => _OpdsCatalogDialogState();
}

class _OpdsCatalogDialogState extends State<_OpdsCatalogDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _urlCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _userCtrl;
  late final TextEditingController _passCtrl;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _urlCtrl = TextEditingController(text: e?.url ?? '');
    _descCtrl = TextEditingController(text: e?.description ?? '');
    _userCtrl = TextEditingController(text: e?.username ?? '');
    _passCtrl = TextEditingController(text: e?.password ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    _descCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    return AlertDialog(
      title: Text(
        existing == null ? 'Add Custom OPDS Catalog' : 'Edit OPDS Catalog',
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey('opds_name_field'),
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Catalog Name',
                hintText: 'e.g., My Calibre-Web Server',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('opds_url_field'),
              controller: _urlCtrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'OPDS Feed URL (1.2 Atom or 2.0 JSON)',
                hintText: 'https://example.org/opds',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _descCtrl,
              decoration: const InputDecoration(
                labelText: 'Description (optional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _userCtrl,
              decoration: const InputDecoration(
                labelText: 'Username (optional Basic Auth)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _passCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Password (optional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('opds_save_catalog_button'),
          onPressed: () {
            final url = _urlCtrl.text.trim();
            if (url.isEmpty) return;
            final name = _nameCtrl.text.trim().isEmpty
                ? (Uri.tryParse(url)?.host ?? 'Custom OPDS')
                : _nameCtrl.text.trim();
            Navigator.of(context).pop(
              OpdsCatalogConfig(
                id: existing?.id ??
                    'opds_custom_${DateTime.now().microsecondsSinceEpoch}',
                name: name,
                url: url,
                description: _descCtrl.text.trim(),
                username: _userCtrl.text.trim().isEmpty
                    ? null
                    : _userCtrl.text.trim(),
                password: _passCtrl.text.isEmpty ? null : _passCtrl.text,
                isBuiltIn: false,
              ),
            );
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
