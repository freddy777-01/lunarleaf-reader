import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/text_lookup_service.dart';

/// Moon+ Reader style Dictionary & External Lookup sheet:
/// 1. Instant inline definition (when online for single words)
/// 2. Installed dictionary / text-lookup apps on the user's device (1-tap launch)
/// 3. Send to any installed app via OS share chooser
/// 4. Look up elsewhere online (Wiktionary, Wikipedia, Google Translate, Web Search)
class DictionaryLookupSheet extends StatefulWidget {
  const DictionaryLookupSheet({
    super.key,
    required this.query,
    this.installedAppsOverride,
    this.definitionLoader,
  });

  final String query;
  final List<InstalledDictionaryApp>? installedAppsOverride;
  final Future<DictionaryLookupResult?> Function(String query)? definitionLoader;

  static Future<void> show(
    BuildContext context, {
    required String query,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => DictionaryLookupSheet(query: query),
    );
  }

  @override
  State<DictionaryLookupSheet> createState() => _DictionaryLookupSheetState();
}

class _DictionaryLookupSheetState extends State<DictionaryLookupSheet> {
  DictionaryLookupResult? _definition;
  List<InstalledDictionaryApp> _installedApps = const [];
  bool _loadingDef = true;
  bool _loadingApps = true;

  String get _cleanQuery => TextLookupService.cleanQuery(widget.query);

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final appsFuture = widget.installedAppsOverride != null
        ? Future.value(widget.installedAppsOverride!)
        : TextLookupService.getInstalledDictionaryApps();
    final defFuture = widget.definitionLoader != null
        ? widget.definitionLoader!(_cleanQuery)
        : TextLookupService.fetchOnlineDefinition(_cleanQuery);

    final apps = await appsFuture;
    if (mounted) {
      setState(() {
        _installedApps = apps;
        _loadingApps = false;
      });
    }

    final def = await defFuture;
    if (mounted) {
      setState(() {
        _definition = def;
        _loadingDef = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final query = _cleanQuery;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _definition?.word ?? query,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (_definition?.phonetic != null &&
                          _definition!.phonetic!.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            _definition!.phonetic!,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.primary,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Copy',
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: query));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Copied to clipboard'),
                        duration: Duration(seconds: 1),
                      ),
                    );
                  },
                  icon: const Icon(Icons.copy_rounded, size: 20),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // 1. Inline Definition Card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
              child: _loadingDef
                  ? const Row(
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: 10),
                        Text('Looking up definition…'),
                      ],
                    )
                  : (_definition != null && _definition!.definitions.isNotEmpty)
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (var i = 0;
                                i < _definition!.definitions.length;
                                i++)
                              Padding(
                                padding: EdgeInsets.only(
                                  bottom:
                                      i + 1 < _definition!.definitions.length
                                          ? 8
                                          : 0,
                                ),
                                child: Text(
                                  '${i + 1}. ${_definition!.definitions[i]}',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    height: 1.4,
                                  ),
                                ),
                              ),
                          ],
                        )
                      : Text(
                          query.contains(' ')
                              ? 'Choose an installed dictionary app or online lookup below for this phrase.'
                              : 'No inline definition available offline. Use a dictionary app on your device or look up online below.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
            ),

            const SizedBox(height: 18),

            // 2. Installed Dictionary & Lookup Apps on Device
            Row(
              children: [
                Icon(
                  Icons.menu_book_rounded,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'Dictionary Apps on Device',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_loadingApps)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: LinearProgressIndicator(minHeight: 2),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final app in _installedApps)
                    ActionChip(
                      key: ValueKey('installed_dict_${app.packageName}'),
                      avatar: const Icon(Icons.book_outlined, size: 17),
                      label: Text(app.label),
                      onPressed: () async {
                        Navigator.of(context).pop();
                        final ok =
                            await TextLookupService.openInInstalledDictionary(
                          app,
                          query,
                        );
                        if (!ok) {
                          await TextLookupService.shareToDeviceApps(query);
                        }
                      },
                    ),
                  ActionChip(
                    key: const ValueKey('share_to_device_app_button'),
                    avatar: const Icon(Icons.share_rounded, size: 17),
                    label: Text(
                      _installedApps.isEmpty
                          ? 'Open / Share to Installed App…'
                          : 'Other App…',
                    ),
                    onPressed: () {
                      Navigator.of(context).pop();
                      TextLookupService.shareToDeviceApps(query);
                    },
                  ),
                ],
              ),

            const SizedBox(height: 18),

            // 3. Look Up Elsewhere (Online)
            Row(
              children: [
                Icon(
                  Icons.public_rounded,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'Look Up Elsewhere',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ActionChip(
                  key: const ValueKey('dict_lookup_wiktionary'),
                  avatar: const Icon(Icons.auto_stories_outlined, size: 17),
                  label: const Text('Wiktionary'),
                  onPressed: () {
                    Navigator.of(context).pop();
                    TextLookupService.launchLookup(
                      TextLookupService.dictionaryUri(query),
                    );
                  },
                ),
                ActionChip(
                  key: const ValueKey('dict_lookup_wikipedia'),
                  avatar: const Icon(Icons.travel_explore_rounded, size: 17),
                  label: const Text('Wikipedia'),
                  onPressed: () {
                    Navigator.of(context).pop();
                    TextLookupService.launchLookup(
                      TextLookupService.wikipediaUri(query),
                    );
                  },
                ),
                ActionChip(
                  key: const ValueKey('dict_lookup_translate'),
                  avatar: const Icon(Icons.translate_rounded, size: 17),
                  label: const Text('Google Translate'),
                  onPressed: () {
                    Navigator.of(context).pop();
                    TextLookupService.launchLookup(
                      TextLookupService.translateUri(query),
                    );
                  },
                ),
                ActionChip(
                  key: const ValueKey('dict_lookup_web'),
                  avatar: const Icon(Icons.search_rounded, size: 17),
                  label: const Text('Web Search'),
                  onPressed: () {
                    Navigator.of(context).pop();
                    TextLookupService.launchLookup(
                      TextLookupService.webSearchUri(query),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
