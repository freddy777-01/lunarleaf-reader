import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/constants/app_brand.dart';
import '../../../core/database/database.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/services/external_file_open_service.dart';
import '../../../core/theme/theme.dart';
import '../../../core/widgets/lunarleaf_logo.dart';
import '../../files/presentation/my_files_screen.dart';
import '../../library/data/book_import_service.dart';
import '../../library/presentation/bookshelf_screen.dart';
import '../../library/presentation/library_controller.dart';
import '../../onboarding/presentation/app_tour_screen.dart';
import '../../onboarding/services/onboarding_service.dart';
import '../../opds/presentation/net_library_screen.dart';
import '../../privacy/presentation/private_shelf_screen.dart';
import '../../reader/presentation/reader_launcher.dart';
import '../../reader/services/quick_read_service.dart';
import '../../settings/presentation/settings_screen.dart';
import '../../settings/presentation/widgets/app_update_dialog.dart';
import '../../stats/presentation/stats_screen.dart';
import 'widgets/about_app_sheet.dart';

/// Main navigation shell for LunarLeaf Reader.
///
/// Hosts Shelf, My Files, Net Library, Stats, and Settings destinations, plus
/// inbound OS "Open With" file launches and Home Screen Widget deep links.
class HomeShellScreen extends StatefulWidget {
  const HomeShellScreen({
    super.key,
    this.libraryController,
    this.externalFileService,
  });

  final LibraryController? libraryController;
  final ExternalFileOpenService? externalFileService;

  @override
  State<HomeShellScreen> createState() => _HomeShellScreenState();
}

class _HomeShellScreenState extends State<HomeShellScreen> {
  int _selectedIndex = 0;
  LibraryController? _libraryController;
  bool _ownsLibraryController = false;
  late final ExternalFileOpenService _externalFileService;
  late final bool _ownsExternalFileService;
  StreamSubscription<ExternalLaunchRequest>? _externalLaunchSub;
  bool _checkedFirstLaunchTour = false;

  static const _destinations = <_NavTab>[
    _NavTab(
      label: 'Shelf',
      icon: Icons.auto_stories_outlined,
      selectedIcon: Icons.auto_stories,
      subtitle: 'Bookshelf, covers, shelves, tags, and continue reading.',
    ),
    _NavTab(
      label: 'My Files',
      icon: Icons.folder_outlined,
      selectedIcon: Icons.folder,
      subtitle: 'Local storage browser, folder scanner, and multi-format import.',
    ),
    _NavTab(
      label: 'Net Library',
      icon: Icons.public_outlined,
      selectedIcon: Icons.public,
      subtitle: 'OPDS catalogs, WebDAV, Google Drive, and Dropbox sync.',
    ),
    _NavTab(
      label: 'Stats',
      icon: Icons.bar_chart_outlined,
      selectedIcon: Icons.bar_chart,
      subtitle: 'Reading time, WPM speed, daily goals, and streak heatmap.',
    ),
    _NavTab(
      label: 'Settings',
      icon: Icons.tune_outlined,
      selectedIcon: Icons.tune,
      subtitle: 'App themes, backup & restore, privacy lock, and reader defaults.',
    ),
  ];

