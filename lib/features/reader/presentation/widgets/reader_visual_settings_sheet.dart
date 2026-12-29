import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../../core/models/reader_theme_preset.dart';
import '../../models/reader_settings.dart';
import 'custom_reader_theme_dialog.dart';

/// Moon+ Reader-inspired 3-tab Visual Options sheet:
/// 1) Typography & Custom Fonts
/// 2) Layout, Margins, Page-Turn Animations & Mini Status Bar
/// 3) Themes, Paper Textures, Blue-Light Filter & Theme Import/Export
class ReaderVisualSettingsSheet extends StatefulWidget {
  const ReaderVisualSettingsSheet({
    super.key,
    required this.settings,
    required this.themes,
    required this.onSettingsChanged,
    required this.onThemeSelected,
    required this.onCustomThemeSaved,
    required this.onCustomThemeDeleted,
  });

  final ReaderSettings settings;
  final List<ReaderThemePreset> themes;
  final ValueChanged<ReaderSettings> onSettingsChanged;
  final ValueChanged<ReaderThemePreset> onThemeSelected;
  final Future<void> Function(ReaderThemePreset preset) onCustomThemeSaved;
  final Future<void> Function(String presetId) onCustomThemeDeleted;

  @override
  State<ReaderVisualSettingsSheet> createState() =>
      _ReaderVisualSettingsSheetState();
}

class _ReaderVisualSettingsSheetState extends State<ReaderVisualSettingsSheet> {
  late ReaderSettings _settings;
  late List<ReaderThemePreset> _themes;

  @override
  void initState() {
    super.initState();
    _settings = widget.settings;
    _themes = List<ReaderThemePreset>.from(widget.themes);
  }

  void _update(ReaderSettings next) {
    setState(() => _settings = next);
    widget.onSettingsChanged(next);
  }

