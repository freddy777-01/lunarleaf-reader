import 'dart:io';

import 'package:flutter/material.dart';

import '../../../../core/constants/app_brand.dart';
import '../../../../core/database/database.dart';
import '../../../../core/services/app_update_service.dart';
import '../../../../core/widgets/lunarleaf_logo.dart';

/// Runs a manual update check with loading feedback and displays either the
/// [AppUpdateDialog] (when a newer release exists) or a SnackBar.
Future<void> checkAndPresentAppUpdate(
  BuildContext context, {
  AppUpdateService? service,
}) async {
  final db = AppDatabaseScope.maybeOf(context);
  final messenger = ScaffoldMessenger.of(context);
  final ownService = service == null;
  final updater = service ?? AppUpdateService();

  // Show a brief non-blocking progress dialog while querying GitHub Releases.
  var dialogOpen = true;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      key: ValueKey('checking_updates_dialog'),
      content: Row(
        children: [
          SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
          SizedBox(width: 16),
          Expanded(child: Text('Checking GitHub Releases…')),
        ],
      ),
    ),
  ).whenComplete(() => dialogOpen = false);

  UpdateCheckResult result;
  try {
    result = await updater.checkForUpdate(db: db);
  } finally {
    if (dialogOpen && context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
    }
  }

  if (!context.mounted) {
    if (ownService) updater.dispose();
    return;
  }

  if (result.hasError) {
    if (ownService) updater.dispose();
    messenger.showSnackBar(
      SnackBar(content: Text(result.errorMessage!)),
    );
    return;
  }

  if (!result.updateAvailable || result.release == null) {
    if (ownService) updater.dispose();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'You\'re up to date (${AppBrand.shortName} v${result.currentVersion} · ${result.distribution.label}).',
        ),
      ),
    );
    return;
  }

  await showAppUpdateDialog(
    context,
    result: result,
    service: updater,
    disposeServiceOnClose: ownService,
  );
}

/// Presents the Material 3 Update Available dialog for a discovered release.
Future<void> showAppUpdateDialog(
  BuildContext context, {
  required UpdateCheckResult result,
  AppUpdateService? service,
  bool disposeServiceOnClose = false,
}) async {
  final ownService = service == null;
  final updater = service ?? AppUpdateService();
  try {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AppUpdateDialog(
        result: result,
        service: updater,
      ),
    );
  } finally {
    if (ownService || disposeServiceOnClose) {
      updater.dispose();
    }
  }
}

class AppUpdateDialog extends StatefulWidget {
  const AppUpdateDialog({
    super.key,
    required this.result,
    required this.service,
  });

  final UpdateCheckResult result;
  final AppUpdateService service;

  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<AppUpdateDialog> {
  bool _downloading = false;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  String _statusText = '';
  String? _errorText;
  bool _needsInstallPermission = false;
  File? _downloadedApk;

  AppReleaseInfo get _release => widget.result.release!;

  Future<void> _downloadAndInstall() async {
    if (_downloading) return;
    setState(() {
      _downloading = true;
      _errorText = null;
      _needsInstallPermission = false;
      _receivedBytes = 0;
      _totalBytes = _release.selectedApkAsset?.sizeBytes ?? 0;
      _statusText = 'Starting download…';
    });

    try {
      final apkFile = _downloadedApk != null && await _downloadedApk!.exists()
          ? _downloadedApk!
          : await widget.service.downloadAndVerifyApk(
              release: _release,
              onProgress: (received, total, status) {
                if (!mounted) return;
                setState(() {
                  _receivedBytes = received;
                  _totalBytes = total;
                  _statusText = status;
                });
              },
            );

      if (!mounted) return;
      _downloadedApk = apkFile;
      setState(() {
        _statusText = 'Opening Android installer…';
      });

      final installResult = await widget.service.installDownloadedApk(
        apkFile.path,
      );
      if (!mounted) return;

      switch (installResult) {
        case ApkInstallResult.launched:
          setState(() {
            _downloading = false;
            _statusText = 'Installer opened. Tap Update to finish.';
          });
        case ApkInstallResult.needsPermission:
          setState(() {
            _downloading = false;
            _needsInstallPermission = true;
            _statusText =
                'Allow "Install unknown apps" for ${AppBrand.shortName} once, then tap Install Now.';
          });
        case ApkInstallResult.unsupportedFlavor:
          setState(() {
            _downloading = false;
            _errorText =
                'This build does not include in-app APK installation. Open the GitHub Release page instead.';
          });
        case ApkInstallResult.invalidFile:
        case ApkInstallResult.failed:
          setState(() {
            _downloading = false;
            _errorText =
                'Could not launch the Android installer. You can still download the APK from GitHub Releases.';
          });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _errorText = '$e';
      });
    }
  }

