import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/database/database.dart';
import '../../../../core/models/models.dart';
import '../../services/text_lookup_service.dart';
import 'dictionary_lookup_sheet.dart';
import 'quote_card_sheet.dart';

abstract final class HighlightPalette {
  static const List<(String name, int colorValue)> colors = [
    ('Yellow', 0xFFFDE047),
    ('Green', 0xFF86EFAC),
    ('Blue', 0xFF93C5FD),
    ('Pink', 0xFFF9A8D4),
    ('Purple', 0xFFD8B4FE),
  ];
}

class TextHighlightResult {
  const TextHighlightResult({
    this.highlight,
    this.deleted = false,
  });

  final Highlight? highlight;
  final bool deleted;
}

/// Interactive sheet for highlighting selected text with 5 colors & 4 styles,
/// adjusting the selected range with native draggable selection pointers +
/// quick word/sentence expand controls, attaching a note, looking up via
/// Dictionary/Wikipedia/Translate/Custom URL, or generating a Quote Card image.
class TextActionSheet extends StatefulWidget {
  const TextActionSheet({
    super.key,
    required this.book,
    required this.selectedText,
    required this.chapterIndex,
    required this.chapterTitle,
    required this.pageNumber,
    this.existingHighlight,
    this.contextText,
  });

  final Book book;
  final String selectedText;
  final int chapterIndex;
  final String chapterTitle;
  final int pageNumber;
  final Highlight? existingHighlight;

  /// Optional surrounding chapter/page text used to let the user expand or
  /// trim the highlighted selection with draggable pointers & word controls.
  final String? contextText;

  static Future<TextHighlightResult?> show(
    BuildContext context, {
    required Book book,
    required String selectedText,
    required int chapterIndex,
    required String chapterTitle,
    required int pageNumber,
    Highlight? existingHighlight,
    String? contextText,
  }) {
    return showModalBottomSheet<TextHighlightResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => TextActionSheet(
        book: book,
        selectedText: selectedText,
        chapterIndex: chapterIndex,
        chapterTitle: chapterTitle,
        pageNumber: pageNumber,
        existingHighlight: existingHighlight,
        contextText: contextText,
      ),
    );
  }

  @override
  State<TextActionSheet> createState() => _TextActionSheetState();
}

class _TextActionSheetState extends State<TextActionSheet> {
  late final TextEditingController _noteCtrl;
  TextEditingController? _selectionCtrl;
  final FocusNode _selectionFocusNode = FocusNode();

  late String _selectedText;
  late int _selectedColor;
  late HighlightStyle _selectedStyle;
  String _customTemplate = TextLookupService.defaultCustomTemplate;

  bool _adjustingSelection = false;
  bool _canAdjustSelection = false;
  String _windowText = '';
  int _selStart = 0;
  int _selEnd = 0;
  bool _syncingController = false;

