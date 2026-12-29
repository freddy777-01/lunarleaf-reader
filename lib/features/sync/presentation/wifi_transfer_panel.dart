import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/database/database.dart';
import '../../library/presentation/library_controller.dart';
import '../services/wifi_transfer_service.dart';

/// Interactive local Wi-Fi Book Transfer panel (reusable inside Net Library
/// tab and Settings screen).
class WifiTransferPanel extends StatefulWidget {
  const WifiTransferPanel({
    super.key,
    required this.libraryController,
    this.serviceOverride,
  });

  final LibraryController libraryController;
  final WifiTransferService? serviceOverride;

  @override
  State<WifiTransferPanel> createState() => _WifiTransferPanelState();
}

class _WifiTransferPanelState extends State<WifiTransferPanel> {
  WifiTransferService? _service;
  bool _ownsService = false;
  bool _starting = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_service == null) {
      if (widget.serviceOverride != null) {
        _service = widget.serviceOverride;
        _ownsService = false;
      } else {
        final db = AppDatabaseScope.maybeOf(context);
        if (db != null) {
          _service = WifiTransferService(
            database: db,
            uploadDirectoryProvider: () async {
              final docs = await getApplicationDocumentsDirectory();
              return Directory(p.join(docs.path, 'books', 'wifi'));
            },
            coversDirectoryProvider: () async {
              final docs = await getApplicationDocumentsDirectory();
              return Directory(p.join(docs.path, 'covers'));
            },
            onBookImported: () => widget.libraryController.refresh(),
          );
          _ownsService = true;
        }
      }
      _service?.addListener(_onServiceChanged);
    }
  }

  void _onServiceChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _service?.removeListener(_onServiceChanged);
    if (_ownsService) {
      _service?.dispose();
    }
    super.dispose();
  }

  Future<void> _toggleServer() async {
    final service = _service;
    if (service == null) return;
    if (service.isRunning) {
      await service.stop();
      return;
    }
    setState(() => _starting = true);
    await service.start();
    if (mounted) setState(() => _starting = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final service = _service;
    final running = service?.isRunning ?? false;
    final url = service?.serverUrl;
    final received = service?.receivedBooks ?? const [];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: (running
                                ? const Color(0xFF16A34A)
                                : theme.colorScheme.primary)
                            .withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        running ? Icons.wifi_tethering : Icons.wifi_rounded,
                        color: running
                            ? const Color(0xFF16A34A)
                            : theme.colorScheme.primary,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Wi-Fi Book Transfer',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            running
                                ? 'Server active on your local Wi-Fi'
                                : 'Upload e-books wirelessly from any computer browser',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (running && url != null) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest
                          .withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFF16A34A).withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Open this URL in your computer browser:',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 4),
                              SelectableText(
                                url,
                                key: const ValueKey('wifi_transfer_url_text'),
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Copy URL',
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: url));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Server URL copied')),
                            );
                          },
                          icon: const Icon(Icons.copy_rounded),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Make sure your phone and computer are on the same Wi-Fi network. Keep this screen open while uploading.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                if (service?.lastError != null) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      service!.lastError!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                ],
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const ValueKey('wifi_transfer_toggle_button'),
                    style: running
                        ? FilledButton.styleFrom(
                            backgroundColor: theme.colorScheme.error,
                            foregroundColor: theme.colorScheme.onError,
                          )
                        : null,
                    onPressed: _starting ? null : _toggleServer,
                    icon: _starting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            running
                                ? Icons.stop_circle_outlined
                                : Icons.play_arrow_rounded,
                          ),
                    label: Text(
                      running ? 'Stop Wi-Fi Server' : 'Start Wi-Fi Server',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Received This Session (${received.length})',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        if (received.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Text(
                'No books uploaded yet. Supported formats: EPUB, PDF, CBZ, CBR, FB2, MOBI, AZW3, TXT, HTML, Markdown, RTF, DOCX, and ODT.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          )
        else
          for (final item in received)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const Icon(Icons.menu_book_rounded),
                title: Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '${item.fileName} · ${(item.sizeBytes / 1024).toStringAsFixed(0)} KB'
                  '${item.wasDuplicate ? ' · Already in shelf' : ' · Imported'}',
                ),
              ),
            ),
      ],
    );
  }
}

/// Standalone screen wrapper for launching Wi-Fi Transfer from Settings.
class WifiTransferScreen extends StatelessWidget {
  const WifiTransferScreen({
    super.key,
    required this.libraryController,
  });

  final LibraryController libraryController;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Wi-Fi Book Transfer')),
      body: WifiTransferPanel(libraryController: libraryController),
    );
  }
}