  Future<void> _importCustomFont() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['ttf', 'otf'],
    );
    final srcPath = result?.files.single.path;
    if (srcPath == null) return;

    final familyName = p
        .basenameWithoutExtension(srcPath)
        .replaceAll(RegExp(r'[_\-]+'), ' ')
        .trim();
    final docs = await getApplicationDocumentsDirectory();
    final fontsDir = Directory(p.join(docs.path, 'fonts'));
    if (!await fontsDir.exists()) await fontsDir.create(recursive: true);

    final destPath = p.join(fontsDir.path, p.basename(srcPath));
    await File(srcPath).copy(destPath);
    await CustomFontRegistry.registerFontFile(
      familyName: familyName,
      filePath: destPath,
    );

    final updatedFonts = Map<String, String>.from(_settings.customFontPaths)
      ..[familyName] = destPath;
    _update(
      _settings.copyWith(
        customFontPaths: updatedFonts,
        fontFamily: familyName,
      ),
    );
  }

  Future<void> _createOrEditTheme({ReaderThemePreset? existing}) async {
    final created = await CustomReaderThemeDialog.show(
      context,
      existing: existing,
      defaultName: 'Custom Reading ${_themes.where((t) => !t.isBuiltIn).length + 1}',
    );
    if (created == null) return;
    await widget.onCustomThemeSaved(created);
    setState(() {
      final idx = _themes.indexWhere((t) => t.id == created.id);
      if (idx >= 0) {
        _themes[idx] = created;
      } else {
        _themes.add(created);
      }
    });
    widget.onThemeSelected(created);
    _update(_settings.copyWith(activeThemeId: created.id));
  }

  Future<void> _exportActiveThemeJson() async {
    final active = _themes.firstWhere(
      (t) => t.id == _settings.activeThemeId,
      orElse: () => _themes.first,
    );
    final jsonStr = const JsonEncoder.withIndent('  ').convert({
      'name': active.name,
      'isDark': active.isDark,
      'backgroundColor': active.backgroundColor,
      'textColor': active.textColor,
      'linkColor': active.linkColor,
      'blueLightFilter': _settings.blueLightFilter,
    });
    await Clipboard.setData(ClipboardData(text: jsonStr));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Copied "${active.name}" theme JSON to clipboard')),
    );
  }

  Future<void> _importThemeJson() async {
    final ctrl = TextEditingController();
    final imported = await showDialog<ReaderThemePreset>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import Theme JSON'),
        content: TextField(
          controller: ctrl,
          maxLines: 6,
          decoration: const InputDecoration(
            hintText: '{"name":"My Theme","backgroundColor":4294309365,...}',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              try {
                final map = jsonDecode(ctrl.text.trim()) as Map<String, dynamic>;
                final now = DateTime.now();
                final preset = ReaderThemePreset(
                  id: 'imported_${now.microsecondsSinceEpoch}',
                  name: (map['name'] as String?)?.trim().isNotEmpty == true
                      ? map['name'] as String
                      : 'Imported Theme',
                  isBuiltIn: false,
                  isDark: (map['isDark'] as bool?) ?? false,
                  backgroundColor: map['backgroundColor'] as int,
                  textColor: map['textColor'] as int,
                  linkColor: (map['linkColor'] as int?) ?? 0xFFF59E0B,
                  createdAt: now,
                  updatedAt: now,
                );
                Navigator.of(ctx).pop(preset);
              } catch (_) {
                Navigator.of(ctx).pop();
              }
            },
            child: const Text('Import'),
          ),
        ],
      ),
    );
    if (imported != null) {
      await widget.onCustomThemeSaved(imported);
      if (!mounted) return;
      setState(() => _themes.add(imported));
      widget.onThemeSelected(imported);
      _update(_settings.copyWith(activeThemeId: imported.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      maxChildSize: 0.92,
      builder: (_, scrollCtrl) => DefaultTabController(
        length: 3,
        child: Column(
          children: [
            const TabBar(
              tabs: [
                Tab(icon: Icon(Icons.text_fields_rounded), text: 'Typography'),
                Tab(icon: Icon(Icons.auto_stories_outlined), text: 'Layout'),
                Tab(icon: Icon(Icons.palette_outlined), text: 'Themes'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _buildTypographyTab(scrollCtrl),
                  _buildLayoutTab(scrollCtrl),
                  _buildThemesTab(scrollCtrl),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTypographyTab(ScrollController scrollCtrl) {
    return ListView(
      controller: scrollCtrl,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Font Family', style: TextStyle(fontWeight: FontWeight.w700)),
            TextButton.icon(
              onPressed: _importCustomFont,
              icon: const Icon(Icons.upload_file_outlined, size: 18),
              label: const Text('Import .ttf / .otf'),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final family in _settings.allAvailableFonts)
              ChoiceChip(
                label: Text(family),
                selected: _settings.fontFamily == family,
                onSelected: (_) => _update(_settings.copyWith(fontFamily: family)),
              ),
          ],
        ),
        const SizedBox(height: 14),
        _SliderControl(
          label: 'Font Size',
          valueLabel: '${_settings.fontSize.round()} pt',
          value: _settings.fontSize,
          min: 12,
          max: 34,
          divisions: 22,
          onChanged: (v) => _update(_settings.copyWith(fontSize: v)),
        ),
        _SliderControl(
          label: 'Boldness',
          valueLabel: 'W${(_settings.fontWeightIndex + 1) * 100}',
          value: _settings.fontWeightIndex.toDouble(),
          min: 0,
          max: 6,
          divisions: 6,
          onChanged: (v) =>
              _update(_settings.copyWith(fontWeightIndex: v.round())),
        ),
        _SliderControl(
          label: 'Line Spacing',
          valueLabel: _settings.lineHeight.toStringAsFixed(2),
          value: _settings.lineHeight,
          min: 1.1,
          max: 2.4,
          divisions: 26,
          onChanged: (v) => _update(_settings.copyWith(lineHeight: v)),
        ),
        _SliderControl(
          label: 'Paragraph Gap',
          valueLabel: '${_settings.paragraphSpacing.round()} px',
          value: _settings.paragraphSpacing,
          min: 0,
          max: 32,
          divisions: 16,
          onChanged: (v) => _update(_settings.copyWith(paragraphSpacing: v)),
        ),
        _SliderControl(
          label: 'First-Line Indent',
          valueLabel: '${_settings.firstLineIndent.round()} px',
          value: _settings.firstLineIndent,
          min: 0,
          max: 40,
          divisions: 8,
          onChanged: (v) => _update(_settings.copyWith(firstLineIndent: v)),
        ),
        _SliderControl(
          label: 'Letter Spacing',
          valueLabel: _settings.letterSpacing.toStringAsFixed(1),
          value: _settings.letterSpacing,
          min: -1.0,
          max: 4.0,
          divisions: 25,
          onChanged: (v) => _update(_settings.copyWith(letterSpacing: v)),
        ),
        _SliderControl(
          label: 'Word Spacing',
          valueLabel: _settings.wordSpacing.toStringAsFixed(1),
          value: _settings.wordSpacing,
          min: -2.0,
          max: 8.0,
          divisions: 20,
          onChanged: (v) => _update(_settings.copyWith(wordSpacing: v)),
        ),
        const SizedBox(height: 10),
        const Text('Text Alignment', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        SegmentedButton<ReaderTextAlignment>(
          segments: [
            for (final align in ReaderTextAlignment.values)
              ButtonSegment(value: align, label: Text(align.label)),
          ],
          selected: {_settings.textAlign},
          onSelectionChanged: (set) =>
              _update(_settings.copyWith(textAlign: set.first)),
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Italic Text'),
          value: _settings.italic,
          onChanged: (v) => _update(_settings.copyWith(italic: v)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Soft Hyphenation'),
          subtitle: const Text('Breaks long words smoothly in justified lines'),
          value: _settings.hyphenation,
          onChanged: (v) => _update(_settings.copyWith(hyphenation: v)),
        ),
      ],
    );
  }

  Widget _buildLayoutTab(ScrollController scrollCtrl) {
    return ListView(
      controller: scrollCtrl,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      children: [
        const Text('Reading Mode', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        SegmentedButton<ReaderScrollMode>(
          segments: const [
            ButtonSegment(
              value: ReaderScrollMode.paginated,
              icon: Icon(Icons.auto_stories_outlined),
              label: Text('Paginated'),
            ),
            ButtonSegment(
              value: ReaderScrollMode.verticalScroll,
              icon: Icon(Icons.swap_vert_rounded),
              label: Text('Vertical Scroll'),
            ),
          ],
          selected: {_settings.scrollMode},
          onSelectionChanged: (set) =>
              _update(_settings.copyWith(scrollMode: set.first)),
        ),
        const SizedBox(height: 14),
        const Text('Page-Turn Animation',
            style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final anim in PageTurnAnimation.values)
              ChoiceChip(
                key: ValueKey('page_turn_${anim.id}'),
                label: Text(anim.label),
                selected: _settings.pageTurnAnimation == anim,
                onSelected: (_) => _update(
                  _settings.copyWith(
                    scrollMode: ReaderScrollMode.paginated,
                    pageTurnAnimation: anim,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        SegmentedButton<PageTurnSpeed>(
          segments: [
            for (final s in PageTurnSpeed.values)
              ButtonSegment(value: s, label: Text('Speed: ${s.label}')),
          ],
          selected: {_settings.pageTurnSpeed},
          onSelectionChanged: (set) =>
              _update(_settings.copyWith(pageTurnSpeed: set.first)),
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Dual-Page Landscape Spread'),
          subtitle: const Text('Two columns side-by-side in landscape/tablets'),
          value: _settings.dualPageInLandscape,
          onChanged: (v) => _update(_settings.copyWith(dualPageInLandscape: v)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Immersive Fullscreen'),
          subtitle: const Text('Hide system status & navigation bars while reading'),
          value: _settings.immersiveFullscreen,
          onChanged: (v) => _update(_settings.copyWith(immersiveFullscreen: v)),
        ),
        const SizedBox(height: 8),
        const Text('Orientation Lock',
            style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        SegmentedButton<ReaderOrientationLock>(
          segments: [
            for (final o in ReaderOrientationLock.values)
              ButtonSegment(value: o, label: Text(o.label)),
          ],
          selected: {_settings.orientationLock},
          onSelectionChanged: (set) =>
              _update(_settings.copyWith(orientationLock: set.first)),
        ),
        const Divider(height: 28),
        const Text('Independent Margins',
            style: TextStyle(fontWeight: FontWeight.w700)),
        _SliderControl(
          label: 'Left',
          valueLabel: '${_settings.marginLeft.round()} px',
          value: _settings.marginLeft,
          min: 8,
          max: 56,
          divisions: 24,
          onChanged: (v) => _update(_settings.copyWith(marginLeft: v)),
        ),
        _SliderControl(
          label: 'Right',
          valueLabel: '${_settings.marginRight.round()} px',
          value: _settings.marginRight,
          min: 8,
          max: 56,
          divisions: 24,
          onChanged: (v) => _update(_settings.copyWith(marginRight: v)),
        ),
        _SliderControl(
          label: 'Top',
          valueLabel: '${_settings.marginTop.round()} px',
          value: _settings.marginTop,
          min: 8,
          max: 56,
          divisions: 24,
          onChanged: (v) => _update(_settings.copyWith(marginTop: v)),
        ),
        _SliderControl(
          label: 'Bottom',
          valueLabel: '${_settings.marginBottom.round()} px',
          value: _settings.marginBottom,
          min: 8,
          max: 56,
          divisions: 24,
          onChanged: (v) => _update(_settings.copyWith(marginBottom: v)),
        ),
        const Divider(height: 28),
        const Text('Mini Status Bar',
            style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        SegmentedButton<MiniBarPosition>(
          segments: [
            for (final pos in MiniBarPosition.values)
              ButtonSegment(value: pos, label: Text(pos.label)),
          ],
          selected: {_settings.miniBarPosition},
          onSelectionChanged: (set) =>
              _update(_settings.copyWith(miniBarPosition: set.first)),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            FilterChip(
              label: const Text('Chapter'),
              selected: _settings.showChapterTitle,
              onSelected: (v) => _update(_settings.copyWith(showChapterTitle: v)),
            ),
            FilterChip(
              label: const Text('Pages'),
              selected: _settings.showPageCount,
              onSelected: (v) => _update(_settings.copyWith(showPageCount: v)),
            ),
            FilterChip(
              label: const Text('Book %'),
              selected: _settings.showBookPercent,
              onSelected: (v) => _update(_settings.copyWith(showBookPercent: v)),
            ),
            FilterChip(
              label: const Text('Time Left'),
              selected: _settings.showTimeLeft,
              onSelected: (v) => _update(_settings.copyWith(showTimeLeft: v)),
            ),
            FilterChip(
              label: const Text('Clock'),
              selected: _settings.showClock,
              onSelected: (v) => _update(_settings.copyWith(showClock: v)),
            ),
            FilterChip(
              label: const Text('Progress Line'),
              selected: _settings.showProgressBar,
              onSelected: (v) => _update(_settings.copyWith(showProgressBar: v)),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildThemesTab(ScrollController scrollCtrl) {
    return ListView(
      controller: scrollCtrl,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Reading Themes',
                style: TextStyle(fontWeight: FontWeight.w700)),
            FilledButton.tonalIcon(
              key: const ValueKey('new_reader_theme_button'),
              onPressed: () => _createOrEditTheme(),
              icon: const Icon(Icons.add, size: 16),
              label: const Text('New Theme'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final preset in _themes)
              InputChip(
                selected: _settings.activeThemeId == preset.id,
                avatar: CircleAvatar(
                  backgroundColor: Color(preset.backgroundColor),
                  child: Text(
                    'Aa',
                    style: TextStyle(
                      color: Color(preset.textColor),
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                label: Text(preset.name),
                onPressed: () {
                  widget.onThemeSelected(preset);
                  _update(
                    _settings.copyWith(
                      activeThemeId: preset.id,
                      lastDayThemeId:
                          preset.isDark ? _settings.lastDayThemeId : preset.id,
                      lastNightThemeId:
                          preset.isDark ? preset.id : _settings.lastNightThemeId,
                    ),
                  );
                },
                onDeleted: preset.isBuiltIn
                    ? null
                    : () async {
                        await widget.onCustomThemeDeleted(preset.id);
                        setState(() {
                          _themes.removeWhere((t) => t.id == preset.id);
                        });
                      },
              ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: _exportActiveThemeJson,
              icon: const Icon(Icons.copy_outlined, size: 16),
              label: const Text('Export JSON'),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: _importThemeJson,
              icon: const Icon(Icons.download_outlined, size: 16),
              label: const Text('Import JSON'),
            ),
          ],
        ),
        const Divider(height: 28),
        const Text('Paper Background Texture',
            style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final tex in PaperTextureType.values)
              ChoiceChip(
                label: Text(tex.label),
                selected: _settings.paperTexture == tex,
                onSelected: (_) =>
                    _update(_settings.copyWith(paperTexture: tex)),
              ),
          ],
        ),
        const Divider(height: 28),
        _SliderControl(
          label: 'Blue-Light Filter',
          valueLabel: '${(_settings.blueLightFilter * 100).round()}%',
          value: _settings.blueLightFilter,
          min: 0.0,
          max: 0.95,
          divisions: 19,
          onChanged: (v) => _update(_settings.copyWith(blueLightFilter: v)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Auto Night Schedule (21:00 – 07:00)'),
          subtitle: const Text('Automatically switches to your Night theme at bedtime'),
          value: _settings.autoNightSchedule,
          onChanged: (v) => _update(_settings.copyWith(autoNightSchedule: v)),
        ),
      ],
    );
  }
}

class _SliderControl extends StatelessWidget {
  const _SliderControl({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 112,
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 52,
          child: Text(
            valueLabel,
            textAlign: TextAlign.end,
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ),
      ],
    );
  }
}
