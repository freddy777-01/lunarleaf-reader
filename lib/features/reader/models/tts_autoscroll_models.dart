/// Moon+ Reader's 5 signature Auto-Scroll modes.
enum AutoScrollMode {
  rollingBlind('rolling_blind', 'Rolling Blind'),
  pixelSmooth('pixel_smooth', 'Smooth Pixel'),
  byLine('by_line', 'By Line'),
  byPage('by_page', 'By Page'),
  autoFlip('auto_flip', 'Auto-Flip');

  const AutoScrollMode(this.id, this.label);
  final String id;
  final String label;

  static AutoScrollMode fromId(String? id) => AutoScrollMode.values.firstWhere(
        (m) => m.id == id,
        orElse: () => AutoScrollMode.rollingBlind,
      );
}

class AutoScrollSettings {
  const AutoScrollSettings({
    this.mode = AutoScrollMode.rollingBlind,
    this.speed = 4.0,
  });

  static const String storageKey = 'reader_autoscroll_settings_v1';

  final AutoScrollMode mode;

  /// Speed scale from `1.0` (slowest) to `10.0` (fastest).
  final double speed;

  AutoScrollSettings copyWith({
    AutoScrollMode? mode,
    double? speed,
  }) =>
      AutoScrollSettings(
        mode: mode ?? this.mode,
        speed: (speed ?? this.speed).clamp(1.0, 10.0),
      );

  Map<String, Object?> toJson() => {
        'mode': mode.id,
        'speed': speed,
      };

  factory AutoScrollSettings.fromJson(Map<String, Object?> json) =>
      AutoScrollSettings(
        mode: AutoScrollMode.fromId(json['mode'] as String?),
        speed: (json['speed'] as num?)?.toDouble().clamp(1.0, 10.0) ?? 4.0,
      );
}

/// Custom word or regex pronunciation rule applied before TTS speaks a sentence.
class TtsPronunciationRule {
  const TtsPronunciationRule({
    required this.id,
    required this.pattern,
    required this.replacement,
    this.isRegex = false,
    this.caseSensitive = false,
    this.enabled = true,
  });

  final String id;
  final String pattern;
  final String replacement;
  final bool isRegex;
  final bool caseSensitive;
  final bool enabled;

  TtsPronunciationRule copyWith({
    String? pattern,
    String? replacement,
    bool? isRegex,
    bool? caseSensitive,
    bool? enabled,
  }) =>
      TtsPronunciationRule(
        id: id,
        pattern: pattern ?? this.pattern,
        replacement: replacement ?? this.replacement,
        isRegex: isRegex ?? this.isRegex,
        caseSensitive: caseSensitive ?? this.caseSensitive,
        enabled: enabled ?? this.enabled,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'pattern': pattern,
        'replacement': replacement,
        'isRegex': isRegex,
        'caseSensitive': caseSensitive,
        'enabled': enabled,
      };

  factory TtsPronunciationRule.fromJson(Map<String, Object?> json) =>
      TtsPronunciationRule(
        id: json['id']! as String,
        pattern: (json['pattern'] as String?) ?? '',
        replacement: (json['replacement'] as String?) ?? '',
        isRegex: (json['isRegex'] as bool?) ?? false,
        caseSensitive: (json['caseSensitive'] as bool?) ?? false,
        enabled: (json['enabled'] as bool?) ?? true,
      );
}

class TtsSettings {
  const TtsSettings({
    this.speechRate = 0.5,
    this.pitch = 1.0,
    this.language = 'en-US',
    this.voiceName,
    this.shakeToSpeak = false,
    this.headsetControls = true,
    this.sleepTimerMinutes = 0,
    this.stopAtEndOfChapter = false,
    this.pronunciationRules = const [],
  });

  static const String storageKey = 'reader_tts_settings_v1';

  /// FlutterTts speech rate (0.1 = slow, 0.5 = normal, 1.0 = fast).
  final double speechRate;
  final double pitch;
  final String language;
  final String? voiceName;
  final bool shakeToSpeak;
  final bool headsetControls;
  final int sleepTimerMinutes;
  final bool stopAtEndOfChapter;
  final List<TtsPronunciationRule> pronunciationRules;

