import 'package:flutter/material.dart';

import '../../models/tts_autoscroll_models.dart';
import '../../services/tts_controller.dart';

/// Compact floating bar shown while TTS Read Aloud is active.
class TtsFloatingMiniBar extends StatelessWidget {
  const TtsFloatingMiniBar({
    super.key,
    required this.controller,
    required this.onOpenStudio,
  });

  final ReaderTtsController controller;
  final VoidCallback onOpenStudio;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final sleepSecs = controller.sleepSecondsRemaining;
        return Material(
          key: const ValueKey('tts_floating_mini_bar'),
          elevation: 6,
          borderRadius: BorderRadius.circular(18),
          color: theme.colorScheme.surface.withValues(alpha: 0.96),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              children: [
                Icon(
                  Icons.headphones_rounded,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 6),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Previous sentence',
                  onPressed: controller.skipPrevSentence,
                  icon: const Icon(Icons.skip_previous_rounded, size: 20),
                ),
                IconButton(
                  key: const ValueKey('tts_play_pause_button'),
                  visualDensity: VisualDensity.compact,
                  tooltip: controller.isPlaying ? 'Pause' : 'Resume',
                  onPressed: controller.isPlaying
                      ? controller.pause
                      : controller.resume,
                  icon: Icon(
                    controller.isPlaying
                        ? Icons.pause_circle_filled_rounded
                        : Icons.play_circle_filled_rounded,
                    size: 28,
                    color: theme.colorScheme.primary,
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Next sentence',
                  onPressed: controller.skipNextSentence,
                  icon: const Icon(Icons.skip_next_rounded, size: 20),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Sentence ${controller.sentenceIndex + 1}/${controller.totalSentences}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (sleepSecs > 0)
                        Text(
                          'Sleep in ${(sleepSecs ~/ 60)}:${(sleepSecs % 60).toString().padLeft(2, '0')}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'TTS settings & pronunciation',
                  visualDensity: VisualDensity.compact,
                  onPressed: onOpenStudio,
                  icon: const Icon(Icons.tune_rounded, size: 19),
                ),
                IconButton(
                  key: const ValueKey('tts_stop_button'),
                  tooltip: 'Stop Read Aloud',
                  visualDensity: VisualDensity.compact,
                  onPressed: controller.stop,
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Full Read Aloud (TTS) Studio bottom sheet:
/// Voice/language, rate/pitch, sleep timer, shake-to-speak, headset controls,
/// and custom Regex/Word Pronunciation Rules dictionary.
class TtsControlsSheet extends StatefulWidget {
  const TtsControlsSheet({
    super.key,
    required this.controller,
    required this.onStartSpeaking,
    required this.onSettingsPersisted,
  });

  final ReaderTtsController controller;
  final VoidCallback onStartSpeaking;
  final Future<void> Function(TtsSettings settings) onSettingsPersisted;

  @override
  State<TtsControlsSheet> createState() => _TtsControlsSheetState();
}

class _TtsControlsSheetState extends State<TtsControlsSheet> {
  Future<void> _update(TtsSettings next) async {
    await widget.controller.updateSettings(next);
    await widget.onSettingsPersisted(next);
  }

  Future<void> _showAddPronunciationRuleDialog() async {
    final created = await showDialog<TtsPronunciationRule>(
      context: context,
      builder: (_) => const _PronunciationRuleDialog(),
    );
    if (created == null) return;
    final nextRules = [...widget.controller.settings.pronunciationRules, created];
    await _update(
      widget.controller.settings.copyWith(pronunciationRules: nextRules),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final s = widget.controller.settings;
        final langs = widget.controller.availableLanguages.contains(s.language)
            ? widget.controller.availableLanguages
            : [s.language, ...widget.controller.availableLanguages];

        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.78,
          maxChildSize: 0.94,
          builder: (_, scrollCtrl) => ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Read Aloud (TTS)',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  FilledButton.icon(
                    key: const ValueKey('tts_studio_start_button'),
                    onPressed: widget.controller.isPlaying
                        ? widget.controller.pause
                        : (widget.controller.isActive
                            ? widget.controller.resume
                            : widget.onStartSpeaking),
                    icon: Icon(
                      widget.controller.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                    ),
                    label: Text(
                      widget.controller.isPlaying
                          ? 'Pause'
                          : (widget.controller.isActive ? 'Resume' : 'Start'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Rate & Pitch
              Row(
                children: [
                  const SizedBox(width: 72, child: Text('Speed')),
                  Expanded(
                    child: Slider(
                      value: s.speechRate,
                      min: 0.15,
                      max: 1.0,
                      divisions: 17,
                      label: '${(s.speechRate * 2).toStringAsFixed(1)}x',
                      onChanged: (v) => _update(s.copyWith(speechRate: v)),
                    ),
                  ),
                  SizedBox(
                    width: 44,
                    child: Text(
                      '${(s.speechRate * 2).toStringAsFixed(1)}x',
                      textAlign: TextAlign.end,
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  const SizedBox(width: 72, child: Text('Pitch')),
                  Expanded(
                    child: Slider(
                      value: s.pitch,
                      min: 0.5,
                      max: 2.0,
                      divisions: 15,
                      label: s.pitch.toStringAsFixed(1),
                      onChanged: (v) => _update(s.copyWith(pitch: v)),
                    ),
                  ),
                  SizedBox(
                    width: 44,
                    child: Text(
                      s.pitch.toStringAsFixed(1),
                      textAlign: TextAlign.end,
                    ),
                  ),
                ],
              ),

              // Language selector
              Row(
                children: [
                  const Expanded(child: Text('Voice Language')),
                  DropdownButton<String>(
                    value: s.language,
                    underline: const SizedBox.shrink(),
                    items: [
                      for (final lang in langs.take(30))
                        DropdownMenuItem(value: lang, child: Text(lang)),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        _update(s.copyWith(language: v, clearVoiceName: true));
                      }
                    },
                  ),
                ],
              ),

              const Divider(height: 24),

              // Sleep Timer
              Text(
                'Sleep Timer',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final mins in const [0, 10, 15, 30, 45, 60])
                    ChoiceChip(
                      label: Text(mins == 0 ? 'Off' : '$mins min'),
                      selected: s.sleepTimerMinutes == mins,
                      onSelected: (_) =>
                          _update(s.copyWith(sleepTimerMinutes: mins)),
                    ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Stop at End of Chapter'),
                value: s.stopAtEndOfChapter,
                onChanged: (v) =>
                    _update(s.copyWith(stopAtEndOfChapter: v)),
              ),

              const Divider(height: 24),

              // Shake & Headset controls
              SwitchListTile(
                key: const ValueKey('tts_shake_switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Shake-to-Speak'),
                subtitle: const Text('Shake your phone to start or pause Read Aloud'),
                value: s.shakeToSpeak,
                onChanged: (v) => _update(s.copyWith(shakeToSpeak: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Bluetooth / Headset Media Controls'),
                subtitle: const Text('Use headset play/pause & next/prev buttons'),
                value: s.headsetControls,
                onChanged: (v) => _update(s.copyWith(headsetControls: v)),
              ),

              const Divider(height: 24),

              // Pronunciation / Regex Replacement Dictionary
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Pronunciation Rules (${s.pronunciationRules.length})',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  TextButton.icon(
                    key: const ValueKey('add_pronunciation_rule_button'),
                    onPressed: _showAddPronunciationRuleDialog,
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Add Rule'),
                  ),
                ],
              ),
              if (s.pronunciationRules.isEmpty)
                Text(
                  'Replace tricky names, abbreviations, or regex patterns before TTS reads them.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                )
              else
                for (final rule in s.pronunciationRules)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading: Checkbox(
                      value: rule.enabled,
                      onChanged: (v) {
                        final updated = [
                          for (final r in s.pronunciationRules)
                            if (r.id == rule.id)
                              r.copyWith(enabled: v ?? true)
                            else
                              r,
                        ];
                        _update(s.copyWith(pronunciationRules: updated));
                      },
                    ),
                    title: Text('${rule.pattern}  →  ${rule.replacement}'),
                    subtitle: Text(rule.isRegex ? 'Regex rule' : 'Word rule'),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline, size: 18),
                      onPressed: () {
                        final updated = s.pronunciationRules
                            .where((r) => r.id != rule.id)
                            .toList();
                        _update(s.copyWith(pronunciationRules: updated));
                      },
                    ),
                  ),
            ],
          ),
        );
      },
    );
  }
}

class _PronunciationRuleDialog extends StatefulWidget {
  const _PronunciationRuleDialog();

