import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

class DictionaryLookupResult {
  const DictionaryLookupResult({
    required this.word,
    this.phonetic,
    required this.definitions,
  });

  final String word;
  final String? phonetic;
  final List<String> definitions;
}

/// An external dictionary or text-lookup app installed on the user's device
/// (e.g. ColorDict, GoldenDict, Merriam-Webster, Oxford, Google Translate).
class InstalledDictionaryApp {
  const InstalledDictionaryApp({
    required this.label,
    required this.packageName,
    required this.activityName,
    required this.action,
  });

  final String label;
  final String packageName;
  final String activityName;
  final String action;

  factory InstalledDictionaryApp.fromMap(Map<dynamic, dynamic> map) {
    return InstalledDictionaryApp(
      label: (map['label'] ?? '').toString(),
      packageName: (map['packageName'] ?? '').toString(),
      activityName: (map['activityName'] ?? '').toString(),
      action: (map['action'] ?? '').toString(),
    );
  }
}

/// Handles instant Dictionary, installed device dictionary apps, Wikipedia,
/// Google Translate, Web Search, and customizable URL template lookups.
abstract final class TextLookupService {
  static const MethodChannel _dictionaryChannel = MethodChannel(
    'com.lunarleaf/dictionary_apps',
  );

  static const String customTemplateSettingKey = 'custom_lookup_url_template';
  static const String defaultCustomTemplate =
      'https://en.wiktionary.org/wiki/{query}';

  /// Discovers dictionary / text-lookup apps installed on the device (Android).
  static Future<List<InstalledDictionaryApp>> getInstalledDictionaryApps() async {
    try {
      final raw = await _dictionaryChannel
          .invokeMethod<List<dynamic>>('getInstalledDictionaryApps');
      if (raw == null) return const [];
      return raw
          .whereType<Map>()
          .map(InstalledDictionaryApp.fromMap)
          .where((a) => a.label.isNotEmpty && a.packageName.isNotEmpty)
          .toList();
    } on MissingPluginException {
      return const [];
    } catch (_) {
      return const [];
    }
  }

  /// Launches an installed device dictionary app with [text].
  static Future<bool> openInInstalledDictionary(
    InstalledDictionaryApp app,
    String text,
  ) async {
    final cleaned = cleanQuery(text);
    if (cleaned.isEmpty) return false;
    try {
      final launched = await _dictionaryChannel.invokeMethod<bool>(
        'openInDictionaryApp',
        {
          'text': cleaned,
          'packageName': app.packageName,
          'activityName': app.activityName,
          'action': app.action,
        },
      );
      return launched ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Shares [text] to any installed app on the device via the OS chooser.
  static Future<void> shareToDeviceApps(String text) async {
    final cleaned = text.trim();
    if (cleaned.isEmpty) return;
    try {
      final handled = await _dictionaryChannel.invokeMethod<bool>(
        'shareTextToApp',
        cleaned,
      );
      if (handled == true) return;
    } on MissingPluginException {
      // Fall back to cross-platform share sheet below.
    } catch (_) {
      // Fall back to cross-platform share sheet below.
    }
    try {
      await Share.share(cleaned);
    } catch (_) {}
  }

  static String cleanQuery(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    // Keep phrases intact, strip outer quote/punctuation noise.
    final stripped = trimmed.replaceAll(
      RegExp(r'^[\s"“”‘’()\[\]{}.,;:!?—–\-]+|[\s"“”‘’()\[\]{}.,;:!?—–\-]+$'),
      '',
    );
    return stripped.isNotEmpty ? stripped : trimmed;
  }

  static Uri dictionaryUri(String text) {
    final clean = _firstWordOrPhrase(text);
    return Uri.parse(
      'https://en.wiktionary.org/wiki/${Uri.encodeComponent(clean)}',
    );
  }

  static Uri wikipediaUri(String text) => Uri.parse(
        'https://en.wikipedia.org/wiki/Special:Search?search=${Uri.encodeQueryComponent(text.trim())}',
      );

  static Uri translateUri(String text, {String targetLang = 'en'}) => Uri.parse(
        'https://translate.google.com/?sl=auto&tl=$targetLang&text=${Uri.encodeQueryComponent(text.trim())}&op=translate',
      );

  static Uri webSearchUri(String text) => Uri.parse(
        'https://www.google.com/search?q=${Uri.encodeQueryComponent(text.trim())}',
      );

  static Uri customTemplateUri(String template, String text) {
    final encoded = Uri.encodeQueryComponent(text.trim());
    final resolved = template.contains('{query}')
        ? template.replaceAll('{query}', encoded)
        : '$template$encoded';
    return Uri.parse(resolved);
  }

  static Future<bool> launchLookup(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  /// Fetches an inline English dictionary definition when online; returns null gracefully offline.
  static Future<DictionaryLookupResult?> fetchOnlineDefinition(
    String rawText, {
    http.Client? client,
  }) async {
    final word = _firstWordOrPhrase(rawText);
    if (word.isEmpty || word.contains(' ')) return null;
    final httpClient = client ?? http.Client();
    try {
      final uri = Uri.parse(
        'https://api.dictionaryapi.dev/api/v2/entries/en/${Uri.encodeComponent(word.toLowerCase())}',
      );
      final resp =
          await httpClient.get(uri).timeout(const Duration(seconds: 5));
      if (resp.statusCode != 200) return null;

      final decoded = jsonDecode(resp.body);
      if (decoded is! List || decoded.isEmpty) return null;
      final first = decoded.first as Map<String, dynamic>;
      final phonetic = first['phonetic'] as String?;
      final meanings = first['meanings'] as List<dynamic>? ?? const [];
      final defs = <String>[];
      for (final m in meanings) {
        if (m is! Map<String, dynamic>) continue;
        final pos = (m['partOfSpeech'] as String?) ?? '';
        final defList = m['definitions'] as List<dynamic>? ?? const [];
        for (final d in defList.take(2)) {
          if (d is Map<String, dynamic> && d['definition'] is String) {
            final prefix = pos.isNotEmpty ? '($pos) ' : '';
            defs.add('$prefix${d['definition']}');
          }
        }
      }
      if (defs.isEmpty) return null;
      return DictionaryLookupResult(
        word: word,
        phonetic: phonetic,
        definitions: defs,
      );
    } catch (_) {
      return null;
    } finally {
      if (client == null) httpClient.close();
    }
  }

  static String _firstWordOrPhrase(String raw) {
    final cleaned = raw.trim().replaceAll(RegExp(r'^[^\w]+|[^\w]+$'), '');
    if (cleaned.isEmpty) return raw.trim();
    return cleaned;
  }
}