  @override
  void initState() {
    super.initState();
    final ex = widget.existingHighlight;
    _selectedText = widget.selectedText.trim();
    _noteCtrl = TextEditingController(text: ex?.note ?? '');
    _selectedColor = ex?.colorValue ?? HighlightPalette.colors.first.$2;
    _selectedStyle = ex?.style ?? HighlightStyle.highlight;
    _initSelectionWindow();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadCustomTemplate());
  }

  void _initSelectionWindow() {
    final full = widget.contextText;
    if (full == null || full.trim().isEmpty || _selectedText.isEmpty) {
      _canAdjustSelection = false;
      return;
    }

    final idx = full.toLowerCase().indexOf(_selectedText.toLowerCase());
    if (idx < 0) {
      _canAdjustSelection = false;
      return;
    }

    // Extract a clean readable window (~320 chars before/after) snapped to word edges.
    var winStart = (idx - 320).clamp(0, full.length);
    if (winStart > 0) {
      final nextSpace = full.indexOf(RegExp(r'\s'), winStart);
      if (nextSpace >= 0 && nextSpace < idx) {
        winStart = nextSpace + 1;
      }
    }
    var winEnd = (idx + _selectedText.length + 320).clamp(0, full.length);
    if (winEnd < full.length) {
      final prevSpace = full.lastIndexOf(RegExp(r'\s'), winEnd);
      if (prevSpace > idx + _selectedText.length) {
        winEnd = prevSpace;
      }
    }

    _windowText = full.substring(winStart, winEnd);
    _selStart = (idx - winStart).clamp(0, _windowText.length);
    _selEnd = (_selStart + _selectedText.length).clamp(_selStart, _windowText.length);
    _canAdjustSelection = true;

    final ctrl = TextEditingController(text: _windowText);
    ctrl.selection = TextSelection(baseOffset: _selStart, extentOffset: _selEnd);
    ctrl.addListener(_onSelectionControllerChanged);
    _selectionCtrl = ctrl;
  }

  void _onSelectionControllerChanged() {
    if (_syncingController) return;
    final ctrl = _selectionCtrl;
    if (ctrl == null) return;
    final sel = ctrl.selection;
    if (!sel.isValid || sel.isCollapsed) return;
    final start = sel.start.clamp(0, _windowText.length);
    final end = sel.end.clamp(start, _windowText.length);
    final candidate = _windowText.substring(start, end).trim();
    if (candidate.isEmpty) return;
    if (start != _selStart || end != _selEnd || candidate != _selectedText) {
      setState(() {
        _selStart = start;
        _selEnd = end;
        _selectedText = candidate;
      });
    }
  }

  void _applySelectionBounds(int nextStart, int nextEnd) {
    final start = nextStart.clamp(0, _windowText.length);
    final end = nextEnd.clamp(start, _windowText.length);
    final candidate = _windowText.substring(start, end).trim();
    if (candidate.isEmpty) return;

    _syncingController = true;
    setState(() {
      _selStart = start;
      _selEnd = end;
      _selectedText = candidate;
    });
    _selectionCtrl?.selection = TextSelection(
      baseOffset: start,
      extentOffset: end,
    );
    _syncingController = false;
  }

  void _expandStartByWord() {
    if (_selStart <= 0) return;
    var i = _selStart - 1;
    while (i > 0 && _isWhitespace(_windowText[i])) {
      i--;
    }
    while (i > 0 && !_isWhitespace(_windowText[i - 1])) {
      i--;
    }
    _applySelectionBounds(i, _selEnd);
  }

  void _trimStartByWord() {
    if (_selStart >= _selEnd) return;
    var i = _selStart;
    while (i < _selEnd && !_isWhitespace(_windowText[i])) {
      i++;
    }
    while (i < _selEnd && _isWhitespace(_windowText[i])) {
      i++;
    }
    if (i < _selEnd) {
      _applySelectionBounds(i, _selEnd);
    }
  }

  void _trimEndByWord() {
    if (_selEnd <= _selStart) return;
    var i = _selEnd - 1;
    while (i > _selStart && _isWhitespace(_windowText[i])) {
      i--;
    }
    while (i > _selStart && !_isWhitespace(_windowText[i])) {
      i--;
    }
    while (i > _selStart && _isWhitespace(_windowText[i])) {
      i--;
    }
    if (i >= _selStart) {
      _applySelectionBounds(_selStart, i + 1);
    }
  }

  void _expandEndByWord() {
    if (_selEnd >= _windowText.length) return;
    var i = _selEnd;
    while (i < _windowText.length && _isWhitespace(_windowText[i])) {
      i++;
    }
    while (i < _windowText.length && !_isWhitespace(_windowText[i])) {
      i++;
    }
    _applySelectionBounds(_selStart, i);
  }

  void _expandToSentence() {
    const terminators = '.!?。！？\n';
    var start = _selStart;
    while (start > 0 && !terminators.contains(_windowText[start - 1])) {
      start--;
    }
    while (start < _windowText.length && _isWhitespace(_windowText[start])) {
      start++;
    }

    var end = _selEnd;
    while (end < _windowText.length && !terminators.contains(_windowText[end])) {
      end++;
    }
    if (end < _windowText.length && _windowText[end] != '\n') {
      end++;
    }
    if (end > start) {
      _applySelectionBounds(start, end);
    }
  }

  static bool _isWhitespace(String ch) =>
      ch == ' ' || ch == '\n' || ch == '\r' || ch == '\t';

  void _toggleAdjustSelection() {
    setState(() => _adjustingSelection = !_adjustingSelection);
    if (_adjustingSelection) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _selectionFocusNode.requestFocus();
        _syncingController = true;
        _selectionCtrl?.selection = TextSelection(
          baseOffset: _selStart,
          extentOffset: _selEnd,
        );
        _syncingController = false;
      });
    } else {
      _selectionFocusNode.unfocus();
    }
  }

  @override
  void dispose() {
    _selectionCtrl?.removeListener(_onSelectionControllerChanged);
    _selectionCtrl?.dispose();
    _selectionFocusNode.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadCustomTemplate() async {
    final db = AppDatabaseScope.maybeOf(context);
    final saved = await db?.settings.getString(
      TextLookupService.customTemplateSettingKey,
    );
    if (saved != null && saved.isNotEmpty && mounted) {
      setState(() => _customTemplate = saved);
    }
  }

  void _save() {
    final now = DateTime.now();
    final ex = widget.existingHighlight;
    final noteText = _noteCtrl.text.trim();
    final highlight = Highlight(
      id: ex?.id ?? 'hl_${now.microsecondsSinceEpoch}',
      bookId: widget.book.id,
      chapterIndex: widget.chapterIndex,
      chapterTitle: widget.chapterTitle,
      pageNumber: widget.pageNumber,
      selectedText: _selectedText.trim(),
      note: noteText.isEmpty ? null : noteText,
      colorValue: _selectedColor,
      style: _selectedStyle,
      createdAt: ex?.createdAt ?? now,
      updatedAt: now,
    );
    Navigator.of(context).pop(TextHighlightResult(highlight: highlight));
  }

  Future<void> _showDictionaryPopup() async {
    await DictionaryLookupSheet.show(context, query: _selectedText);
  }

  Future<void> _configureAndLaunchCustomLookup() async {
    final ctrl = TextEditingController(text: _customTemplate);
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Custom Lookup URL'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'URL template using {query}',
            hintText: 'https://en.wiktionary.org/wiki/{query}',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Save & Open'),
          ),
        ],
      ),
    );
    if (action != null && action.isNotEmpty) {
      _customTemplate = action;
      if (mounted) {
        final db = AppDatabaseScope.maybeOf(context);
        await db?.settings.setString(
          TextLookupService.customTemplateSettingKey,
          action,
        );
      }
      await TextLookupService.launchLookup(
        TextLookupService.customTemplateUri(action, _selectedText),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    final wordCount = _selectedText
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .length;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Selected quote snippet + Adjust Selection Pointers button
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Color(_selectedColor).withValues(alpha: 0.22),
                borderRadius: BorderRadius.circular(12),
                border: Border(
                  left: BorderSide(color: Color(_selectedColor), width: 4),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _selectedText,
                    maxLines: _adjustingSelection ? 6 : 4,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
                  ),
                  if (_canAdjustSelection) ...[
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '$wordCount ${wordCount == 1 ? 'word' : 'words'} selected',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        FilledButton.tonalIcon(
                          key: const ValueKey('adjust_selection_toggle_button'),
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                          ),
                          onPressed: _toggleAdjustSelection,
                          icon: Icon(
                            _adjustingSelection
                                ? Icons.check_rounded
                                : Icons.open_in_full_rounded,
                            size: 16,
                          ),
                          label: Text(
                            _adjustingSelection ? 'Done Adjusting' : 'Adjust Range',
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),

            // Interactive Selection Pointer Editor (draggable OS teardrop handles + quick word/sentence expanders)
            if (_adjustingSelection && _selectionCtrl != null) ...[
              const SizedBox(height: 12),
              Container(
                key: const ValueKey('selection_pointer_panel'),
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: theme.colorScheme.primary.withValues(alpha: 0.45),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.touch_app_rounded,
                          size: 16,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Drag the selection pointers or use buttons to expand / trim text',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Theme(
                      data: theme.copyWith(
                        textSelectionTheme: TextSelectionThemeData(
                          selectionColor:
                              Color(_selectedColor).withValues(alpha: 0.50),
                          selectionHandleColor: theme.colorScheme.primary,
                        ),
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 168),
                        child: SingleChildScrollView(
                          child: TextField(
                            key: const ValueKey('selection_pointer_text_field'),
                            controller: _selectionCtrl,
                            focusNode: _selectionFocusNode,
                            readOnly: true,
                            showCursor: false,
                            enableInteractiveSelection: true,
                            maxLines: null,
                            contextMenuBuilder: (_, _) =>
                                const SizedBox.shrink(),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              height: 1.55,
                            ),
                            decoration: const InputDecoration(
                              isDense: true,
                              border: InputBorder.none,
                              contentPadding: EdgeInsets.symmetric(vertical: 4),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const Divider(height: 16),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        OutlinedButton.icon(
                          key: const ValueKey('expand_selection_start_button'),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          onPressed: _selStart > 0 ? _expandStartByWord : null,
                          icon: const Icon(Icons.chevron_left_rounded, size: 17),
                          label: const Text('Start -Word'),
                        ),
                        OutlinedButton.icon(
                          key: const ValueKey('trim_selection_start_button'),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          onPressed: _selStart < _selEnd ? _trimStartByWord : null,
                          icon: const Icon(Icons.chevron_right_rounded, size: 17),
                          label: const Text('Start +Word'),
                        ),
                        OutlinedButton.icon(
                          key: const ValueKey('trim_selection_end_button'),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          onPressed: _selEnd > _selStart ? _trimEndByWord : null,
                          icon: const Icon(Icons.chevron_left_rounded, size: 17),
                          label: const Text('End -Word'),
                        ),
                        OutlinedButton.icon(
                          key: const ValueKey('expand_selection_end_button'),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          onPressed:
                              _selEnd < _windowText.length ? _expandEndByWord : null,
                          icon: const Icon(Icons.chevron_right_rounded, size: 17),
                          label: const Text('End +Word'),
                        ),
                        ActionChip(
                          key: const ValueKey('expand_selection_sentence_button'),
                          visualDensity: VisualDensity.compact,
                          avatar: const Icon(Icons.short_text_rounded, size: 15),
                          label: const Text('Full Sentence'),
                          onPressed: _expandToSentence,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 14),

            // 5 Highlight Color dots
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Highlight Color',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Row(
                  children: [
                    for (final (name, value) in HighlightPalette.colors)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: InkWell(
                          key: ValueKey('hl_color_${name.toLowerCase()}'),
                          onTap: () => setState(() => _selectedColor = value),
                          customBorder: const CircleBorder(),
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: Color(value),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: _selectedColor == value
                                    ? theme.colorScheme.onSurface
                                    : Colors.black26,
                                width: _selectedColor == value ? 2.5 : 1,
                              ),
                            ),
                            child: _selectedColor == value
                                ? const Icon(Icons.check,
                                    size: 16, color: Colors.black87)
                                : null,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),

            const SizedBox(height: 12),

            // 4 Decoration styles
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final style in HighlightStyle.values)
                  ChoiceChip(
                    key: ValueKey('hl_style_${style.name}'),
                    label: Text(_styleLabel(style)),
                    selected: _selectedStyle == style,
                    onSelected: (_) => setState(() => _selectedStyle = style),
                  ),
              ],
            ),

            const SizedBox(height: 12),

            // Note field
            TextField(
              key: const ValueKey('highlight_note_input'),
              controller: _noteCtrl,
              maxLines: 3,
              minLines: 1,
              decoration: const InputDecoration(
                labelText: 'Add a note (optional)',
                hintText: 'Write your thoughts about this passage...',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),

            const SizedBox(height: 14),

            // Instant Lookup & Share actions
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Copy'),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: _selectedText));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Copied to clipboard')),
                    );
                  },
                ),
                ActionChip(
                  key: const ValueKey('lookup_dictionary_chip'),
                  avatar: const Icon(Icons.menu_book_outlined, size: 16),
                  label: const Text('Dictionary'),
                  onPressed: _showDictionaryPopup,
                ),
                ActionChip(
                  avatar: const Icon(Icons.public_rounded, size: 16),
                  label: const Text('Wikipedia'),
                  onPressed: () => TextLookupService.launchLookup(
                    TextLookupService.wikipediaUri(_selectedText),
                  ),
                ),
                ActionChip(
                  avatar: const Icon(Icons.translate_rounded, size: 16),
                  label: const Text('Translate'),
                  onPressed: () => TextLookupService.launchLookup(
                    TextLookupService.translateUri(_selectedText),
                  ),
                ),
                ActionChip(
                  key: const ValueKey('quote_card_action_chip'),
                  avatar: const Icon(Icons.auto_awesome_outlined, size: 16),
                  label: const Text('Quote Card'),
                  onPressed: () => QuoteCardSheet.show(
                    context,
                    quoteText: _selectedText,
                    bookTitle: widget.book.title,
                    author: widget.book.author,
                    note: _noteCtrl.text.trim(),
                  ),
                ),
                ActionChip(
                  avatar: const Icon(Icons.link_rounded, size: 16),
                  label: const Text('Custom URL'),
                  onPressed: _configureAndLaunchCustomLookup,
                ),
              ],
            ),

            const SizedBox(height: 16),

            Row(
              children: [
                if (widget.existingHighlight != null) ...[
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.colorScheme.error,
                    ),
                    onPressed: () => Navigator.of(context).pop(
                      const TextHighlightResult(deleted: true),
                    ),
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text('Delete'),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('save_highlight_button'),
                    onPressed: _save,
                    icon: const Icon(Icons.border_color_rounded, size: 18),
                    label: Text(
                      widget.existingHighlight == null
                          ? 'Save Highlight'
                          : 'Update Highlight',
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

  static String _styleLabel(HighlightStyle style) => switch (style) {
        HighlightStyle.highlight => 'Highlight',
        HighlightStyle.underline => 'Underline',
        HighlightStyle.strikethrough => 'Strikethrough',
        HighlightStyle.squiggly => 'Squiggly',
      };
}
