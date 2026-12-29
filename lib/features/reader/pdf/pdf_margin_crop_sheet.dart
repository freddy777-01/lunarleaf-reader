import 'package:flutter/material.dart';

import 'pdf_pro_models.dart';

/// Interactive PDF margin crop sheet with Smart Auto-Crop and Odd/Even support.
class PdfMarginCropSheet extends StatefulWidget {
  const PdfMarginCropSheet({
    super.key,
    required this.crop,
    required this.onChanged,
    required this.onAutoCrop,
  });

  final PdfMarginCrop crop;
  final ValueChanged<PdfMarginCrop> onChanged;
  final Future<PdfMarginCrop> Function() onAutoCrop;

  @override
  State<PdfMarginCropSheet> createState() => _PdfMarginCropSheetState();
}

class _PdfMarginCropSheetState extends State<PdfMarginCropSheet> {
  late PdfMarginCrop _crop;
  bool _editingEven = false;
  bool _autoCropping = false;

  @override
  void initState() {
    super.initState();
    _crop = widget.crop;
  }

  void _update(PdfMarginCrop next) {
    setState(() => _crop = next);
    widget.onChanged(next);
  }

  Future<void> _runAutoCrop() async {
    setState(() => _autoCropping = true);
    final computed = await widget.onAutoCrop();
    if (!mounted) return;
    setState(() {
      _autoCropping = false;
      _crop = computed;
    });
    widget.onChanged(computed);
  }

  @override
  Widget build(BuildContext context) {
    final l = _editingEven ? _crop.evenLeft : _crop.left;
    final r = _editingEven ? _crop.evenRight : _crop.right;
    final t = _editingEven ? _crop.evenTop : _crop.top;
    final b = _editingEven ? _crop.evenBottom : _crop.bottom;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'PDF Margin Crop',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
                TextButton(
                  onPressed: () => _update(const PdfMarginCrop()),
                  child: const Text('Reset'),
                ),
              ],
            ),
            const SizedBox(height: 10),

            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                key: const ValueKey('pdf_smart_autocrop_button'),
                onPressed: _autoCropping ? null : _runAutoCrop,
                icon: _autoCropping
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.auto_fix_high_rounded),
                label: const Text('Smart Auto-Crop Whitespace'),
              ),
            ),

            const SizedBox(height: 10),

            SwitchListTile(
              key: const ValueKey('pdf_odd_even_crop_switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Separate Odd & Even Page Margins'),
              subtitle: const Text('Ideal for scanned books with inner spine offsets'),
              value: _crop.oddEvenSeparate,
              onChanged: (v) {
                if (!v) _editingEven = false;
                _update(
                  _crop.copyWith(
                    oddEvenSeparate: v,
                    evenLeft: v && _crop.evenLeft == 0 ? _crop.left : null,
                    evenRight: v && _crop.evenRight == 0 ? _crop.right : null,
                    evenTop: v && _crop.evenTop == 0 ? _crop.top : null,
                    evenBottom: v && _crop.evenBottom == 0 ? _crop.bottom : null,
                  ),
                );
              },
            ),

            if (_crop.oddEvenSeparate) ...[
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Odd Pages (1, 3...)')),
                  ButtonSegment(value: true, label: Text('Even Pages (2, 4...)')),
                ],
                selected: {_editingEven},
                onSelectionChanged: (set) =>
                    setState(() => _editingEven = set.first),
              ),
              const SizedBox(height: 8),
            ],

            _CropSlider(
              label: 'Left',
              value: l,
              onChanged: (v) => _update(
                _editingEven ? _crop.copyWith(evenLeft: v) : _crop.copyWith(left: v),
              ),
            ),
            _CropSlider(
              label: 'Right',
              value: r,
              onChanged: (v) => _update(
                _editingEven
                    ? _crop.copyWith(evenRight: v)
                    : _crop.copyWith(right: v),
              ),
            ),
            _CropSlider(
              label: 'Top',
              value: t,
              onChanged: (v) => _update(
                _editingEven ? _crop.copyWith(evenTop: v) : _crop.copyWith(top: v),
              ),
            ),
            _CropSlider(
              label: 'Bottom',
              value: b,
              onChanged: (v) => _update(
                _editingEven
                    ? _crop.copyWith(evenBottom: v)
                    : _crop.copyWith(bottom: v),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CropSlider extends StatelessWidget {
  const _CropSlider({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(width: 62, child: Text(label)),
        Expanded(
          child: Slider(
            value: value.clamp(0.0, 0.30),
            min: 0.0,
            max: 0.30,
            divisions: 30,
            label: '${(value * 100).round()}%',
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 40,
          child: Text(
            '${(value * 100).round()}%',
            textAlign: TextAlign.end,
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ),
      ],
    );
  }
}
