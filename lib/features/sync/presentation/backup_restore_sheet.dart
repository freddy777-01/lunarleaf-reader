import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/database/database.dart';
import '../../../core/theme/theme.dart';
import '../../library/presentation/library_controller.dart';
import '../models/sync_models.dart';
import '../services/backup_restore_service.dart';

/// Complete one-tap Backup & Restore Archive sheet for LunarLeaf Reader.
class BackupRestoreSheet extends StatefulWidget {
  const BackupRestoreSheet({
    super.key,
    this.libraryController,
  });

  final LibraryController? libraryController;

  static Future<void> show(
    BuildContext context, {
    LibraryController? libraryController,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => BackupRestoreSheet(libraryController: libraryController),
    );
  }

  @override
  State<BackupRestoreSheet> createState() => _BackupRestoreSheetState();
}

class _BackupRestoreSheetState extends State<BackupRestoreSheet> {
  BackupRestoreMode _restoreMode = BackupRestoreMode.merge;
  bool _busy = false;
  BackupArchiveReport? _lastReport;
  String? _lastActionTitle;
  String? _error;

  Future<BackupRestoreService?> _createService() async {
    final db = AppDatabaseScope.maybeOf(context);
    if (db == null) return null;
    return BackupRestoreService(
      database: db,
      coversDirectoryProvider: () async {
        final docs = await getApplicationDocumentsDirectory();
        return Directory(p.join(docs.path, 'covers'));
      },
    );
  }

  Future<void> _exportBackup() async {
    final service = await _createService();
    if (service == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final docs = await getApplicationDocumentsDirectory();
      final backupDir = Directory(p.join(docs.path, 'backups'));
      final report = await service.exportBackupArchive(
        outputDirectory: backupDir,
      );
      if (!mounted) return;
      setState(() {
        _lastReport = report;
        _lastActionTitle = 'Backup Archive Created';
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Backup failed: $e';
        _busy = false;
      });
    }
  }

  Future<void> _saveBackupToDevice() async {
    final path = _lastReport?.archivePath;
    if (path == null || !File(path).existsSync()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final bytes = await File(path).readAsBytes();
      final savedPath = await FilePicker.platform.saveFile(
        dialogTitle: 'Save LunarLeaf Backup Archive',
        fileName: p.basename(path),
        bytes: bytes,
      );
      if (!mounted) return;
      if (savedPath != null && savedPath.isNotEmpty) {
        // On desktop platforms saveFile returns a path without writing bytes.
        final out = File(savedPath);
        if (!await out.exists() || await out.length() == 0) {
          await out.writeAsBytes(bytes, flush: true);
        }
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Backup saved to ${p.basename(savedPath)}'),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not save backup file: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareLastBackup() async {
    final path = _lastReport?.archivePath;
    if (path == null || !File(path).existsSync()) return;
    await Share.shareXFiles(
      [XFile(path)],
      subject: 'LunarLeaf Reader Backup Archive',
    );
  }

  Future<void> _restoreBackup() async {
    final service = await _createService();
    if (service == null) return;
    // Use FileType.any because Android's Storage Access Framework doesn't map
    // custom `.llbackup` MIME types and greys them out under FileType.custom.
    // BackupRestoreService validates the archive's `manifest.json` signature.
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.any,
      withData: true,
    );
    final pickedFile = picked?.files.single;
    if (pickedFile == null || !mounted) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final BackupArchiveReport report;
      if (pickedFile.path != null && File(pickedFile.path!).existsSync()) {
        report = await service.restoreFromFile(
          pickedFile.path!,
          mode: _restoreMode,
        );
      } else if (pickedFile.bytes != null && pickedFile.bytes!.isNotEmpty) {
        report = await service.restoreFromBytes(
          pickedFile.bytes!,
          mode: _restoreMode,
          sourcePath: pickedFile.name,
        );
      } else {
        throw const FileSystemException('Could not read the selected file.');
      }
      await widget.libraryController?.refresh();
      if (mounted) {
        await ThemeControllerScope.of(context).load();
      }
      if (!mounted) return;
      setState(() {
        _lastReport = report;
        _lastActionTitle = 'Backup Restored Successfully';
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Restore failed: $e';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final report = _lastReport;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Backup & Restore Archive',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Exports your complete library metadata, reading progress, shelves, tags, bookmarks, highlights, reading stats, themes, covers, and settings into a single portable .llbackup archive.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),

            // Export button
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey('backup_export_button'),
                onPressed: _busy ? null : _exportBackup,
                icon: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.archive_outlined),
                label: const Text('Create Backup Archive (.llbackup)'),
              ),
            ),

            const SizedBox(height: 18),
            const Divider(height: 1),
            const SizedBox(height: 16),

            Text(
              'Restore Strategy',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            SegmentedButton<BackupRestoreMode>(
              segments: const [
                ButtonSegment(
                  value: BackupRestoreMode.merge,
                  label: Text('Merge'),
                  icon: Icon(Icons.merge_rounded, size: 17),
                ),
                ButtonSegment(
                  value: BackupRestoreMode.replace,
                  label: Text('Replace All'),
                  icon: Icon(Icons.restore_rounded, size: 17),
                ),
              ],
              selected: {_restoreMode},
              onSelectionChanged: (set) =>
                  setState(() => _restoreMode = set.first),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const ValueKey('backup_restore_button'),
                onPressed: _busy ? null : _restoreBackup,
                icon: const Icon(Icons.unarchive_outlined),
                label: const Text('Import & Restore Archive'),
              ),
            ),

            if (_error != null) ...[
              const SizedBox(height: 14),
              Text(
                _error!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],

            if (report != null) ...[
              const SizedBox(height: 16),
              Card(
                color: theme.colorScheme.surfaceContainerLow,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.check_circle_rounded,
                            size: 18,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _lastActionTitle ?? 'Completed',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        report.summary,
                        style: theme.textTheme.bodySmall,
                      ),
                      if (report.archivePath != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          '${p.basename(report.archivePath!)} (${(report.archiveSizeBytes / 1024).toStringAsFixed(1)} KB)',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (_lastActionTitle == 'Backup Archive Created') ...[
                          const SizedBox(height: 6),
                          Text(
                            'Save to Downloads or Share so your backup stays safe if you uninstall the app.',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              FilledButton.tonalIcon(
                                key: const ValueKey('backup_save_device_button'),
                                onPressed: _busy ? null : _saveBackupToDevice,
                                icon: const Icon(
                                  Icons.save_alt_rounded,
                                  size: 17,
                                ),
                                label: const Text('Save to Device'),
                              ),
                              OutlinedButton.icon(
                                key: const ValueKey('backup_share_button'),
                                onPressed: _busy ? null : _shareLastBackup,
                                icon: const Icon(
                                  Icons.share_rounded,
                                  size: 17,
                                ),
                                label: const Text('Share'),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
