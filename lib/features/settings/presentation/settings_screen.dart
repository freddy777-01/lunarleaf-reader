import 'package:flutter/material.dart';

import '../../../core/constants/app_brand.dart';
import '../../../core/database/database.dart';
import '../../../core/models/reader_theme_preset.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/services/home_widget_sync_service.dart';
import '../../../core/theme/theme.dart';
import '../../../core/widgets/lunarleaf_logo.dart';
import '../../library/presentation/library_controller.dart';
import '../../onboarding/presentation/app_tour_screen.dart';
import '../../onboarding/services/starter_sample_book_service.dart';
import '../../privacy/presentation/privacy_settings_screen.dart';
import '../../privacy/presentation/private_shelf_screen.dart';
import '../../privacy/services/privacy_lock_controller.dart';
import '../../reader/models/reader_controls_config.dart';
import '../../reader/models/reader_settings.dart';
import '../../reader/presentation/widgets/reader_controls_sheet.dart';
import '../../reader/presentation/widgets/reader_visual_settings_sheet.dart';
import '../../reader/services/quick_read_service.dart';
import '../../sync/presentation/backup_restore_sheet.dart';
import '../../sync/presentation/cloud_sync_panel.dart';
import '../../sync/presentation/wifi_transfer_panel.dart';
import 'widgets/app_update_dialog.dart';
import 'widgets/visual_color_creator_sheet.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    this.libraryController,
  });

  final LibraryController? libraryController;

  @override
  Widget build(BuildContext context) {
    final controller = ThemeControllerScope.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final activeCustom = controller.activeCustomTheme;
    final activeBuiltInPreset = activeCustom == null
        ? AppAccentPresets.findByColor(controller.accentColor)
        : null;
    final effectiveAccent = controller.effectiveAccentColor;
    final effectiveMode = controller.effectiveModeOption;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        const _SectionHeader(
          title: 'Appearance',
          subtitle: 'Built-in app accents and your own custom color themes',
        ),
        const SizedBox(height: 12),

        // Live preview card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                const LunarLeafLogo(size: 52, borderRadius: 14),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              activeCustom?.name ??
                                  (activeBuiltInPreset?.name ?? 'App Theme'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: effectiveAccent.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              activeCustom != null
                                  ? 'Custom Theme'
                                  : 'App Accent',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: effectiveAccent,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${AppBrand.fullName} · ${effectiveMode.label} mode',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: 0.64,
                          minHeight: 6,
                          color: effectiveAccent,
                          backgroundColor: colorScheme.surfaceContainerHighest,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 16),

        // Built-in Theme Mode picker
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Theme Mode',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                GridView(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisExtent: 54,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                  ),
                  children: [
                    for (final mode in AppThemeModeOption.values)
                      _ThemeModeTile(
                        mode: mode,
                        selected: !controller.isUsingCustomTheme &&
                            controller.modeOption == mode,
                        accentColor: effectiveAccent,
                        onTap: () => controller.setMode(mode),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 16),

        // Built-in App Accent Colors (strictly curated built-in colors)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'App Accent Colors',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Curated built-in palettes for ${AppBrand.shortName}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final swatch in AppAccentPresets.all)
                      _AccentSwatchChip(
                        swatch: swatch,
                        selected: !controller.isUsingCustomTheme &&
                            controller.accentColor.toARGB32() ==
                                swatch.color.toARGB32(),
                        onTap: () => controller.setAccentColor(swatch.color),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 20),

        // Visually differentiated User-Created Custom Themes section
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'My Custom Themes',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'Themes you crafted with the visual color creator',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            FilledButton.tonalIcon(
              key: const ValueKey('create_custom_theme_button'),
              onPressed: () => _openColorCreator(context, controller),
              icon: const Icon(Icons.palette_outlined, size: 18),
              label: const Text('Create'),
            ),
          ],
        ),
        const SizedBox(height: 12),

        if (controller.customThemes.isEmpty)
          Card(
            child: InkWell(
              onTap: () => _openColorCreator(context, controller),
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 22,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        gradient: const SweepGradient(
                          colors: [
                            Color(0xFFF59E0B),
                            Color(0xFF10B981),
                            Color(0xFF6366F1),
                            Color(0xFFE11D48),
                            Color(0xFFF59E0B),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.add_rounded,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Create your own color theme',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Pick any color visually and pair it with Light, Midnight, or AMOLED.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          Column(
            children: [
              for (final customTheme in controller.customThemes) ...[
                _CustomThemeCard(
                  customTheme: customTheme,
                  selected: controller.activeCustomThemeId == customTheme.id,
                  onApply: () => controller.applyCustomTheme(customTheme.id),
                  onEdit: () => _openColorCreator(
                    context,
                    controller,
                    existing: customTheme,
                  ),
                  onDelete: () => controller.deleteCustomTheme(customTheme.id),
                ),
                const SizedBox(height: 10),
              ],
            ],
          ),

        const SizedBox(height: 24),

        // Reader Controls, Touch Zones, Swipes & Page-Turn Effects section
        const _ReaderDefaultsSection(),

        const SizedBox(height: 24),

        // Cloud Sync, Backup/Restore & Wi-Fi Book Transfer section
        _SyncAndBackupSection(libraryController: libraryController),

        const SizedBox(height: 24),

        // Privacy Lock & Hidden Private Shelf section
        _PrivacyAndSecuritySection(libraryController: libraryController),

        const SizedBox(height: 24),

        // Home Screen Widgets & OS Open-With section
        const _HomeWidgetsAndOpenWithSection(),

        const SizedBox(height: 24),

        // App Tour Replay & Starter Guide Book section
        _OnboardingGuideSection(libraryController: libraryController),

        const SizedBox(height: 24),

        // App Updates (Dual GitHub Direct / App Store channel)
        const _AppUpdatesSection(),
      ],
    );
  }

  Future<void> _openColorCreator(
    BuildContext context,
    ThemeController controller, {
    CustomAppTheme? existing,
  }) async {
    final created = await VisualColorCreatorSheet.show(
      context,
      existingTheme: existing,
      defaultName: 'My Theme ${controller.customThemes.length + 1}',
    );
    if (created != null) {
      await controller.saveCustomTheme(created, activate: true);
    }
  }
}

