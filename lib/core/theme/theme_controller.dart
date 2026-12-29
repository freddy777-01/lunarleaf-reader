import 'dart:convert';

import 'package:flutter/material.dart';

import '../database/repositories/settings_repository.dart';
import 'app_theme_models.dart';
import 'brand_palette.dart';

/// Persists and broadcasts app-wide theme mode (System/Light/Midnight/AMOLED),
/// built-in App Accent Colors, and user-created Custom App Themes.
class ThemeController extends ChangeNotifier {
  ThemeController({
    SettingsRepository? settingsRepository,
    AppThemeModeOption initialMode = AppThemeModeOption.system,
    Color initialAccentColor = BrandPalette.moonGold,
  })  : _settings = settingsRepository,
        _modeOption = initialMode,
        _accentColor = initialAccentColor;

  static const String themeModeSettingKey = 'app_theme_mode';
  static const String accentColorSettingKey = 'app_accent_color';
  static const String customThemesSettingKey = 'app_custom_themes';
  static const String activeCustomThemeIdKey = 'app_active_custom_theme_id';

  final SettingsRepository? _settings;
  AppThemeModeOption _modeOption;
  Color _accentColor;
  List<CustomAppTheme> _customThemes = const [];
  String? _activeCustomThemeId;

  AppThemeModeOption get modeOption => _modeOption;
  Color get accentColor => _accentColor;
  List<CustomAppTheme> get customThemes => List.unmodifiable(_customThemes);
  String? get activeCustomThemeId => _activeCustomThemeId;

  CustomAppTheme? get activeCustomTheme {
    final id = _activeCustomThemeId;
    if (id == null) return null;
    for (final theme in _customThemes) {
      if (theme.id == id) return theme;
    }
    return null;
  }

  bool get isUsingCustomTheme => activeCustomTheme != null;

  AppThemeModeOption get effectiveModeOption =>
      activeCustomTheme?.baseMode ?? _modeOption;

  Color get effectiveAccentColor =>
      activeCustomTheme?.primaryColor ?? _accentColor;

  ThemeMode get flutterThemeMode => switch (effectiveModeOption) {
        AppThemeModeOption.system => ThemeMode.system,
        AppThemeModeOption.light => ThemeMode.light,
        AppThemeModeOption.dark => ThemeMode.dark,
        AppThemeModeOption.amoled => ThemeMode.dark,
      };

  ThemeData get lightTheme =>
      BrandPalette.lightTheme(seedColor: effectiveAccentColor);

  ThemeData get darkTheme => effectiveModeOption == AppThemeModeOption.amoled
      ? BrandPalette.amoledTheme(seedColor: effectiveAccentColor)
      : BrandPalette.darkTheme(seedColor: effectiveAccentColor);

  /// Loads persisted theme preferences and user custom themes from SQLite.
  Future<void> load() async {
    final settings = _settings;
    if (settings == null) return;

    final savedMode = await settings.getString(themeModeSettingKey);
    final savedColor = await settings.getInt(accentColorSettingKey);
    final savedCustomJson = await settings.getString(customThemesSettingKey);
    final savedActiveCustomId = await settings.getString(activeCustomThemeIdKey);

    var changed = false;

    if (savedMode != null) {
      final parsed = AppThemeModeOption.fromId(savedMode);
      if (parsed != _modeOption) {
        _modeOption = parsed;
        changed = true;
      }
    }
    if (savedColor != null) {
      final parsedColor = Color(savedColor);
      if (parsedColor.toARGB32() != _accentColor.toARGB32()) {
        _accentColor = parsedColor;
        changed = true;
      }
    }
    if (savedCustomJson != null && savedCustomJson.isNotEmpty) {
      final decoded = jsonDecode(savedCustomJson);
      if (decoded is List) {
        _customThemes = decoded
            .whereType<Map>()
            .map(
              (item) => CustomAppTheme.fromJson(
                item.map((k, v) => MapEntry(k.toString(), v)),
              ),
            )
            .toList();
        changed = true;
      }
    }
    if (savedActiveCustomId != null && savedActiveCustomId.isNotEmpty) {
      final exists = _customThemes.any((t) => t.id == savedActiveCustomId);
      if (exists && _activeCustomThemeId != savedActiveCustomId) {
        _activeCustomThemeId = savedActiveCustomId;
        changed = true;
      }
    }

    if (changed) notifyListeners();
  }

