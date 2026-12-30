import 'package:flutter/material.dart';

import '../../../../core/constants/app_brand.dart';
import '../../../../core/services/app_update_service.dart';
import '../../../../core/widgets/lunarleaf_logo.dart';
import '../../../settings/presentation/widgets/app_update_dialog.dart';

/// Polished Material 3 About sheet for LunarLeaf Reader.
Future<void> showAboutLunarLeafSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _AboutLunarLeafSheet(),
  );
}

class _AboutLunarLeafSheet extends StatelessWidget {
  const _AboutLunarLeafSheet();

  static const List<String> _supportedFormats = [
    'EPUB',
    'PDF',
    'TXT',
    'FB2',
    'MOBI',
    'AZW3',
    'CBZ',
    'CBR',
    'MD',
    'HTML',
    'RTF',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Brand header
              Row(
                children: [
                  const LunarLeafLogo(size: 60, borderRadius: 16),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppBrand.fullName,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.primary.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                'v${AppBrand.version}',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: scheme.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              AppUpdateService.resolveCompileTimeDistribution()
                                  .label,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                AppBrand.tagline,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),

              const SizedBox(height: 16),
              Text(
                'Supported Formats',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final fmt in _supportedFormats)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: scheme.outlineVariant.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        fmt,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                ],
              ),

              const SizedBox(height: 18),
              Text(
                'Highlights',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              const _AboutFeatureTile(
                icon: Icons.auto_stories_outlined,
                title: 'Distraction-Free Reading',
                subtitle:
                    'Paginated & continuous scroll modes, custom themes, typography controls, and edge brightness dimmer.',
              ),
              const _AboutFeatureTile(
                icon: Icons.edit_note_rounded,
                title: 'Highlights, Notes & Audio',
                subtitle:
                    'Multi-color highlights, dog-ear bookmarks, dictionary lookup, Read Aloud (TTS), and Auto-Scroll.',
              ),
              const _AboutFeatureTile(
                icon: Icons.cloud_done_outlined,
                title: 'Private & Your Own Cloud',
                subtitle:
                    'Books and stats stay on your device. Optional sync saves directly to your own Google Drive, Dropbox, or WebDAV.',
              ),

              const SizedBox(height: 18),
              OutlinedButton.icon(
                key: const ValueKey('about_check_updates_button'),
                onPressed: () => checkAndPresentAppUpdate(context),
                icon: const Icon(Icons.system_update_alt_rounded, size: 18),
                label: const Text('Check for Updates'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('about_licenses_button'),
                      onPressed: () => _showAppLicenseDialog(context),
                      icon: const Icon(Icons.description_outlined, size: 18),
                      label: const Text('License'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey('about_close_button'),
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Close'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _showAppLicenseDialog(BuildContext context) {
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const ValueKey('app_license_dialog'),
      title: Row(
        children: [
          const LunarLeafLogo(size: 32, borderRadius: 9),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'App License',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '${AppBrand.fullName} · v${AppBrand.version}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'MIT License · © ${DateTime.now().year} ${AppBrand.fullName}',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '${AppBrand.fullName} is free, open-source software released under the MIT License. '
            'Your books, annotations, bookmarks, and reading statistics remain strictly '
            'yours and are stored locally on your device or in your own connected cloud storage.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'This software is provided "as is", without warranty of any kind.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.45,
            ),
          ),
        ],
      ),
      actions: [
        FilledButton(
          key: const ValueKey('app_license_ok_button'),
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

class _AboutFeatureTile extends StatelessWidget {
  const _AboutFeatureTile({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: scheme.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
