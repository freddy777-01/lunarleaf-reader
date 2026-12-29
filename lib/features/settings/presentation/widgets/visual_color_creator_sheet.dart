import 'package:flutter/material.dart';

import '../../../../core/theme/theme.dart';

/// Modal bottom sheet allowing users to visually create or edit a [CustomAppTheme]
/// using a 2D Saturation/Value color canvas, a rainbow Hue slider, and a base
/// surface selector (Light, Midnight, AMOLED) — with no hexadecimal input needed.
class VisualColorCreatorSheet extends StatefulWidget {
  const VisualColorCreatorSheet({
    super.key,
    this.existingTheme,
    required this.defaultName,
  });

  final CustomAppTheme? existingTheme;
  final String defaultName;

  static Future<CustomAppTheme?> show(
    BuildContext context, {
    CustomAppTheme? existingTheme,
    required String defaultName,
  }) {
    return showModalBottomSheet<CustomAppTheme>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => VisualColorCreatorSheet(
        existingTheme: existingTheme,
        defaultName: defaultName,
      ),
    );
  }

  @override
  State<VisualColorCreatorSheet> createState() =>
      _VisualColorCreatorSheetState();
}

class _VisualColorCreatorSheetState extends State<VisualColorCreatorSheet> {
  late final TextEditingController _nameController;
  late HSVColor _hsv;
  late AppThemeModeOption _baseMode;

  static const _surfaceModes = [
    AppThemeModeOption.light,
    AppThemeModeOption.dark,
    AppThemeModeOption.amoled,
  ];

  @override
  void initState() {
    super.initState();
    final existing = widget.existingTheme;
    _nameController = TextEditingController(text: existing?.name ?? '');
    _hsv = HSVColor.fromColor(existing?.primaryColor ?? const Color(0xFF14B8A6));
    _baseMode = existing?.baseMode ?? AppThemeModeOption.dark;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Color get _selectedColor => _hsv.toColor();

  void _save() {
    final trimmed = _nameController.text.trim();
    final finalName = trimmed.isEmpty ? widget.defaultName : trimmed;
    final now = DateTime.now();
    final id = widget.existingTheme?.id ??
        'custom_${now.microsecondsSinceEpoch}';

    Navigator.of(context).pop(
      CustomAppTheme(
        id: id,
        name: finalName,
        primaryColor: _selectedColor,
        baseMode: _baseMode,
        createdAt: widget.existingTheme?.createdAt ?? now,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.existingTheme == null
                  ? 'Create Custom Theme'
                  : 'Edit Custom Theme',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Drag on the color canvas and hue bar to craft your own color.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),

            // Live mini theme preview
            _LiveCreatorPreview(
              name: _nameController.text.trim().isEmpty
                  ? widget.defaultName
                  : _nameController.text.trim(),
              accentColor: _selectedColor,
              baseMode: _baseMode,
            ),

            const SizedBox(height: 16),

            // 2D Saturation x Value Color Canvas
            _SaturationValueCanvas(
              key: const ValueKey('visual_color_canvas'),
              hsv: _hsv,
              onChanged: (next) => setState(() => _hsv = next),
            ),

            const SizedBox(height: 14),

            // Rainbow Hue Slider
            _HueSpectrumBar(
              key: const ValueKey('visual_hue_bar'),
              hue: _hsv.hue,
              onChanged: (hue) => setState(() => _hsv = _hsv.withHue(hue)),
            ),

            const SizedBox(height: 16),

            // Base Surface Mode
            Text(
              'Base Surface',
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final mode in _surfaceModes) ...[
                  Expanded(
                    child: _SurfaceModeChip(
                      mode: mode,
                      selected: _baseMode == mode,
                      accentColor: _selectedColor,
                      onTap: () => setState(() => _baseMode = mode),
                    ),
                  ),
                  if (mode != _surfaceModes.last) const SizedBox(width: 8),
                ],
              ],
            ),

            const SizedBox(height: 16),

            // Theme Name field
            TextField(
              key: const ValueKey('custom_theme_name_field'),
              controller: _nameController,
              textCapitalization: TextCapitalization.words,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Theme Name',
                hintText: widget.defaultName,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                isDense: true,
              ),
            ),

            const SizedBox(height: 18),