  /// Switches the built-in app theme mode (deactivates any custom theme).
  Future<void> setMode(AppThemeModeOption mode) async {
    if (_modeOption == mode && _activeCustomThemeId == null) return;
    _modeOption = mode;
    _activeCustomThemeId = null;
    notifyListeners();
    await _settings?.setString(themeModeSettingKey, mode.id);
    await _settings?.remove(activeCustomThemeIdKey);
  }

  /// Selects a built-in app accent color (deactivates any custom theme).
  Future<void> setAccentColor(Color color) async {
    if (_accentColor.toARGB32() == color.toARGB32() &&
        _activeCustomThemeId == null) {
      return;
    }
    _accentColor = color;
    _activeCustomThemeId = null;
    notifyListeners();
    await _settings?.setInt(accentColorSettingKey, color.toARGB32());
    await _settings?.remove(activeCustomThemeIdKey);
  }

  /// Creates or updates a user-created custom theme and optionally activates it.
  Future<void> saveCustomTheme(
    CustomAppTheme theme, {
    bool activate = true,
  }) async {
    final updated = List<CustomAppTheme>.from(_customThemes);
    final idx = updated.indexWhere((t) => t.id == theme.id);
    if (idx >= 0) {
      updated[idx] = theme;
    } else {
      updated.insert(0, theme);
    }
    _customThemes = updated;

    if (activate) {
      _activeCustomThemeId = theme.id;
    }
    notifyListeners();

    await _persistCustomThemes();
    if (activate) {
      await _settings?.setString(activeCustomThemeIdKey, theme.id);
    }
  }

  /// Activates an existing user-created custom theme by id.
  Future<void> applyCustomTheme(String themeId) async {
    if (!_customThemes.any((t) => t.id == themeId)) return;
    if (_activeCustomThemeId == themeId) return;
    _activeCustomThemeId = themeId;
    notifyListeners();
    await _settings?.setString(activeCustomThemeIdKey, themeId);
  }

  /// Deletes a user-created custom theme; falls back to built-in settings if active.
  Future<void> deleteCustomTheme(String themeId) async {
    final updated = _customThemes.where((t) => t.id != themeId).toList();
    if (updated.length == _customThemes.length) return;
    _customThemes = updated;

    final wasActive = _activeCustomThemeId == themeId;
    if (wasActive) {
      _activeCustomThemeId = null;
    }
    notifyListeners();

    await _persistCustomThemes();
    if (wasActive) {
      await _settings?.remove(activeCustomThemeIdKey);
    }
  }

  /// Cycles quickly through System -> Light -> Midnight -> AMOLED.
  Future<void> cycleMode() {
    final nextIndex =
        (effectiveModeOption.index + 1) % AppThemeModeOption.values.length;
    return setMode(AppThemeModeOption.values[nextIndex]);
  }

  Future<void> _persistCustomThemes() async {
    final encoded = jsonEncode(_customThemes.map((t) => t.toJson()).toList());
    await _settings?.setString(customThemesSettingKey, encoded);
  }
}

class ThemeControllerScope extends InheritedNotifier<ThemeController> {
  const ThemeControllerScope({
    super.key,
    required ThemeController controller,
    required super.child,
  }) : super(notifier: controller);

  static ThemeController of(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<ThemeControllerScope>();
    assert(scope != null, 'No ThemeControllerScope found in context.');
    return scope!.notifier!;
  }
}
