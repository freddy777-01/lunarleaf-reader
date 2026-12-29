import 'package:flutter/material.dart';

/// App-wide Material 3 appearance modes supported by LunarLeaf Reader.
enum AppThemeModeOption {
  system(
    id: 'system',
    label: 'System',
    description: 'Follow device Light & Midnight Dark setting',
    icon: Icons.brightness_auto_outlined,
  ),
  light(
    id: 'light',
    label: 'Light',
    description: 'Warm paper daylight interface',
    icon: Icons.light_mode_outlined,
  ),
  dark(
    id: 'dark',
    label: 'Midnight',
    description: 'Deep midnight indigo night interface',
    icon: Icons.dark_mode_outlined,
  ),
  amoled(
    id: 'amoled',
    label: 'AMOLED',
    description: 'Pure #000000 black for OLED displays',
    icon: Icons.contrast_outlined,
  );

  const AppThemeModeOption({
    required this.id,
    required this.label,
    required this.description,
    required this.icon,
  });

  final String id;
  final String label;
  final String description;
  final IconData icon;

  static AppThemeModeOption fromId(String? id) {
    return AppThemeModeOption.values.firstWhere(
      (mode) => mode.id == id,
      orElse: () => AppThemeModeOption.system,
    );
  }
}

/// Built-in curated accent color swatch for app theming.
class AppAccentSwatch {
  const AppAccentSwatch({
    required this.id,
    required this.name,
    required this.color,
  });

  final String id;
  final String name;
  final Color color;
}

/// User-created custom app theme kept distinct from built-in App Accent Colors.
class CustomAppTheme {
  const CustomAppTheme({
    required this.id,
    required this.name,
    required this.primaryColor,
    required this.baseMode,
    required this.createdAt,
  });

  final String id;
  final String name;
  final Color primaryColor;

  /// Surface mode for this custom theme (`light`, `dark`, or `amoled`).
  final AppThemeModeOption baseMode;
  final DateTime createdAt;

  CustomAppTheme copyWith({
    String? id,
    String? name,
    Color? primaryColor,
    AppThemeModeOption? baseMode,
    DateTime? createdAt,
  }) {
    return CustomAppTheme(
      id: id ?? this.id,
      name: name ?? this.name,
      primaryColor: primaryColor ?? this.primaryColor,
      baseMode: baseMode ?? this.baseMode,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, Object?> toJson() {
    return {
      'id': id,
      'name': name,
      'primaryColor': primaryColor.toARGB32(),
      'baseMode': baseMode.id,
      'createdAt': createdAt.millisecondsSinceEpoch,
    };
  }

  factory CustomAppTheme.fromJson(Map<String, Object?> json) {
    final rawMode = AppThemeModeOption.fromId(json['baseMode'] as String?);
    final safeMode = rawMode == AppThemeModeOption.system
        ? AppThemeModeOption.dark
        : rawMode;
    return CustomAppTheme(
      id: json['id']! as String,
      name: json['name']! as String,
      primaryColor: Color(json['primaryColor']! as int),
      baseMode: safeMode,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (json['createdAt'] as int?) ?? DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }
}

abstract final class AppAccentPresets {
  static const AppAccentSwatch moonGold = AppAccentSwatch(
    id: 'moon_gold',
    name: 'Moon Gold',
    color: Color(0xFFF59E0B),
  );

  static const List<AppAccentSwatch> all = [
    moonGold,
    AppAccentSwatch(
      id: 'cosmic_indigo',
      name: 'Cosmic Indigo',
      color: Color(0xFF6366F1),
    ),
    AppAccentSwatch(
      id: 'emerald_green',
      name: 'Emerald Green',
      color: Color(0xFF10B981),
    ),
    AppAccentSwatch(
      id: 'ocean_teal',
      name: 'Ocean Teal',
      color: Color(0xFF0D9488),
    ),
    AppAccentSwatch(
      id: 'crimson',
      name: 'Crimson',
      color: Color(0xFFE11D48),
    ),
    AppAccentSwatch(
      id: 'warm_copper',
      name: 'Warm Copper',
      color: Color(0xFFEA580C),
    ),
    AppAccentSwatch(
      id: 'royal_violet',
      name: 'Royal Violet',
      color: Color(0xFF8B5CF6),
    ),
    AppAccentSwatch(
      id: 'sky_blue',
      name: 'Sky Blue',
      color: Color(0xFF3B82F6),
    ),
  ];

  static AppAccentSwatch? findByColor(Color color) {
    final target = color.toARGB32();
    for (final preset in all) {
      if (preset.color.toARGB32() == target) return preset;
    }
    return null;
  }
}