            // Actions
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
                  child: FilledButton.icon(
                    key: const ValueKey('save_custom_theme_button'),
                    style: FilledButton.styleFrom(
                      backgroundColor: _selectedColor,
                      foregroundColor: _foregroundOn(_selectedColor),
                    ),
                    onPressed: _save,
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: Text(
                      widget.existingTheme == null
                          ? 'Save & Apply Theme'
                          : 'Update Theme',
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static Color _foregroundOn(Color background) {
    return ThemeData.estimateBrightnessForColor(background) == Brightness.dark
        ? Colors.white
        : const Color(0xFF1A1408);
  }
}

class _LiveCreatorPreview extends StatelessWidget {
  const _LiveCreatorPreview({
    required this.name,
    required this.accentColor,
    required this.baseMode,
  });

  final String name;
  final Color accentColor;
  final AppThemeModeOption baseMode;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, muted, border) = switch (baseMode) {
      AppThemeModeOption.light => (
          BrandPalette.warmPaperBg,
          BrandPalette.midnightIndigo,
          const Color(0xFF64748B),
          const Color(0xFFE2E8F0),
        ),
      AppThemeModeOption.amoled => (
          BrandPalette.amoledBlack,
          BrandPalette.warmIvory,
          const Color(0xFF94A3B8),
          const Color(0xFF262626),
        ),
      _ => (
          BrandPalette.midnightIndigo,
          BrandPalette.warmIvory,
          const Color(0xFF94A3B8),
          const Color(0xFF334155),
        ),
    };

    final onAccent =
        ThemeData.estimateBrightnessForColor(accentColor) == Brightness.dark
            ? Colors.white
            : const Color(0xFF1A1408);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: accentColor,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.auto_stories_rounded, color: onAccent, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: fg,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${baseMode.label} surface · Custom Theme',
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: accentColor,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'Read',
              style: TextStyle(
                color: onAccent,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SaturationValueCanvas extends StatelessWidget {
  const _SaturationValueCanvas({
    super.key,
    required this.hsv,
    required this.onChanged,
  });

  final HSVColor hsv;
  final ValueChanged<HSVColor> onChanged;

  void _updateFromLocalPosition(Offset localPos, Size size) {
    final s = (localPos.dx / size.width).clamp(0.0, 1.0);
    final v = (1.0 - (localPos.dy / size.height)).clamp(0.0, 1.0);
    onChanged(hsv.withSaturation(s).withValue(v));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        const height = 165.0;
        final size = Size(width, height);
        final thumbX = (hsv.saturation * width).clamp(0.0, width);
        final thumbY = ((1.0 - hsv.value) * height).clamp(0.0, height);

        return GestureDetector(
          onTapDown: (d) => _updateFromLocalPosition(d.localPosition, size),
          onPanDown: (d) => _updateFromLocalPosition(d.localPosition, size),
          onPanUpdate: (d) => _updateFromLocalPosition(d.localPosition, size),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: width,
              height: height,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  CustomPaint(
                    size: size,
                    painter: _SaturationValuePainter(hue: hsv.hue),
                  ),
                  Positioned(
                    left: thumbX - 12,
                    top: thumbY - 12,
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: hsv.toColor(),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 3),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x66000000),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SaturationValuePainter extends CustomPainter {
  const _SaturationValuePainter({required this.hue});

  final double hue;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final pureHue = HSVColor.fromAHSV(1.0, hue, 1.0, 1.0).toColor();

    final satGradient = LinearGradient(
      colors: [Colors.white, pureHue],
    );
    canvas.drawRect(rect, Paint()..shader = satGradient.createShader(rect));

    const valGradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Colors.transparent, Colors.black],
    );
    canvas.drawRect(rect, Paint()..shader = valGradient.createShader(rect));
  }

  @override
  bool shouldRepaint(covariant _SaturationValuePainter oldDelegate) =>
      oldDelegate.hue != hue;
}

class _HueSpectrumBar extends StatelessWidget {
  const _HueSpectrumBar({
    super.key,
    required this.hue,
    required this.onChanged,
  });

  final double hue;
  final ValueChanged<double> onChanged;

  static const _spectrumColors = [
    Color(0xFFFF0000),
    Color(0xFFFFFF00),
    Color(0xFF00FF00),
    Color(0xFF00FFFF),
    Color(0xFF0000FF),
    Color(0xFFFF00FF),
    Color(0xFFFF0000),
  ];

  void _updateHue(double dx, double width) {
    final ratio = (dx / width).clamp(0.0, 1.0);
    onChanged(ratio * 360.0);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        const height = 28.0;
        final thumbX = ((hue / 360.0) * width).clamp(12.0, width - 12.0);
        final pureHueColor = HSVColor.fromAHSV(1.0, hue, 1.0, 1.0).toColor();

        return GestureDetector(
          onTapDown: (d) => _updateHue(d.localPosition.dx, width),
          onPanDown: (d) => _updateHue(d.localPosition.dx, width),
          onPanUpdate: (d) => _updateHue(d.localPosition.dx, width),
          child: SizedBox(
            width: width,
            height: height,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Container(
                  height: 16,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    gradient: const LinearGradient(colors: _spectrumColors),
                  ),
                ),
                Positioned(
                  left: thumbX - 12,
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: pureHueColor,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 3),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x55000000),
                          blurRadius: 5,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SurfaceModeChip extends StatelessWidget {
  const _SurfaceModeChip({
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
    final surfaceSwatch = switch (mode) {
      AppThemeModeOption.light => BrandPalette.warmPaperBg,
      AppThemeModeOption.amoled => BrandPalette.amoledBlack,
      _ => BrandPalette.midnightIndigo,
    };

    return InkWell(
      key: ValueKey('creator_surface_${mode.id}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: selected
              ? accentColor.withValues(alpha: 0.14)
              : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
          border: Border.all(
            color: selected
                ? accentColor
                : theme.colorScheme.outlineVariant.withValues(alpha: 0.55),
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: surfaceSwatch,
                shape: BoxShape.circle,
                border: Border.all(
                  color: theme.colorScheme.outline.withValues(alpha: 0.6),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                mode.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
