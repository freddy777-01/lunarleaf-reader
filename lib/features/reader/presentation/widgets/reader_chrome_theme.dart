import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Shared reader chrome theming & edge-to-edge system bar helpers for both
/// Reflowable (EPUB/TXT/HTML) and PDF readers.
abstract final class ReaderChromeTheme {
  /// Returns a [SystemUiOverlayStyle] with transparent top & bottom bars and
  /// crisp contrasting icons matching the active reading page brightness.
  static SystemUiOverlayStyle overlayStyle({required bool isDarkPage}) {
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDarkPage ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDarkPage ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness:
          isDarkPage ? Brightness.light : Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    );
  }

  /// Derives a calm, eye-friendly night accent from the user's chosen app theme
  /// primary color—preserving their exact hue while avoiding harsh neon glare.
  static Color _nightAccentFrom(Color seedPrimary) {
    final hsl = HSLColor.fromColor(seedPrimary);
    return hsl
        .withSaturation(hsl.saturation.clamp(0.28, 0.68))
        .withLightness(hsl.lightness.clamp(0.64, 0.78))
        .toColor();
  }

  /// Resolves a cohesive [ThemeData] for reader bars, sliders, icons, menus,
  /// brightness dock, and sheets that ALWAYS honors the user's chosen App Theme
  /// accent color while adapting surface contrast to Day vs. Night reading pages.
  static ThemeData resolve(
    ThemeData baseTheme, {
    required bool isDarkPage,
    required Color pageBgColor,
  }) {
    final chosenPrimary = baseTheme.colorScheme.primary;

    if (!isDarkPage) {
      final scheme = baseTheme.colorScheme;
      final iconTint = Color.lerp(scheme.onSurface, chosenPrimary, 0.72)!;
      final disabledIcon = scheme.onSurface.withValues(alpha: 0.32);

      return baseTheme.copyWith(
        sliderTheme: baseTheme.sliderTheme.copyWith(
          activeTrackColor: chosenPrimary,
          inactiveTrackColor: chosenPrimary.withValues(alpha: 0.22),
          thumbColor: chosenPrimary,
          overlayColor: chosenPrimary.withValues(alpha: 0.14),
        ),
        iconTheme: baseTheme.iconTheme.copyWith(color: iconTint),
        iconButtonTheme: IconButtonThemeData(
          style: ButtonStyle(
            foregroundColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.disabled)) return disabledIcon;
              return iconTint;
            }),
          ),
        ),
      );
    }

    final isAmoled = pageBgColor.r < 0.03 &&
        pageBgColor.g < 0.03 &&
        pageBgColor.b < 0.03;
    final isWarmTint = pageBgColor.r > pageBgColor.b + 0.015;

    final surface = isAmoled
        ? const Color(0xFF141414)
        : isWarmTint
            ? const Color(0xFF25201B)
            : const Color(0xFF292826);
    final surfaceLow = isAmoled
        ? const Color(0xFF0E0E0E)
        : isWarmTint
            ? const Color(0xFF1E1A15)
            : const Color(0xFF22211F);
    final surfaceHigh = isAmoled
        ? const Color(0xFF1D1D1D)
        : isWarmTint
            ? const Color(0xFF302A23)
            : const Color(0xFF33322F);
    final onSurface =
        isWarmTint ? const Color(0xFFE3D5BE) : const Color(0xFFDDD8CE);
    final onSurfaceVariant =
        isWarmTint ? const Color(0xFFA89982) : const Color(0xFF9F9A90);

    final seededDark = ColorScheme.fromSeed(
      seedColor: chosenPrimary,
      brightness: Brightness.dark,
    );
    final primary = _nightAccentFrom(seededDark.primary);
    final onPrimary = primary.computeLuminance() > 0.45
        ? const Color(0xFF161513)
        : Colors.white;
    final tintedContainer =
        Color.alphaBlend(primary.withValues(alpha: 0.18), surfaceHigh);
    final iconTint = Color.lerp(onSurface, primary, 0.72)!;
    final disabledIcon = onSurface.withValues(alpha: 0.30);

    final baseDark = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: seededDark.copyWith(
        primary: primary,
        onPrimary: onPrimary,
        primaryContainer: tintedContainer,
        onPrimaryContainer: primary,
        surface: surface,
        surfaceContainerLowest: surfaceLow,
        surfaceContainerLow: surfaceLow,
        surfaceContainer: surface,
        surfaceContainerHigh: surfaceHigh,
        surfaceContainerHighest: surfaceHigh,
        onSurface: onSurface,
        onSurfaceVariant: onSurfaceVariant,
        secondaryContainer: tintedContainer,
        onSecondaryContainer: primary,
        tertiaryContainer: tintedContainer,
        onTertiaryContainer: primary,
        outlineVariant: onSurfaceVariant.withValues(alpha: 0.28),
      ),
    );

    return baseDark.copyWith(
      scaffoldBackgroundColor: pageBgColor,
      popupMenuTheme: PopupMenuThemeData(
        color: surfaceHigh,
        textStyle: TextStyle(color: onSurface),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
      ),
      sliderTheme: baseDark.sliderTheme.copyWith(
        activeTrackColor: primary,
        inactiveTrackColor: primary.withValues(alpha: 0.22),
        thumbColor: primary,
        overlayColor: primary.withValues(alpha: 0.16),
      ),
      iconTheme: IconThemeData(color: iconTint),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) return disabledIcon;
            return iconTint;
          }),
        ),
      ),
    );
  }
}
