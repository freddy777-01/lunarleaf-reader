import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class _ReflowTheme {
  const _ReflowTheme(this.name, this.bg, this.fg);
  final String name;
  final Color bg;
  final Color fg;
}

/// Reflows extracted PDF page text into customizable, comfortable pages
/// with font scaling, line spacing, Day/Sepia/Green/Night/AMOLED themes,
/// and long-press text highlighting.
class PdfReflowView extends StatefulWidget {
  const PdfReflowView({
    super.key,
    required this.pageNumber,
    required this.totalPages,
    required this.extractedText,
    required this.loading,
    required this.onPrevPage,
    required this.onNextPage,
    this.onTextSelected,
  });

  final int pageNumber;
  final int totalPages;
  final String extractedText;
  final bool loading;
  final VoidCallback? onPrevPage;
  final VoidCallback? onNextPage;
  final ValueChanged<String>? onTextSelected;

  @override
  State<PdfReflowView> createState() => _PdfReflowViewState();
}

class _PdfReflowViewState extends State<PdfReflowView> {
  double _fontSize = 18.0;
  double _lineHeight = 1.6;
  int _themeIdx = 1; // Warm Paper default

  static const _themes = [
    _ReflowTheme('Day', Color(0xFFFFFFFF), Color(0xFF1A1A1A)),
    _ReflowTheme('Sepia', Color(0xFFF4ECD8), Color(0xFF433422)),
    _ReflowTheme('Green', Color(0xFFCDE5CE), Color(0xFF1D3322)),
    _ReflowTheme('Night', Color(0xFF0F172A), Color(0xFFD8DFEA)),
    _ReflowTheme('AMOLED', Color(0xFF000000), Color(0xFFB8C0CC)),
  ];

  @override
  Widget build(BuildContext context) {
    final activeTheme = _themes[_themeIdx];
    final paragraphs = widget.extractedText
        .replaceAll('\r\n', '\n')
        .split(RegExp(r'\n{2,}'))
        .map((p) => p.replaceAll('\n', ' ').replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((p) => p.isNotEmpty)
        .toList();

    return ColoredBox(
      key: const ValueKey('pdf_reflow_view'),
      color: activeTheme.bg,
      child: Column(
        children: [
          // Reflow typography & theme quick bar
          Material(
            color: activeTheme.bg.withValues(alpha: 0.96),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  IconButton(
                    key: const ValueKey('reflow_font_dec'),
                    visualDensity: VisualDensity.compact,
                    color: activeTheme.fg,
                    onPressed: () => setState(
                      () => _fontSize = (_fontSize - 2).clamp(12, 34),
                    ),
                    icon: const Icon(Icons.text_decrease_rounded, size: 19),
                  ),
                  Text(
                    '${_fontSize.round()}pt',
                    style: TextStyle(
                      color: activeTheme.fg,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('reflow_font_inc'),
                    visualDensity: VisualDensity.compact,
                    color: activeTheme.fg,
                    onPressed: () => setState(
                      () => _fontSize = (_fontSize + 2).clamp(12, 34),
                    ),
                    icon: const Icon(Icons.text_increase_rounded, size: 19),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (var i = 0; i < _themes.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: InkWell(
                                key: ValueKey('reflow_theme_${_themes[i].name.toLowerCase()}'),
                                onTap: () => setState(() => _themeIdx = i),
                                customBorder: const CircleBorder(),
                                child: Container(
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    color: _themes[i].bg,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: _themeIdx == i
                                          ? Theme.of(context).colorScheme.primary
                                          : activeTheme.fg.withValues(alpha: 0.35),
                                      width: _themeIdx == i ? 2.4 : 1,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Toggle line spacing',
                    visualDensity: VisualDensity.compact,
                    color: activeTheme.fg,
                    onPressed: () => setState(
                      () => _lineHeight = _lineHeight >= 2.0 ? 1.35 : _lineHeight + 0.25,
                    ),
                    icon: const Icon(Icons.format_line_spacing, size: 18),
                  ),
                ],
              ),
            ),
          ),
          Divider(height: 1, color: activeTheme.fg.withValues(alpha: 0.14)),

          Expanded(
            child: widget.loading
                ? const Center(child: CircularProgressIndicator())
                : paragraphs.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'No selectable text found on page ${widget.pageNumber} '
                            '(it may be a scanned image page).',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: activeTheme.fg),
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(22, 18, 22, 28),
                        itemCount: paragraphs.length + 1,
                        itemBuilder: (_, idx) {
                          if (idx == paragraphs.length) {
                            return Padding(
                              padding: const EdgeInsets.only(top: 18),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: widget.onPrevPage,
                                    icon: const Icon(Icons.chevron_left),
                                    label: const Text('Prev Page'),
                                  ),
                                  FilledButton.icon(
                                    onPressed: widget.onNextPage,
                                    icon: const Icon(Icons.chevron_right),
                                    label: const Text('Next Page'),
                                  ),
                                ],
                              ),
                            );
                          }
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: GestureDetector(
                              behavior: HitTestBehavior.translucent,
                              onLongPress: widget.onTextSelected != null
                                  ? () {
                                      HapticFeedback.selectionClick();
                                      widget.onTextSelected!(paragraphs[idx]);
                                    }
                                  : null,
                              child: Text(
                                paragraphs[idx],
                                textAlign: TextAlign.justify,
                                style: TextStyle(
                                  color: activeTheme.fg,
                                  fontSize: _fontSize,
                                  height: _lineHeight,
                                  fontFamily: 'serif',
                                ),
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
