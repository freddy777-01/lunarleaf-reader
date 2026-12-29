import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/database/database.dart';
import '../../../core/services/storage_permission_service.dart';
import '../../library/data/book_import_service.dart';
import '../../library/presentation/library_controller.dart';
import '../../reader/presentation/reader_launcher.dart';

/// Built-in local file explorer ("My Files") with pinned book folders,
/// directory navigation, single-file import, and one-tap folder scanning.
class MyFilesScreen extends StatefulWidget {
  const MyFilesScreen({
    super.key,
    required this.libraryController,
    this.initialDirectory,
  });

  final LibraryController libraryController;
  final Directory? initialDirectory;

  @override
  State<MyFilesScreen> createState() => _MyFilesScreenState();
}

class _MyFilesScreenState extends State<MyFilesScreen> {
  static const String _pinnedFoldersKey = 'my_files_pinned_folders';

  Directory? _currentDir;
  List<Directory> _subDirs = const [];
  List<File> _bookFiles = const [];
  List<String> _pinnedFolders = const [];
  Set<String> _importedPaths = const {};
  bool _loading = true;
  bool _importing = false;
  bool _hasAllFilesAccess = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initExplorer());
  }

  Future<void> _initExplorer() async {
    _hasAllFilesAccess = await StoragePermissionService.hasAllFilesAccess();
    await _loadPinnedFolders();
    Directory? start = widget.initialDirectory;
    if (start == null) {
      if (_pinnedFolders.isNotEmpty) {
        final candidate = Directory(_pinnedFolders.first);
        if (await candidate.exists()) start = candidate;
      }
      start ??= await _resolveDefaultDirectory();
    }
    if (!mounted) return;
    if (start != null) {
      await _openDirectory(start);
    } else {
      setState(() {
        _loading = false;
        _errorMessage = 'Pick or pin a local folder to browse your e-books.';
      });
    }
  }

  Future<Directory?> _resolveDefaultDirectory() async {
    try {
      if (Platform.isAndroid) {
        const downloads = '/storage/emulated/0/Download';
        final dlDir = Directory(downloads);
        if (await dlDir.exists()) return dlDir;
        final ext = await getExternalStorageDirectory();
        if (ext != null) return ext;
      }
      return await getApplicationDocumentsDirectory();
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadPinnedFolders() async {
    final db = AppDatabaseScope.maybeOf(context);
    if (db == null) return;
    final raw = await db.settings.getString(_pinnedFoldersKey);
    if (raw == null || raw.isEmpty) return;
    final decoded = jsonDecode(raw);
    if (decoded is List) {
      _pinnedFolders = decoded.whereType<String>().toList();
    }
  }

  Future<void> _savePinnedFolders() async {
    final db = AppDatabaseScope.maybeOf(context);
    if (db == null) return;
    await db.settings.setString(_pinnedFoldersKey, jsonEncode(_pinnedFolders));
  }

  Future<void> _openDirectory(Directory dir) async {
    setState(() {
      _loading = true;
      _errorMessage = null;
      _currentDir = dir;
    });

    try {
      final dirs = <Directory>[];
      final files = <File>[];
      for (final entity in dir.listSync(followLinks: false)) {
        final name = p.basename(entity.path);
        if (name.startsWith('.')) continue;
        if (entity is Directory) {
          dirs.add(entity);
        } else if (entity is File &&
            BookImportService.isSupportedFilePath(entity.path)) {
          files.add(entity);
        }
      }
      dirs.sort(
        (a, b) =>
            p.basename(a.path).toLowerCase().compareTo(p.basename(b.path).toLowerCase()),
      );
      files.sort(
        (a, b) =>
            p.basename(a.path).toLowerCase().compareTo(p.basename(b.path).toLowerCase()),
      );

      final db = AppDatabaseScope.maybeOf(context);
      final existingBooks = db == null ? const [] : await db.books.query();
      final existingPaths = <String>{
        for (final book in existingBooks) book.filePath,
      };

      if (!mounted) return;
      setState(() {
        _subDirs = dirs;
        _bookFiles = files;
        _importedPaths = existingPaths;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _subDirs = const [];
        _bookFiles = const [];
        _loading = false;
        _errorMessage =
            'Cannot read this folder directly (${e.runtimeType}). Use "Pin Folder" or "Import Files" below.';
      });
    }
  }

  Future<BookImportService?> _createImporter() async {
    final db = AppDatabaseScope.maybeOf(context);
    if (db == null) return null;
    return BookImportService(
      database: db,
      coversDirectoryProvider: () async {
        final docs = await getApplicationDocumentsDirectory();
        return Directory(p.join(docs.path, 'covers'));
      },
    );
  }

  Future<void> _importSingleFile(File file) async {
    final importer = await _createImporter();
    if (importer == null) return;

    setState(() => _importing = true);
    final res = await importer.importFile(file.path);
    await widget.libraryController.refresh();
    if (!mounted) return;
    setState(() {
      _importing = false;
      if (res.book != null) {
        _importedPaths = {..._importedPaths, file.path};
      }
    });

    final msg = res.isSuccess
        ? 'Added "${res.book!.title}" to Shelf'
        : (res.wasDuplicate
            ? 'Already in Shelf'
            : 'Import failed: ${res.error}');
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _grantStorageAccess() async {
    final granted = await StoragePermissionService.requestAllFilesAccess();
    if (!mounted) return;
    setState(() => _hasAllFilesAccess = granted);
    if (granted && _currentDir != null) {
      await _openDirectory(_currentDir!);
    }
  }

  Future<void> _scanCurrentFolder() async {
    final dir = _currentDir;
    final importer = await _createImporter();
    if (dir == null || importer == null || !mounted) return;

    final granted = await StoragePermissionService.ensureFolderScanAccess(context);
    if (!mounted) return;
    setState(() => _hasAllFilesAccess = granted);
    if (!granted) return;

    setState(() => _importing = true);
    try {
      final batch = await importer.scanDirectory(dir, recursive: true);
      await widget.libraryController.refresh();
      if (!mounted) return;
      await _openDirectory(dir);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            batch.totalProcessed == 0
                ? 'No supported e-books found in this folder.'
                : 'Scanned folder: ${batch.imported.length} imported, '
                    '${batch.duplicatePaths.length} already in shelf'
                    '${batch.failedPaths.isNotEmpty ? ', ${batch.failedPaths.length} failed' : ''}.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Folder scan failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _pickAndPinFolder() async {
    final granted = await StoragePermissionService.ensureFolderScanAccess(context);
    if (!mounted) return;
    setState(() => _hasAllFilesAccess = granted);
    if (!granted) return;

    final selected = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Choose Book Folder',
    );
    if (selected == null) return;
    if (!_pinnedFolders.contains(selected)) {
      _pinnedFolders = [..._pinnedFolders, selected];
      await _savePinnedFolders();
    }
    if (!mounted) return;
    await _openDirectory(Directory(selected));
  }

  Future<void> _togglePinCurrentFolder() async {
    final path = _currentDir?.path;
    if (path == null) return;
    if (_pinnedFolders.contains(path)) {
      _pinnedFolders = _pinnedFolders.where((f) => f != path).toList();
    } else {
      _pinnedFolders = [..._pinnedFolders, path];
    }
    setState(() {});
    await _savePinnedFolders();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dirPath = _currentDir?.path;
    final isPinned = dirPath != null && _pinnedFolders.contains(dirPath);

    return Column(
      children: [
        if (_importing) const LinearProgressIndicator(minHeight: 3),

        if (Platform.isAndroid && !_hasAllFilesAccess)
          Material(
            color: theme.colorScheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
              child: Row(
                children: [
                  Icon(
                    Icons.folder_off_outlined,
                    size: 20,
                    color: theme.colorScheme.onSecondaryContainer,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Android hides e-book files until "All files access" is enabled.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSecondaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _grantStorageAccess,
                    child: const Text('Allow'),
                  ),
                ],
              ),
            ),
          ),

        // Pinned folder bookmarks bar
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            children: [
              ActionChip(
                key: const ValueKey('pin_folder_action_chip'),
                avatar: const Icon(Icons.create_new_folder_outlined, size: 16),
                label: const Text('Open Folder'),
                onPressed: _pickAndPinFolder,
              ),
              const SizedBox(width: 8),
              for (final folder in _pinnedFolders)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: InputChip(
                    avatar: const Icon(Icons.bookmark_rounded, size: 15),
                    label: Text(p.basename(folder).isEmpty ? folder : p.basename(folder)),
                    selected: dirPath == folder,
                    onPressed: () => _openDirectory(Directory(folder)),
                    onDeleted: () async {
                      _pinnedFolders =
                          _pinnedFolders.where((f) => f != folder).toList();
                      setState(() {});
                      await _savePinnedFolders();
                    },
                  ),
                ),
            ],
          ),
        ),

        // Current directory breadcrumb & actions
        if (_currentDir != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 12, 6),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Parent folder',
                  onPressed: () {
                    final parent = _currentDir!.parent;
                    if (parent.path != _currentDir!.path) {
                      _openDirectory(parent);
                    }
                  },
                  icon: const Icon(Icons.arrow_upward_rounded, size: 20),
                ),
                Expanded(
                  child: Text(
                    dirPath!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: isPinned ? 'Unpin folder' : 'Pin folder',
                  onPressed: _togglePinCurrentFolder,
                  icon: Icon(
                    isPinned ? Icons.bookmark : Icons.bookmark_border,
                    size: 20,
                    color: isPinned ? theme.colorScheme.primary : null,
                  ),
                ),
                FilledButton.tonalIcon(
                  key: const ValueKey('scan_current_folder_button'),
                  onPressed: _importing ? null : _scanCurrentFolder,
                  icon: const Icon(Icons.library_add_outlined, size: 16),
                  label: const Text('Scan'),
                ),
              ],
            ),
          ),

        const Divider(height: 1),

        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _errorMessage != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.folder_off_outlined,
                              size: 48,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _errorMessage!,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: _pickAndPinFolder,
                              icon: const Icon(Icons.folder_open),
                              label: const Text('Choose Accessible Folder'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : (_subDirs.isEmpty && _bookFiles.isEmpty)
                      ? Center(
                          child: Text(
                            'No subfolders or supported e-books in this directory.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        )
                      : ListView(
                          padding: const EdgeInsets.only(bottom: 24),
                          children: [
                            for (final sub in _subDirs)
                              ListTile(
                                leading: Icon(
                                  Icons.folder_rounded,
                                  color: theme.colorScheme.primary,
                                ),
                                title: Text(p.basename(sub.path)),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => _openDirectory(sub),
                              ),
                            for (final file in _bookFiles)
                              _BookFileRow(
                                file: file,
                                imported: _importedPaths.contains(file.path),
                                onOpen: () => _openFile(file),
                                onImport: () => _importSingleFile(file),
                              ),
                          ],
                        ),
        ),
      ],
    );
  }

  Future<void> _openFile(File file) async {
    final db = AppDatabaseScope.maybeOf(context);
    if (db != null) {
      final existing = await db.books.findByFilePath(file.path);
      if (existing != null) {
        if (!mounted) return;
        await ReaderLauncher.openBook(context, existing);
        await widget.libraryController.refresh();
        return;
      }
    }

    if (!mounted) return;
    await ReaderLauncher.openQuickReadFile(context, file.path);
    if (!mounted) return;
    await widget.libraryController.refresh();
    final dir = _currentDir;
    if (dir != null) {
      await _openDirectory(dir);
    }
  }
}

class _BookFileRow extends StatelessWidget {
  const _BookFileRow({
    required this.file,
    required this.imported,
    required this.onOpen,
    required this.onImport,
  });

  final File file;
  final bool imported;
  final VoidCallback onOpen;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final format = BookImportService.detectFormat(file.path);
    final sizeBytes = file.existsSync() ? file.lengthSync() : 0;

    return ListTile(
      onTap: onOpen,
      leading: Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: theme.colorScheme.primaryContainer.withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          format.name.toUpperCase(),
          style: theme.textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.w800,
            color: theme.colorScheme.onPrimaryContainer,
          ),
        ),
      ),
      title: Text(
        p.basename(file.path),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        imported
            ? '${_formatSize(sizeBytes)} · Tap to read'
            : '${_formatSize(sizeBytes)} · Tap for Quick Read',
      ),
      trailing: imported
          ? Chip(
              avatar: Icon(
                Icons.check_circle,
                size: 16,
                color: theme.colorScheme.primary,
              ),
              label: const Text('In Shelf'),
              visualDensity: VisualDensity.compact,
            )
          : FilledButton.tonal(
              onPressed: onImport,
              child: const Text('Import'),
            ),
    );
  }

  static String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
