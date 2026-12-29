import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../../core/models/reader_theme_preset.dart';

/// Visual Custom Reading Theme Builder (no raw hex required) allowing users to
/// craft Background, Text, and Link colors plus an optional texture image.
class CustomReaderThemeDialog extends StatefulWidget {
  const CustomReaderThemeDialog({
    super.key,
    this.existing,
    required this.defaultName,
  });

  final ReaderThemePreset? existing;
  final String defaultName;

  static Future<ReaderThemePreset?> show(
    BuildContext context, {
    ReaderThemePreset? existing,
    required String defaultName,
  }) {
    return showModalBottomSheet<ReaderThemePreset>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => CustomReaderThemeDialog(
        existing: existing,
        defaultName: defaultName,
      ),
    );
  }

  @override
  State<CustomReaderThemeDialog> createState() =>
      _CustomReaderThemeDialogState();
}

enum _ColorTarget { background, text, link }

class _CustomReaderThemeDialogState extends State<CustomReaderThemeDialog> {
  late final TextEditingController _nameCtrl;
  late Color _bgColor;
  late Color _textColor;
  late Color _linkColor;
  String? _bgImagePath;
  _ColorTarget _target = _ColorTarget.background;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    _nameCtrl = TextEditingController(text: ex?.name ?? '');
    _bgColor = Color(ex?.backgroundColor ?? 0xFFF5EFE0);
    _textColor = Color(ex?.textColor ?? 0xFF2B241B);
    _linkColor = Color(ex?.linkColor ?? 0xFFB45309);
    _bgImagePath = ex?.backgroundImagePath;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Color get _activeColor => switch (_target) {
        _ColorTarget.background => _bgColor,
        _ColorTarget.text => _textColor,
        _ColorTarget.link => _linkColor,
      };

  void _setActiveColor(Color c) {
    setState(() {
      switch (_target) {
        case _ColorTarget.background:
          _bgColor = c;
        case _ColorTarget.text:
          _textColor = c;
        case _ColorTarget.link:
          _linkColor = c;
      }
    });
  }

  Future<void> _pickBackgroundImage() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.image);
    final srcPath = res?.files.single.path;
    if (srcPath == null) return;
    final docs = await getApplicationDocumentsDirectory();
    final bgDir = Directory(p.join(docs.path, 'reader_backgrounds'));
    if (!await bgDir.exists()) await bgDir.create(recursive: true);
    final dest = File(
      p.join(
        bgDir.path,
        'bg_${DateTime.now().microsecondsSinceEpoch}${p.extension(srcPath)}',
      ),
    );
    await File(srcPath).copy(dest.path);
    if (!mounted) return;
    setState(() => _bgImagePath = dest.path);
  }

  void _save() {
    final now = DateTime.now();
    final name = _nameCtrl.text.trim().isEmpty
        ? widget.defaultName
        : _nameCtrl.text.trim();
    final isDark =
        ThemeData.estimateBrightnessForColor(_bgColor) == Brightness.dark;

    Navigator.of(context).pop(
      ReaderThemePreset(
        id: widget.existing?.id ?? 'custom_rt_${now.microsecondsSinceEpoch}',
        name: name,
        isBuiltIn: false,
        isDark: isDark,
        backgroundColor: _bgColor.toARGB32(),
        textColor: _textColor.toARGB32(),
        linkColor: _linkColor.toARGB32(),
        backgroundImagePath: _bgImagePath,
        createdAt: widget.existing?.createdAt ?? now,
        updatedAt: now,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hsl = HSLColor.fromColor(_activeColor);
    final bottom = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.existing == null
                  ? 'Create Reading Theme'
                  : 'Edit Reading Theme',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 12),

            // Live reading sample card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: _bgColor,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Chapter I — Moonlit Pages',
                    style: TextStyle(
                      color: _textColor,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text.rich(
                    TextSpan(
                      style: TextStyle(
                        color: _textColor,
                        fontSize: 13.5,
                        height: 1.5,
                      ),
                      children: [
                        const TextSpan(
                          text:
                              'Quietly turning pages under a gentle lamp, every margin and ',
                        ),
                        TextSpan(
                          text: 'footnote link',
                          style: TextStyle(
                            color: _linkColor,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                        const TextSpan(text: ' feels effortless to read.'),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),

            // Target color tabs
            SegmentedButton<_ColorTarget>(
              segments: [
                ButtonSegment(
                  value: _ColorTarget.background,
                  label: const Text('Paper'),
                  icon: _ColorDot(_bgColor),
                ),
                ButtonSegment(
                  value: _ColorTarget.text,
                  label: const Text('Ink'),
                  icon: _ColorDot(_textColor),
                ),
                ButtonSegment(
                  value: _ColorTarget.link,
                  label: const Text('Links'),
                  icon: _ColorDot(_linkColor),
                ),
              ],
              selected: {_target},
              onSelectionChanged: (set) => setState(() => _target = set.first),
            ),

            const SizedBox(height: 12),

            // Visual HSL sliders
            _LabeledSlider(
              label: 'Hue',
              value: hsl.hue,
              min: 0,
              max: 360,
              activeColor: HSLColor.fromAHSL(1, hsl.hue, 0.85, 0.5).toColor(),
              onChanged: (v) => _setActiveColor(hsl.withHue(v).toColor()),
            ),
            _LabeledSlider(
              label: 'Saturation',
              value: hsl.saturation,
              min: 0,
              max: 1,
              activeColor: _activeColor,
              onChanged: (v) =>
                  _setActiveColor(hsl.withSaturation(v).toColor()),
            ),
            _LabeledSlider(
              label: 'Lightness',
              value: hsl.lightness,
              min: 0,
              max: 1,
              activeColor: _activeColor,
              onChanged: (v) => _setActiveColor(hsl.withLightness(v).toColor()),
            ),

            const SizedBox(height: 8),

            // Background image picker row
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: _pickBackgroundImage,
                  icon: const Icon(Icons.image_outlined, size: 18),
                  label: Text(
                    _bgImagePath == null
                        ? 'Add Texture Image'
                        : 'Change Image',
                  ),
                ),
                if (_bgImagePath != null) ...[
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () => setState(() => _bgImagePath = null),
                    child: const Text('Remove'),
                  ),
                ],
              ],
            ),

            const SizedBox(height: 12),

            TextField(
              key: const ValueKey('custom_reader_theme_name_field'),
              controller: _nameCtrl,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'Theme Name',
                hintText: widget.defaultName,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),

            const SizedBox(height: 16),

            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    key: const ValueKey('save_custom_reader_theme_button'),
                    onPressed: _save,
                    child: const Text('Save Theme'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot(this.color);
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(
          color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.6),
        ),
      ),
    );
  }
}

class _LabeledSlider extends StatelessWidget {
  const _LabeledSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.activeColor,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final Color activeColor;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 76,
          child: Text(label, style: Theme.of(context).textTheme.labelMedium),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            activeColor: activeColor,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
