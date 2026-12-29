import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../models/tts_autoscroll_models.dart';

enum TtsPlaybackState { idle, playing, paused }

/// Minimal abstraction over `FlutterTts` so unit and widget tests can run
/// deterministically without native OS speech synthesizers.
abstract class TtsEngineAdapter {
  void setCompletionHandler(VoidCallback onComplete);
  Future<void> configure({
    required double speechRate,
    required double pitch,
    required String language,
    String? voiceName,
  });
  Future<List<String>> getLanguages();
  Future<List<Map<String, String>>> getVoices();
  Future<void> speak(String text);
  Future<void> stop();
  Future<void> dispose();
}

class FlutterTtsAdapter implements TtsEngineAdapter {
  FlutterTtsAdapter() : _tts = FlutterTts();

  final FlutterTts _tts;

  @override
  void setCompletionHandler(VoidCallback onComplete) {
    _tts.setCompletionHandler(onComplete);
  }

  @override
  Future<void> configure({
    required double speechRate,
    required double pitch,
    required String language,
    String? voiceName,
  }) async {
    try {
      await _tts.setSpeechRate(speechRate);
      await _tts.setPitch(pitch);
      await _tts.setLanguage(language);
      if (voiceName != null && voiceName.isNotEmpty) {
        await _tts.setVoice({'name': voiceName, 'locale': language});
      }
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
        await _tts.setSharedInstance(true);
        await _tts.setIosAudioCategory(
          IosTextToSpeechAudioCategory.playback,
          [
            IosTextToSpeechAudioCategoryOptions.allowBluetooth,
            IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
            IosTextToSpeechAudioCategoryOptions.mixWithOthers,
          ],
          IosTextToSpeechAudioMode.spokenAudio,
        );
      }
    } catch (_) {}
  }

  @override
  Future<List<String>> getLanguages() async {
    try {
      final raw = await _tts.getLanguages;
      if (raw is List) {
        return raw.map((e) => e.toString()).toSet().toList()..sort();
      }
    } catch (_) {}
    return const ['en-US', 'en-GB'];
  }

  @override
  Future<List<Map<String, String>>> getVoices() async {
    try {
      final raw = await _tts.getVoices;
      if (raw is List) {
        return [
          for (final item in raw.whereType<Map>())
            {
              'name': (item['name'] ?? '').toString(),
              'locale': (item['locale'] ?? '').toString(),
            },
        ];
      }
    } catch (_) {}
    return const [];
  }

  @override
  Future<void> speak(String text) async {
    try {
      await _tts.speak(text);
    } catch (_) {}
  }

  @override
  Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }

  @override
  Future<void> dispose() => stop();
}

/// Manages Read Aloud sentence queue, synchronized sentence highlighting,
/// automatic page turning, sleep timer, and pronunciation rules.
class ReaderTtsController extends ChangeNotifier {
  ReaderTtsController({
    TtsEngineAdapter? adapter,
    TtsSettings initialSettings = const TtsSettings(),
  })  : _adapter = adapter ?? FlutterTtsAdapter(),
        _settings = initialSettings {
    _adapter.setCompletionHandler(_onSentenceCompleted);
  }

  final TtsEngineAdapter _adapter;
  TtsSettings _settings;

  TtsPlaybackState _state = TtsPlaybackState.idle;
  List<String> _sentences = const [];
  int _sentenceIndex = 0;

  List<String> _availableLanguages = const ['en-US', 'en-GB'];
  List<Map<String, String>> _availableVoices = const [];

  Timer? _sleepTimer;
  Timer? _sleepTickTimer;
  int _sleepSecondsRemaining = 0;

  /// Callback invoked when all sentences on the current page finish speaking.
  /// Returns the sentences of the next page (or empty list to stop).
  Future<List<String>> Function()? onRequestNextPageSentences;

  TtsSettings get settings => _settings;
  TtsPlaybackState get state => _state;
  bool get isPlaying => _state == TtsPlaybackState.playing;
  bool get isActive => _state != TtsPlaybackState.idle;
  int get sentenceIndex => _sentenceIndex;
  int get totalSentences => _sentences.length;
  List<String> get availableLanguages => _availableLanguages;
  List<Map<String, String>> get availableVoices => _availableVoices;
  int get sleepSecondsRemaining => _sleepSecondsRemaining;