  TtsSettings copyWith({
    double? speechRate,
    double? pitch,
    String? language,
    String? voiceName,
    bool clearVoiceName = false,
    bool? shakeToSpeak,
    bool? headsetControls,
    int? sleepTimerMinutes,
    bool? stopAtEndOfChapter,
    List<TtsPronunciationRule>? pronunciationRules,
  }) =>
      TtsSettings(
        speechRate: (speechRate ?? this.speechRate).clamp(0.15, 1.0),
        pitch: (pitch ?? this.pitch).clamp(0.5, 2.0),
        language: language ?? this.language,
        voiceName: clearVoiceName ? null : (voiceName ?? this.voiceName),
        shakeToSpeak: shakeToSpeak ?? this.shakeToSpeak,
        headsetControls: headsetControls ?? this.headsetControls,
        sleepTimerMinutes: sleepTimerMinutes ?? this.sleepTimerMinutes,
        stopAtEndOfChapter: stopAtEndOfChapter ?? this.stopAtEndOfChapter,
        pronunciationRules: pronunciationRules ?? this.pronunciationRules,
      );

  Map<String, Object?> toJson() => {
        'speechRate': speechRate,
        'pitch': pitch,
        'language': language,
        'voiceName': voiceName,
        'shakeToSpeak': shakeToSpeak,
        'headsetControls': headsetControls,
        'sleepTimerMinutes': sleepTimerMinutes,
        'stopAtEndOfChapter': stopAtEndOfChapter,
        'pronunciationRules': [
          for (final r in pronunciationRules) r.toJson(),
        ],
      };

  factory TtsSettings.fromJson(Map<String, Object?> json) {
    final rawRules = json['pronunciationRules'];
    final rules = <TtsPronunciationRule>[];
    if (rawRules is List) {
      for (final item in rawRules.whereType<Map>()) {
        rules.add(
          TtsPronunciationRule.fromJson(
            item.map((k, v) => MapEntry(k.toString(), v)),
          ),
        );
      }
    }
    return TtsSettings(
      speechRate: (json['speechRate'] as num?)?.toDouble().clamp(0.15, 1.0) ??
          0.5,
      pitch: (json['pitch'] as num?)?.toDouble().clamp(0.5, 2.0) ?? 1.0,
      language: (json['language'] as String?) ?? 'en-US',
      voiceName: json['voiceName'] as String?,
      shakeToSpeak: (json['shakeToSpeak'] as bool?) ?? false,
      headsetControls: (json['headsetControls'] as bool?) ?? true,
      sleepTimerMinutes: (json['sleepTimerMinutes'] as int?) ?? 0,
      stopAtEndOfChapter: (json['stopAtEndOfChapter'] as bool?) ?? false,
      pronunciationRules: rules,
    );
  }
}

/// Pure-Dart sentence splitter and pronunciation rule transformer for TTS.
abstract final class TtsTextProcessor {
  static List<String> splitIntoSentences(String text) {
    final normalized = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.isEmpty) return const [];

    // Split on sentence-ending punctuation while keeping common abbreviations
    // like Dr., Mr., Mrs., Ms., Prof., St., Jr., Sr. intact.
    final raw = normalized.split(
      RegExp(
        r'(?<!\b(?:Dr|Mr|Mrs|Ms|Prof|Sr|Jr|St|vs|etc|e\.g|i\.e)\.)(?<=[.!?。！？])\s+',
        caseSensitive: false,
      ),
    );
    final sentences = <String>[];
    for (final s in raw) {
      final trimmed = s.trim();
      if (trimmed.isNotEmpty) sentences.add(trimmed);
    }
    return sentences;
  }

  static String applyPronunciationRules(
    String sentence,
    List<TtsPronunciationRule> rules,
  ) {
    var result = sentence;
    for (final rule in rules) {
      if (!rule.enabled || rule.pattern.isEmpty) continue;
      try {
        final regex = rule.isRegex
            ? RegExp(rule.pattern, caseSensitive: rule.caseSensitive)
            : RegExp(
                RegExp.escape(rule.pattern),
                caseSensitive: rule.caseSensitive,
              );
        result = result.replaceAll(regex, rule.replacement);
      } catch (_) {
        // Ignore malformed user regex gracefully.
      }
    }
    return result;
  }
}