  @override
  State<_PronunciationRuleDialog> createState() =>
      _PronunciationRuleDialogState();
}

class _PronunciationRuleDialogState extends State<_PronunciationRuleDialog> {
  final TextEditingController _patternCtrl = TextEditingController();
  final TextEditingController _replacementCtrl = TextEditingController();
  bool _isRegex = false;
  bool _caseSensitive = false;

  @override
  void dispose() {
    _patternCtrl.dispose();
    _replacementCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add Pronunciation Rule'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const ValueKey('pronunciation_pattern_input'),
            controller: _patternCtrl,
            decoration: const InputDecoration(
              labelText: 'Match Word or Regex',
              hintText: 'e.g. Dr. or \\bSQL\\b',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('pronunciation_replacement_input'),
            controller: _replacementCtrl,
            decoration: const InputDecoration(
              labelText: 'Pronounce As',
              hintText: 'e.g. Doctor or Sequel',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 6),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Regular Expression (Regex)'),
            value: _isRegex,
            onChanged: (v) => setState(() => _isRegex = v ?? false),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Case Sensitive'),
            value: _caseSensitive,
            onChanged: (v) => setState(() => _caseSensitive = v ?? false),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('save_pronunciation_rule_button'),
          onPressed: () {
            final pat = _patternCtrl.text.trim();
            if (pat.isEmpty) return;
            Navigator.of(context).pop(
              TtsPronunciationRule(
                id: 'pr_${DateTime.now().microsecondsSinceEpoch}',
                pattern: pat,
                replacement: _replacementCtrl.text.trim(),
                isRegex: _isRegex,
                caseSensitive: _caseSensitive,
              ),
            );
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