  @override
  void initState() {
    super.initState();
    if (widget.externalFileService != null) {
      _externalFileService = widget.externalFileService!;
      _ownsExternalFileService = false;
    } else {
      _externalFileService = ExternalFileOpenService();
      _ownsExternalFileService = true;
    }
    _externalLaunchSub = _externalFileService.requests.listen(
      _handleExternalLaunch,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _externalFileService.initialize();
      _maybeShowFirstLaunchTour();
    });
  }

  Future<void> _maybeShowFirstLaunchTour() async {
    if (_checkedFirstLaunchTour || !mounted) return;
    _checkedFirstLaunchTour = true;
    if (!OnboardingScope.shouldAutoTrigger(context)) return;

    final db = AppDatabaseScope.maybeOf(context);
    final onboarding = OnboardingService(db);
    if (!await onboarding.hasSeenAppTour() && mounted) {
      await onboarding.markAppTourSeen();
      if (!mounted) return;
      await AppTourScreen.show(context, isReplay: false);
      return;
    }

    // Silent daily update check on subsequent launches (skips in tests).
    if (!mounted) return;
    final updater = AppUpdateService();
    try {
      final result = await updater.checkForUpdateAutomatically(db);
      if (result != null && result.updateAvailable && mounted) {
        await showAppUpdateDialog(
          context,
          result: result,
          service: updater,
          disposeServiceOnClose: true,
        );
        return;
      }
    } catch (_) {
      // Never interrupt launch when offline or GitHub is unreachable.
    }
    updater.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_libraryController == null) {
      if (widget.libraryController != null) {
        _libraryController = widget.libraryController;
        _ownsLibraryController = false;
      } else {
        final db = AppDatabaseScope.maybeOf(context);
        _libraryController = LibraryController(db);
        _ownsLibraryController = true;
        _libraryController!.initialize();
      }
    }
  }

  @override
  void dispose() {
    _externalLaunchSub?.cancel();
    if (_ownsExternalFileService) {
      _externalFileService.dispose();
    }
    if (_ownsLibraryController) {
      _libraryController?.dispose();
    }
    super.dispose();
  }

  Future<void> _handleExternalLaunch(ExternalLaunchRequest request) async {
    if (!mounted) return;

    switch (request) {
      case OpenStatsTabRequest():
        setState(() => _selectedIndex = 3);
      case OpenBookByIdRequest(:final bookId):
        final db = AppDatabaseScope.maybeOf(context);
        if (db == null) return;
        final book = await db.books.findById(bookId);
        if (book == null || book.isHidden || !mounted) return;
        await ReaderLauncher.openBook(context, book);
        await _libraryController?.refresh();
      case OpenBookFileRequest(:final filePath):
        await _importAndOpenExternalFile(filePath);
    }
  }

  Future<void> _importAndOpenExternalFile(String filePath) async {
    final db = AppDatabaseScope.maybeOf(context);
    if (db == null || !mounted) return;

    if (!BookImportService.isSupportedFilePath(filePath)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Unsupported e-book format: ${p.basename(filePath)}',
          ),
        ),
      );
      return;
    }

    try {
      final existing = await db.books.findByFilePath(filePath);
      if (existing != null) {
        if (!mounted) return;
        await ReaderLauncher.openBook(context, existing);
        await _libraryController?.refresh();
        return;
      }

      // Default to Quick Read Mode (no Shelf entry, no stats/backup clutter)
      // unless the user explicitly enabled "Auto-add external files to Shelf".
      final autoImport = await QuickReadService.getAutoImportExternal(db);
      if (!autoImport) {
        if (!mounted) return;
        await ReaderLauncher.openQuickReadFile(context, filePath);
        await _libraryController?.refresh();
        return;
      }

      final importer = BookImportService(
        database: db,
        coversDirectoryProvider: () async {
          try {
            final docs = await getApplicationDocumentsDirectory();
            return Directory(p.join(docs.path, 'covers'));
          } catch (_) {
            return Directory.systemTemp;
          }
        },
      );
      final batch = await importer.importFiles([filePath]);
      await _libraryController?.refresh();
      if (!mounted) return;

      final openedBook = batch.imported.isNotEmpty
          ? batch.imported.first
          : await db.books.findByFilePath(filePath);
      if (openedBook != null && mounted) {
        await ReaderLauncher.openBook(context, openedBook);
        await _libraryController?.refresh();
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open file: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentTab = _destinations[_selectedIndex];
    final theme = Theme.of(context);
    final themeController = ThemeControllerScope.of(context);
    final libController = _libraryController!;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          children: [
            GestureDetector(
              key: const ValueKey('home_logo_vault_trigger'),
              onLongPress: () => PrivateShelfScreen.openProtected(
                context,
                libraryController: libController,
              ),
              child: const LunarLeafLogo(size: 32, borderRadius: 10),
            ),
            const SizedBox(width: 12),
            Text(
              currentTab.label == 'Shelf'
                  ? AppBrand.fullName
                  : currentTab.label,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            key: const ValueKey('about_app_button'),
            tooltip: 'About ${AppBrand.fullName}',
            onPressed: () => showAboutLunarLeafSheet(context),
            icon: const Icon(Icons.info_outline_rounded),
          ),
          IconButton(
            key: const ValueKey('home_theme_mode_button'),
            tooltip:
                'Theme: ${themeController.effectiveModeOption.label} (tap to switch)',
            onPressed: themeController.cycleMode,
            icon: Icon(themeController.effectiveModeOption.icon),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: switch (_selectedIndex) {
        0 => BookshelfScreen(
            controller: libController,
            onNavigateToMyFiles: () => setState(() => _selectedIndex = 1),
          ),
        1 => MyFilesScreen(libraryController: libController),
        2 => NetLibraryScreen(libraryController: libController),
        3 => const StatsScreen(),
        4 => SettingsScreen(libraryController: libController),
        _ => NetLibraryScreen(libraryController: libController),
      },
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) => setState(() => _selectedIndex = index),
        destinations: [
          for (final tab in _destinations)
            NavigationDestination(
              icon: Icon(tab.icon),
              selectedIcon: Icon(tab.selectedIcon),
              label: tab.label,
            ),
        ],
      ),
    );
  }
}

class _NavTab {
  const _NavTab({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.subtitle,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final String subtitle;
}