  Future<void> _openUnknownSources() async {
    await widget.service.openUnknownSourcesSettings();
  }

  Future<void> _openReleaseInBrowser() async {
    await widget.service.openReleasePage(_release);
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _skipVersion() async {
    final db = AppDatabaseScope.maybeOf(context);
    await AppUpdateService.setSkippedVersion(db, _release.version);
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  String _formatBytesProgress() {
    final receivedMb = _receivedBytes / (1024 * 1024);
    if (_totalBytes > 0) {
      final totalMb = _totalBytes / (1024 * 1024);
      final pct = ((_receivedBytes / _totalBytes) * 100).clamp(0, 100).round();
      return '${receivedMb.toStringAsFixed(1)} / ${totalMb.toStringAsFixed(1)} MB · $pct%';
    }
    if (_receivedBytes > 0) {
      return '${receivedMb.toStringAsFixed(1)} MB downloaded';
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final canInstall = widget.result.canInstallInApp;
    final progressValue =
        _totalBytes > 0 ? (_receivedBytes / _totalBytes).clamp(0.0, 1.0) : null;

    return AlertDialog(
      key: const ValueKey('app_update_dialog'),
      title: Row(
        children: [
          const LunarLeafLogo(size: 36, borderRadius: 10),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Update Available',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'v${widget.result.currentVersion} → v${_release.version}'
                  '${_release.formattedSize.isNotEmpty && canInstall ? ' · ${_release.formattedSize}' : ''}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Distribution badge
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      widget.result.distribution.label,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (canInstall && _release.selectedApkAsset != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        _release.checksumAsset != null
                            ? 'SHA-256 Verified'
                            : 'Signed APK',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),

              if (!canInstall) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'You are running the App Store build. Check your app store for the update, or view the release on GitHub.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                ),
              ],

              if (_release.releaseNotes.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'What\'s New',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  constraints: const BoxConstraints(maxHeight: 190),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: scheme.outlineVariant.withValues(alpha: 0.45),
                    ),
                  ),
                  child: SingleChildScrollView(
                    child: Text(
                      _release.releaseNotes,
                      style: theme.textTheme.bodySmall?.copyWith(
                        height: 1.45,
                      ),
                    ),
                  ),
                ),
              ],

              if (_downloading) ...[
                const SizedBox(height: 14),
                LinearProgressIndicator(
                  key: const ValueKey('app_update_progress_bar'),
                  value: progressValue,
                  borderRadius: BorderRadius.circular(999),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _statusText,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (_formatBytesProgress().isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Text(
                        _formatBytesProgress(),
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ],
                ),
              ],

              if (_needsInstallPermission) ...[
                const SizedBox(height: 12),
                Container(
                  key: const ValueKey('app_update_permission_banner'),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        _statusText,
                        style: theme.textTheme.bodySmall?.copyWith(
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        key: const ValueKey('app_update_open_settings_button'),
                        onPressed: _openUnknownSources,
                        icon: const Icon(Icons.settings_outlined, size: 18),
                        label: const Text('Allow Unknown Apps'),
                      ),
                    ],
                  ),
                ),
              ],

              if (_errorText != null) ...[
                const SizedBox(height: 12),
                Container(
                  key: const ValueKey('app_update_error_banner'),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _errorText!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (!_downloading)
          TextButton(
            key: const ValueKey('app_update_skip_button'),
            onPressed: _skipVersion,
            child: const Text('Skip'),
          ),
        if (!_downloading)
          TextButton(
            key: const ValueKey('app_update_later_button'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Later'),
          ),
        if (canInstall)
          FilledButton.icon(
            key: const ValueKey('app_update_install_button'),
            onPressed: _downloading ? null : _downloadAndInstall,
            icon: Icon(
              _downloadedApk != null
                  ? Icons.system_update_rounded
                  : Icons.download_rounded,
              size: 18,
            ),
            label: Text(
              _downloadedApk != null ? 'Install Now' : 'Download & Install',
            ),
          )
        else
          FilledButton.icon(
            key: const ValueKey('app_update_open_release_button'),
            onPressed: _openReleaseInBrowser,
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: const Text('Open Release Page'),
          ),
      ],
    );
  }
}