  String? get currentSentence {
    if (_state == TtsPlaybackState.idle ||
        _sentenceIndex < 0 ||
        _sentenceIndex >= _sentences.length) {
      return null;
    }
    return _sentences[_sentenceIndex];
  }

  Future<void> loadSystemVoices() async {
    _availableLanguages = await _adapter.getLanguages();
    _availableVoices = await _adapter.getVoices();
    notifyListeners();
  }

  Future<void> updateSettings(TtsSettings next) async {
    final timerChanged = next.sleepTimerMinutes != _settings.sleepTimerMinutes;
    _settings = next;
    await _adapter.configure(
      speechRate: next.speechRate,
      pitch: next.pitch,
      language: next.language,
      voiceName: next.voiceName,
    );
    if (timerChanged && isActive) {
      _armSleepTimer();
    }
    notifyListeners();
  }

  Future<void> startReadingSentences(
    List<String> sentences, {
    int startIndex = 0,
  }) async {
    if (sentences.isEmpty) return;
    _sentences = List<String>.unmodifiable(sentences);
    _sentenceIndex = startIndex.clamp(0, _sentences.length - 1);
    _state = TtsPlaybackState.playing;
    await _adapter.configure(
      speechRate: _settings.speechRate,
      pitch: _settings.pitch,
      language: _settings.language,
      voiceName: _settings.voiceName,
    );
    _armSleepTimer();
    notifyListeners();
    await _speakCurrent();
  }

  Future<void> pause() async {
    if (_state != TtsPlaybackState.playing) return;
    _state = TtsPlaybackState.paused;
    await _adapter.stop();
    notifyListeners();
  }

  Future<void> resume() async {
    if (_state != TtsPlaybackState.paused) return;
    _state = TtsPlaybackState.playing;
    notifyListeners();
    await _speakCurrent();
  }

  Future<void> stop() async {
    _cancelSleepTimer();
    _state = TtsPlaybackState.idle;
    _sentences = const [];
    _sentenceIndex = 0;
    await _adapter.stop();
    notifyListeners();
  }

  Future<void> skipNextSentence() async {
    if (!isActive || _sentences.isEmpty) return;
    await _adapter.stop();
    if (_sentenceIndex + 1 < _sentences.length) {
      _sentenceIndex++;
      notifyListeners();
      if (isPlaying) await _speakCurrent();
    } else {
      await _advanceToNextPage();
    }
  }

  Future<void> skipPrevSentence() async {
    if (!isActive || _sentences.isEmpty) return;
    await _adapter.stop();
    if (_sentenceIndex > 0) {
      _sentenceIndex--;
      notifyListeners();
      if (isPlaying) await _speakCurrent();
    }
  }

  void _armSleepTimer() {
    _cancelSleepTimer();
    final mins = _settings.sleepTimerMinutes;
    if (mins <= 0) return;
    _sleepSecondsRemaining = mins * 60;
    _sleepTimer = Timer(Duration(minutes: mins), () {
      stop();
    });
    _sleepTickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_sleepSecondsRemaining > 0) {
        _sleepSecondsRemaining--;
        notifyListeners();
      }
    });
  }

  void _cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepTickTimer?.cancel();
    _sleepTickTimer = null;
    _sleepSecondsRemaining = 0;
  }

  Future<void> _speakCurrent() async {
    final raw = currentSentence;
    if (raw == null || _state != TtsPlaybackState.playing) return;
    final spoken = TtsTextProcessor.applyPronunciationRules(
      raw,
      _settings.pronunciationRules,
    );
    await _adapter.speak(spoken);
  }

  Future<void> _onSentenceCompleted() async {
    if (_state != TtsPlaybackState.playing) return;
    if (_sentenceIndex + 1 < _sentences.length) {
      _sentenceIndex++;
      notifyListeners();
      await _speakCurrent();
    } else {
      await _advanceToNextPage();
    }
  }

  Future<void> _advanceToNextPage() async {
    final provider = onRequestNextPageSentences;
    if (provider == null) {
      await stop();
      return;
    }
    final nextSentences = await provider();
    if (_state != TtsPlaybackState.playing) return;
    if (nextSentences.isEmpty) {
      await stop();
      return;
    }
    _sentences = List<String>.unmodifiable(nextSentences);
    _sentenceIndex = 0;
    notifyListeners();
    await _speakCurrent();
  }

  @override
  void dispose() {
    _cancelSleepTimer();
    _adapter.dispose();
    super.dispose();
  }
}