class _CustomThemeCard extends StatelessWidget {
  const _CustomThemeCard({
    required this.customTheme,
    required this.selected,
    required this.onApply,
    required this.onEdit,
    required this.onDelete,
  });

  final CustomAppTheme customTheme;
  final bool selected;
  final VoidCallback onApply;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surfaceColor = switch (customTheme.baseMode) {
      AppThemeModeOption.light => BrandPalette.warmPaperBg,
      AppThemeModeOption.amoled => BrandPalette.amoledBlack,
      _ => BrandPalette.midnightIndigo,
    };

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected
              ? customTheme.primaryColor
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.45),
          width: selected ? 2 : 1,
        ),
      ),
      child: InkWell(
        key: ValueKey('custom_theme_${customTheme.id}'),
        onTap: onApply,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              // Dual-tone visual swatch (base surface + custom color)
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: surfaceColor,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: customTheme.primaryColor,
                    width: 2.5,
                  ),
                ),
                alignment: Alignment.center,
                child: Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: customTheme.primaryColor,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            customTheme.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (selected) ...[
                          const SizedBox(width: 8),
                          Icon(
                            Icons.check_circle,
                            size: 16,
                            color: customTheme.primaryColor,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${customTheme.baseMode.label} surface · Custom',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Edit theme',
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 20),
              ),
              IconButton(
                tooltip: 'Delete theme',
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline, size: 20),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _ThemeModeTile extends StatelessWidget {
  const _ThemeModeTile({
    required this.mode,
    required this.selected,
    required this.accentColor,
    required this.onTap,
  });

  final AppThemeModeOption mode;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      key: ValueKey('theme_mode_${mode.id}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: selected
              ? accentColor.withValues(alpha: 0.14)
              : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
          border: Border.all(
            color: selected
                ? accentColor
                : theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              mode.icon,
              size: 20,
              color: selected ? accentColor : theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                mode.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? accentColor : theme.colorScheme.onSurface,
                ),
              ),
            ),
            if (selected)
              Icon(Icons.check_circle, size: 18, color: accentColor),
          ],
        ),
      ),
    );
  }
}

