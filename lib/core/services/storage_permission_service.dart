import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Bridges Android All Files Access (Android 11+ `MANAGE_EXTERNAL_STORAGE`) and
/// legacy storage permissions (`READ_EXTERNAL_STORAGE`) so local folder scanning
/// and the "My Files" browser can read EPUB, PDF, CBZ, FB2, MOBI, TXT, etc.
class StoragePermissionService {
  static const MethodChannel _channel =
      MethodChannel('com.lunarleaf/storage_permissions');

  /// Returns true if the app can list and read non-media book files in shared
  /// device storage (always true on non-Android platforms or in unit/widget tests).
  static Future<bool> hasAllFilesAccess() async {
    if (!Platform.isAndroid) return true;
    try {
      final granted = await _channel.invokeMethod<bool>('hasAllFilesAccess');
      return granted ?? false;
    } on MissingPluginException {
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Opens Android's "All files access" permission screen for LunarLeaf (Android 11+)
  /// or shows the runtime storage dialog (Android 6–10), returning whether access
  /// was granted once the user returns to the app.
  static Future<bool> requestAllFilesAccess() async {
    if (!Platform.isAndroid) return true;
    try {
      final granted =
          await _channel.invokeMethod<bool>('requestAllFilesAccess');
      return granted ?? false;
    } on MissingPluginException {
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Ensures storage permission is granted before scanning a device folder,
  /// explaining why Android requires All Files Access for e-book files.
  static Future<bool> ensureFolderScanAccess(BuildContext context) async {
    if (!Platform.isAndroid) return true;
    if (await hasAllFilesAccess()) return true;
    if (!context.mounted) return false;

    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.folder_open_rounded, size: 32),
        title: const Text('Allow Book Folder Access'),
        content: const Text(
          'Android hides e-book files (EPUB, PDF, CBZ, FB2, MOBI, TXT) from folder '
          'scans unless "All files access" is enabled for LunarLeaf.\n\n'
          'Tap "Grant Access", switch ON "Allow access to manage all files", and '
          'press Back to scan your folders.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Not Now'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Grant Access'),
          ),
        ],
      ),
    );
    if (proceed != true) return false;
    return requestAllFilesAccess();
  }
}
