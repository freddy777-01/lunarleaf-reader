import 'package:flutter/material.dart';

/// Core brand colors and Material 3 theme builders for MobileBookReader.
abstract final class BrandPalette {
  static const Color midnightIndigo = Color(0xFF0F172A);
  static const Color midnightCard = Color(0xFF1E293B);
  static const Color cosmicNavy = Color(0xFF1E1B4B);
  static const Color moonGold = Color(0xFFF59E0B);
  static const Color starlightAmber = Color(0xFFFBBF24);
  static const Color warmIvory = Color(0xFFFFFBEB);
  static const Color warmPaperBg = Color(0xFFF8F7F4);
  static const Color amoledBlack = Color(0xFF000000);
  static const Color amoledCard = Color(0xFF111114);

  static ThemeData lightTheme({Color seedColor = moonGold}) {
    final scheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: Brightness.light,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: warmPaperBg,
      appBarTheme: const AppBarTheme(
        backgroundColor: warmPaperBg,
        foregroundColor: midnightIndigo,
        elevation: 0,
        scrolledUnderElevation: 1,
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.55)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: seedColor.withValues(alpha: 0.18),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
    );
  }

  static ThemeData darkTheme({Color seedColor = moonGold}) {
    final scheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: Brightness.dark,
      surface: midnightIndigo,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: midnightIndigo,
      appBarTheme: const AppBarTheme(
        backgroundColor: midnightIndigo,
        foregroundColor: warmIvory,
        elevation: 0,
        scrolledUnderElevation: 1,
      ),
      cardTheme: CardThemeData(
        color: midnightCard,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.35)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: const Color(0xFF131D33),
        indicatorColor: seedColor.withValues(alpha: 0.24),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
    );
  }

  static ThemeData amoledTheme({Color seedColor = moonGold}) {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: Brightness.dark,
    );
    final scheme = baseScheme.copyWith(
      surface: amoledBlack,
      surfaceContainerLowest: amoledBlack,
      surfaceContainerLow: const Color(0xFF0A0A0C),
      surfaceContainer: amoledCard,
      surfaceContainerHigh: const Color(0xFF17171B),
      surfaceContainerHighest: const Color(0xFF1E1E24),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: amoledBlack,
      appBarTheme: const AppBarTheme(
        backgroundColor: amoledBlack,
        foregroundColor: warmIvory,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      cardTheme: CardThemeData(
        color: amoledCard,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: amoledBlack,
        indicatorColor: seedColor.withValues(alpha: 0.26),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
    );
  }
}