class _AccentSwatchChip extends StatelessWidget {
  const _AccentSwatchChip({
    required this.swatch,
    required this.selected,
    required this.onTap,
  });

  final AppAccentSwatch swatch;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final checkColor =
        ThemeData.estimateBrightnessForColor(swatch.color) == Brightness.dark
            ? Colors.white
            : const Color(0xFF1C1404);

    return InkWell(
      key: ValueKey('accent_${swatch.id}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: selected
              ? swatch.color.withValues(alpha: 0.14)
              : Colors.transparent,
          border: Border.all(
            color: selected
                ? swatch.color
                : theme.colorScheme.outlineVariant.withValues(alpha: 0.55),
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: swatch.color,
                shape: BoxShape.circle,
              ),
              child: selected
                  ? Icon(Icons.check, size: 15, color: checkColor)
                  : null,
            ),
            const SizedBox(width: 8),
            Text(
              swatch.name,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Reader Controls, Touch Zones, Swipe Gestures, Scroll Mode & Page-Turn Effects
/// embedded directly inside the main Settings tab so users can inspect and
/// customize everything without needing to open a book first.
class _ReaderDefaultsSection extends StatefulWidget {
  const _ReaderDefaultsSection();

  @override
  State<_ReaderDefaultsSection> createState() => _ReaderDefaultsSectionState();
}

class _ReaderDefaultsSectionState extends State<_ReaderDefaultsSection> {
  ReaderSettings _readerSettings = const ReaderSettings();
  ReaderControlsConfig _controlsConfig = const ReaderControlsConfig();
  List<ReaderThemePreset> _readerThemes = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadDefaults());
  }

  Future<void> _loadDefaults() async {
    final db = AppDatabaseScope.maybeOf(context);
    if (db == null) return;
    final settingsMap = await db.settings.getJsonMap(ReaderSettings.storageKey);
    final controlsMap =
        await db.settings.getJsonMap(ReaderControlsConfig.storageKey);
    final themes = await db.settings.getReaderThemes();
    if (!mounted) return;
    setState(() {
      if (settingsMap != null) {
        _readerSettings = ReaderSettings.fromJson(settingsMap);
      }
      if (controlsMap != null) {
        _controlsConfig = ReaderControlsConfig.fromJson(controlsMap);
      }
      _readerThemes = themes;
    });
  }

  Future<void> _updateReaderSettings(ReaderSettings next) async {
    setState(() => _readerSettings = next);
    final db = AppDatabaseScope.maybeOf(context);
    await db?.settings.setJsonMap(ReaderSettings.storageKey, next.toJson());
  }

  Future<void> _updateControlsConfig(ReaderControlsConfig next) async {
    setState(() => _controlsConfig = next);
    final db = AppDatabaseScope.maybeOf(context);
    await db?.settings
        .setJsonMap(ReaderControlsConfig.storageKey, next.toJson());
  }

  Future<void> _openControlsEditor() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => ReaderControlsSheet(
        config: _controlsConfig,
        onChanged: _updateControlsConfig,
        onPreviewEyeRest: () {
          showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              icon: const Icon(Icons.visibility_outlined, size: 32),
              title: const Text('Time for an Eye Break'),
              content: Text(
                'You have been reading for ${_controlsConfig.eyeRestIntervalMinutes > 0 ? _controlsConfig.eyeRestIntervalMinutes : 30} minutes. '
                'Look at something 20 feet (6 m) away for 20 seconds to relax your eyes.',
              ),
              actions: [
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Got it'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openVisualDefaultsEditor() async {
    final db = AppDatabaseScope.maybeOf(context);
    final themes = _readerThemes.isNotEmpty
        ? _readerThemes
        : (await db?.settings.getReaderThemes() ?? const <ReaderThemePreset>[]);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => ReaderVisualSettingsSheet(
        settings: _readerSettings,
        themes: themes,
        onSettingsChanged: _updateReaderSettings,
        onThemeSelected: (preset) {
          _updateReaderSettings(
            _readerSettings.copyWith(
              activeThemeId: preset.id,
              lastDayThemeId:
                  preset.isDark ? _readerSettings.lastDayThemeId : preset.id,
              lastNightThemeId:
                  preset.isDark ? preset.id : _readerSettings.lastNightThemeId,
            ),
          );
        },
        onCustomThemeSaved: (preset) async {
          await db?.settings.upsertReaderTheme(preset);
          final refreshed = await db?.settings.getReaderThemes();
          if (refreshed != null && mounted) {
            setState(() => _readerThemes = refreshed);
          }
        },
        onCustomThemeDeleted: (id) async {
          await db?.settings.deleteReaderTheme(id);
          final refreshed = await db?.settings.getReaderThemes();
          if (refreshed != null && mounted) {
            setState(() => _readerThemes = refreshed);
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(
          title: 'Reader Controls & Effects',
          subtitle: 'Touch zones, swipe gestures, scrolling & page-turn animations',
        ),
        const SizedBox(height: 12),

        // 1) Page-Turn Effect & Scroll Mode Card
        Card(
          key: const ValueKey('settings_page_effect_card'),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.auto_stories_outlined,
                      size: 18,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Scrolling & Page-Opening Effect',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<ReaderScrollMode>(
                    segments: [
                      for (final mode in ReaderScrollMode.values)
                        ButtonSegment(value: mode, label: Text(mode.label)),
                    ],
                    selected: {_readerSettings.scrollMode},
                    onSelectionChanged: (set) => _updateReaderSettings(
                      _readerSettings.copyWith(scrollMode: set.first),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Page-Turn Animation',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final anim in PageTurnAnimation.values)
                      ChoiceChip(
                        key: ValueKey('settings_anim_${anim.id}'),
                        label: Text(anim.label),
                        selected: _readerSettings.pageTurnAnimation == anim,
                        onSelected: (_) => _updateReaderSettings(
                          _readerSettings.copyWith(pageTurnAnimation: anim),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text(
                      'Turn Speed',
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        children: [
                          for (final spd in PageTurnSpeed.values)
                            ChoiceChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(spd.label),
                              selected: _readerSettings.pageTurnSpeed == spd,
                              onSelected: (_) => _updateReaderSettings(
                                _readerSettings.copyWith(pageTurnSpeed: spd),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const ValueKey('settings_open_visual_defaults_button'),
                    onPressed: _openVisualDefaultsEditor,
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    label: const Text('All Typography, Margins & Theme Defaults'),
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 14),

        // 2) Touch Zones & Swipe Gestures Live Map Card
        Card(
          key: const ValueKey('settings_touch_zones_card'),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.touch_app_outlined,
                      size: 18,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Screen Touch Zones & Swipe Gestures',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Tap any zone on the book screen or swipe to trigger actions instantly.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),

                // Mini 3x3 Tap-Zone Visual Map (tapping opens full customizer)
                InkWell(
                  onTap: _openControlsEditor,
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: colorScheme.outlineVariant.withValues(alpha: 0.6),
                      ),
                    ),
                    child: GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: 9,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        mainAxisSpacing: 6,
                        crossAxisSpacing: 6,
                        childAspectRatio: 2.15,
                      ),
                      itemBuilder: (_, idx) {
                        final cmd = _controlsConfig.commandForZone(idx);
                        final isCenter = idx == 4;
                        return Container(
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            color: isCenter
                                ? colorScheme.primary.withValues(alpha: 0.16)
                                : colorScheme.surfaceContainerHighest
                                    .withValues(alpha: 0.65),
                            border: Border.all(
                              color: isCenter
                                  ? colorScheme.primary.withValues(alpha: 0.55)
                                  : colorScheme.outlineVariant
                                      .withValues(alpha: 0.4),
                            ),
                          ),
                          child: Text(
                            cmd.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: isCenter
                                  ? colorScheme.primary
                                  : colorScheme.onSurface,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),

                const SizedBox(height: 12),

                // Active Swipe & Edge Gesture Summary
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _GestureBadge(
                      icon: Icons.swap_vert_rounded,
                      label: 'Left Edge: ${_controlsConfig.leftEdgeAction.label}',
                    ),
                    _GestureBadge(
                      icon: Icons.swap_vert_rounded,
                      label: 'Right Edge: ${_controlsConfig.rightEdgeAction.label}',
                    ),
                    _GestureBadge(
                      icon: Icons.swipe_up_outlined,
                      label: 'Swipe Up: ${_controlsConfig.swipeUpAction.label}',
                    ),
                    _GestureBadge(
                      icon: Icons.swipe_down_outlined,
                      label: 'Swipe Down: ${_controlsConfig.swipeDownAction.label}',
                    ),
                    _GestureBadge(
                      icon: Icons.pinch_outlined,
                      label:
                          'Pinch Zoom: ${_controlsConfig.pinchToZoomFont ? "On" : "Off"}',
                    ),
                    _GestureBadge(
                      icon: Icons.volume_up_outlined,
                      label:
                          'Volume Keys: ${_controlsConfig.volumeKeysTurnPages ? "Turn Pages" : "Off"}',
                    ),
                  ],
                ),

                const SizedBox(height: 14),

                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    key: const ValueKey('settings_open_controls_editor_button'),
                    onPressed: _openControlsEditor,
                    icon: const Icon(Icons.grid_view_rounded, size: 18),
                    label: const Text('Customize Touch Zones, Swipes & Eye-Care'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _GestureBadge extends StatelessWidget {
  const _GestureBadge({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: theme.colorScheme.primary),
          const SizedBox(width: 6),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _SyncAndBackupSection extends StatelessWidget {
  const _SyncAndBackupSection({this.libraryController});

  final LibraryController? libraryController;

  LibraryController _effectiveController(BuildContext context) {
    return libraryController ??
        LibraryController(AppDatabaseScope.maybeOf(context));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(
          title: 'Cloud Sync, Backup & Transfer',
          subtitle:
              'Sync progress across devices, archive your library, or transfer books over Wi-Fi',
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: [
              ListTile(
                key: const ValueKey('settings_cloud_sync_tile'),
                leading: const Icon(Icons.cloud_sync_outlined),
                title: const Text('Cloud Storage & Position Sync'),
                subtitle: const Text(
                  'WebDAV / Nextcloud, Google Drive, Dropbox, or Local Folder',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => CloudSyncScreen(
                      libraryController: _effectiveController(context),
                    ),
                  ),
                ),
              ),
              const Divider(height: 1, indent: 56),
              ListTile(
                key: const ValueKey('settings_backup_restore_tile'),
                leading: const Icon(Icons.archive_outlined),
                title: const Text('Backup & Restore Archive'),
                subtitle: const Text(
                  'One-tap export/import of library, notes, stats, themes & covers',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => BackupRestoreSheet.show(
                  context,
                  libraryController: libraryController,
                ),
              ),
              const Divider(height: 1, indent: 56),
              ListTile(
                key: const ValueKey('settings_wifi_transfer_tile'),
                leading: const Icon(Icons.wifi_rounded),
                title: const Text('Wi-Fi Book Transfer'),
                subtitle: const Text(
                  'Upload e-books wirelessly from any desktop browser',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => WifiTransferScreen(
                      libraryController: _effectiveController(context),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PrivacyAndSecuritySection extends StatelessWidget {
  const _PrivacyAndSecuritySection({this.libraryController});

  final LibraryController? libraryController;

  LibraryController _effectiveController(BuildContext context) {
    return libraryController ??
        LibraryController(AppDatabaseScope.maybeOf(context));
  }

  @override
  Widget build(BuildContext context) {
    final privacy = PrivacyLockScope.maybeOf(context);
    final cfg = privacy?.config;
    final appLockStatus = cfg?.isAppLockConfigured == true
        ? 'Active (${cfg!.lockKind.label}${cfg.biometricEnabled ? ' + Biometrics' : ''})'
        : 'Off · Protect app with PIN, password, or Fingerprint / Face ID';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(
          title: 'Privacy & Security',
          subtitle: 'PIN/password app lock, biometrics, and hidden book vault',
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: [
              ListTile(
                key: const ValueKey('settings_privacy_lock_tile'),
                leading: const Icon(Icons.lock_outline_rounded),
                title: const Text('App Lock & Biometrics'),
                subtitle: Text(appLockStatus),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => PrivacySettingsScreen(
                      libraryController: _effectiveController(context),
                    ),
                  ),
                ),
              ),
              const Divider(height: 1, indent: 56),
              ListTile(
                key: const ValueKey('settings_private_shelf_tile'),
                leading: const Icon(Icons.enhanced_encryption_outlined),
                title: const Text('Private Shelf Vault'),
                subtitle: const Text(
                  'Hidden password-protected shelf concealed from library & widgets',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => PrivateShelfScreen.openProtected(
                  context,
                  libraryController: _effectiveController(context),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HomeWidgetsAndOpenWithSection extends StatefulWidget {
  const _HomeWidgetsAndOpenWithSection();

  @override
  State<_HomeWidgetsAndOpenWithSection> createState() =>
      _HomeWidgetsAndOpenWithSectionState();
}

class _HomeWidgetsAndOpenWithSectionState
    extends State<_HomeWidgetsAndOpenWithSection> {
  bool _autoImportExternal = false;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _loadPreference();
    }
  }

  Future<void> _loadPreference() async {
    final db = AppDatabaseScope.maybeOf(context);
    final value = await QuickReadService.getAutoImportExternal(db);
    if (!mounted) return;
    setState(() => _autoImportExternal = value);
  }

  Future<void> _setAutoImportExternal(bool value) async {
    setState(() => _autoImportExternal = value);
    final db = AppDatabaseScope.maybeOf(context);
    await QuickReadService.setAutoImportExternal(db, value);
  }

  Future<void> _syncNow(BuildContext context) async {
    final db = AppDatabaseScope.maybeOf(context);
    if (db == null) return;
    final snap = await HomeWidgetSyncService.syncFromDatabase(db);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Widgets synced (${snap.recentBooks.length} recent books · '
          '${snap.currentStreakDays}-day streak).',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(
          title: 'Home Widgets, Quick Read & OS Integration',
          subtitle:
              'Quick-launch widgets, untracked Quick Read mode, and Open-With handling',
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: [
              ListTile(
                key: const ValueKey('settings_sync_widgets_tile'),
                leading: const Icon(Icons.widgets_outlined),
                title: const Text('Home Screen Widgets'),
                subtitle: const Text(
                  'Recent Books quick-launch & Daily Reading Streak (add from device Widgets picker)',
                ),
                trailing: TextButton(
                  onPressed: () => _syncNow(context),
                  child: const Text('Refresh'),
                ),
                onTap: () => _syncNow(context),
              ),
              const Divider(height: 1, indent: 56),
              SwitchListTile(
                key: const ValueKey('settings_auto_import_external_switch'),
                secondary: const Icon(Icons.flash_on_outlined),
                title: const Text('Auto-add external files to Shelf'),
                subtitle: Text(
                  _autoImportExternal
                      ? 'Files opened from Downloads, Email, or Files are automatically added to your Shelf and tracked.'
                      : 'Off (Quick Read): external files open without adding to Shelf, Stats, Widgets, or Backups.',
                ),
                value: _autoImportExternal,
                onChanged: _setAutoImportExternal,
              ),
              const Divider(height: 1, indent: 56),
              const ListTile(
                key: ValueKey('settings_open_with_info_tile'),
                leading: Icon(Icons.open_in_new_rounded),
                title: Text('OS "Open With" File Associations'),
                subtitle: Text(
                  'Tap any EPUB, PDF, TXT, CBZ, FB2, MOBI, or DOCX in Files, Downloads, or Email to open directly in LunarLeaf Reader',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _OnboardingGuideSection extends StatelessWidget {
  const _OnboardingGuideSection({this.libraryController});

  final LibraryController? libraryController;

  Future<void> _restoreStarterBook(BuildContext context) async {
    final db = AppDatabaseScope.maybeOf(context);
    if (db == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final book = await StarterSampleBookService.seedIfFirstLaunch(
      database: db,
      force: true,
    );
    await libraryController?.refresh();
    if (!context.mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          book != null
              ? 'Added "${book.title}" to your Shelf.'
              : 'Starter guide book is already on your Shelf.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(
          title: 'App Tour & Starter Guide',
          subtitle: 'Replay the walkthrough or restore the bundled sample book anytime',
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: [
              ListTile(
                key: const ValueKey('settings_replay_tour_tile'),
                leading: const Icon(Icons.explore_outlined),
                title: const Text('Take App Tour'),
                subtitle: const Text(
                  'Revisit reading modes, gestures, highlights, audio, sync & privacy tips',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => AppTourScreen.show(context, isReplay: true),
              ),
              const Divider(height: 1, indent: 56),
              ListTile(
                key: const ValueKey('settings_restore_starter_book_tile'),
                leading: const Icon(Icons.auto_stories_outlined),
                title: const Text('Add Starter Guide Book to Shelf'),
                subtitle: const Text(
                  'Preloaded LunarLeaf Reader Guide & classic short stories EPUB',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _restoreStarterBook(context),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AppUpdatesSection extends StatefulWidget {
  const _AppUpdatesSection();

  @override
  State<_AppUpdatesSection> createState() => _AppUpdatesSectionState();
}

class _AppUpdatesSectionState extends State<_AppUpdatesSection> {
  AppDistribution _distribution =
      AppUpdateService.resolveCompileTimeDistribution();
  bool _autoCheck =
      AppUpdateService.resolveCompileTimeDistribution() == AppDistribution.github;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _loadSettings();
    }
  }

  Future<void> _loadSettings() async {
    final db = AppDatabaseScope.maybeOf(context);
    final service = AppUpdateService();
    try {
      final dist = await service.resolveDistribution();
      final auto = await AppUpdateService.getAutoCheckEnabled(
        db,
        distribution: dist,
      );
      if (!mounted) return;
      setState(() {
        _distribution = dist;
        _autoCheck = auto;
      });
    } finally {
      service.dispose();
    }
  }

  Future<void> _setAutoCheck(bool value) async {
    setState(() => _autoCheck = value);
    final db = AppDatabaseScope.maybeOf(context);
    await AppUpdateService.setAutoCheckEnabled(db, value);
  }

  @override
  Widget build(BuildContext context) {
    final isGithub = _distribution == AppDistribution.github;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(
          title: 'App Updates',
          subtitle: 'Check GitHub Releases for new LunarLeaf Reader versions',
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: [
              ListTile(
                key: const ValueKey('settings_check_updates_tile'),
                leading: const Icon(Icons.system_update_alt_rounded),
                title: const Text('Check for Updates'),
                subtitle: Text(
                  isGithub
                      ? 'v${AppBrand.version} · GitHub Direct (in-app SHA-256 verified APK installer)'
                      : 'v${AppBrand.version} · App Store build (updates via your store or GitHub Releases)',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => checkAndPresentAppUpdate(context),
              ),
              const Divider(height: 1, indent: 56),
              SwitchListTile(
                key: const ValueKey('settings_auto_check_updates_switch'),
                secondary: const Icon(Icons.update_rounded),
                title: const Text('Auto-check for updates on launch'),
                subtitle: Text(
                  _autoCheck
                      ? 'Silently checks GitHub Releases once per day when opening the app.'
                      : 'Off · Check manually anytime from Settings or About.',
                ),
                value: _autoCheck,
                onChanged: _setAutoCheck,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
