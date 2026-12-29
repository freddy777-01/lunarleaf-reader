import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

/// Which live adjustment the floating bottom dock is currently showing.
enum ReaderHudMode {
  brightness,
  fontSize,
  blueLight,
}

/// Creative LunarLeaf floating frosted-glass bottom dock shown while adjusting
/// brightness/dimmer, font size, or blue-light filter from screen edges.
///
/// Automatically inherits the user's chosen App Theme / Custom Theme colors
/// and adapts its frosted surface for both Day and Night reading modes.
class ReaderEdgeHudDock extends StatelessWidget {
  const ReaderEdgeHudDock({
    super.key,
    required this.mode,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.onChanged,
    required this.onReset,
    required this.onInteraction,
    this.onOpenSettings,
    this.hudKey = const ValueKey('reader_gesture_hud'),
  });

  final ReaderHudMode mode;
  final double value;
  final double min;
  final double max;
  final double step;
  final ValueChanged<double> onChanged;
  final VoidCallback onReset;
  final VoidCallback onInteraction;
  final VoidCallback? onOpenSettings;
  final Key hudKey;

  double get _normalized {
    if (max <= min) return 0.0;
    return ((value - min) / (max - min)).clamp(0.0, 1.0);
  }

  String get _valueLabel => switch (mode) {
        ReaderHudMode.brightness => '${(value * 100).round()}%',
        ReaderHudMode.fontSize => '${value.round()} pt',
        ReaderHudMode.blueLight => '${(value * 100).round()}%',
      };

  String get _tierLabel => switch (mode) {
        ReaderHudMode.brightness => value >= 0.99
            ? 'Full'
            : value >= 0.72
                ? 'Bright'
                : value >= 0.42
                    ? 'Twilight'
                    : 'Night Veil',
        ReaderHudMode.fontSize => value >= 26
            ? 'Large'
            : value >= 18
                ? 'Comfort'
                : 'Compact',
        ReaderHudMode.blueLight => value <= 0.01
            ? 'Off'
            : value >= 0.6
                ? 'Deep Amber'
                : 'Warm Eye-Care',
      };

  String get _resetLabel => switch (mode) {
        ReaderHudMode.brightness => 'Full',
        ReaderHudMode.fontSize => '18pt',
        ReaderHudMode.blueLight => 'Off',
      };

  bool get _isAtReset => switch (mode) {
        ReaderHudMode.brightness => value >= 0.995,
        ReaderHudMode.fontSize => (value - 18.0).abs() < 0.4,
        ReaderHudMode.blueLight => value <= 0.005,
      };

  (Color start, Color end) _resolveAccentGradient(
    ColorScheme scheme,
    bool isDark,
  ) {
    final base = switch (mode) {
      ReaderHudMode.brightness => scheme.primary,
      ReaderHudMode.fontSize => scheme.secondary,
      ReaderHudMode.blueLight =>
        Color.lerp(const Color(0xFFEA580C), scheme.primary, 0.30)!,
    };

    final hsl = HSLColor.fromColor(base);
    if (isDark) {
      final start = hsl
          .withLightness((hsl.lightness - 0.08).clamp(0.38, 0.68))
          .toColor();
      final end = Color.lerp(base, Colors.white, 0.36)!;
      return (start, end);
    }

    final start = hsl
        .withLightness((hsl.lightness - 0.06).clamp(0.28, 0.52))
        .toColor();
    final end = hsl
        .withLightness((hsl.lightness + 0.16).clamp(0.50, 0.74))
        .toColor();
    return (start, end);
  }

  void _stepBy(double delta) {
    onInteraction();
    final next = (value + delta).clamp(min, max);
    onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final (accentStart, accentEnd) = _resolveAccentGradient(scheme, isDark);

    final dockSurface = isDark
        ? Color.alphaBlend(
            scheme.primary.withValues(alpha: 0.07),
            scheme.surface,
          ).withValues(alpha: 0.93)
        : Color.alphaBlend(
            scheme.primary.withValues(alpha: 0.05),
            scheme.surface,
          ).withValues(alpha: 0.95);
    final borderColor = (isDark ? accentEnd : scheme.primary).withValues(
      alpha: isDark ? 0.26 : 0.24,
    );
    final primaryTextColor = scheme.onSurface;
    final iconColor = Color.lerp(scheme.onSurface, scheme.primary, 0.72)!;
    final badgeFg = isDark ? accentEnd : scheme.primary;
    final badgeBg = (isDark ? accentEnd : scheme.primary).withValues(
      alpha: isDark ? 0.15 : 0.12,
    );
    final pillIdleBg = isDark
        ? Colors.white.withValues(alpha: 0.09)
        : scheme.primary.withValues(alpha: 0.08);
    final pillActiveBg = (isDark ? accentEnd : scheme.primary).withValues(
      alpha: isDark ? 0.24 : 0.18,
    );
    final trackBg = isDark
        ? Colors.white.withValues(alpha: 0.11)
        : scheme.onSurface.withValues(alpha: 0.10);
    final tickColor = isDark
        ? Colors.white.withValues(alpha: 0.17)
        : scheme.onSurface.withValues(alpha: 0.14);
    final thumbFill = isDark ? const Color(0xFFFFFBEB) : scheme.surface;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: Container(
              key: hudKey,
              padding: const EdgeInsets.fromLTRB(14, 11, 12, 12),
              decoration: BoxDecoration(
                color: dockSurface,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: borderColor, width: 1),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.14),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Header row: Celestial Orb + Live Value/Tier + Reset + Controls Gear
                  Row(
                    children: [
                      _CelestialModeBadge(
                        mode: mode,
                        normalized: _normalized,
                        isDark: isDark,
                        accentStart: accentStart,
                        accentEnd: accentEnd,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        _valueLabel,
                        style: TextStyle(
                          color: primaryTextColor,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: badgeBg,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          _tierLabel,
                          style: TextStyle(
                            color: badgeFg,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Material(
                        color: _isAtReset ? pillActiveBg : pillIdleBg,
                        borderRadius: BorderRadius.circular(999),
                        child: InkWell(
                          key: const ValueKey('brightness_dock_reset'),
                          borderRadius: BorderRadius.circular(999),
                          onTap: () {
                            onInteraction();
                            onReset();
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            child: Text(
                              _resetLabel,
                              style: TextStyle(
                                color: _isAtReset ? badgeFg : primaryTextColor,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (onOpenSettings != null) ...[
                        const SizedBox(width: 4),
                        Material(
                          color: Colors.transparent,
                          shape: const CircleBorder(),
                          child: InkWell(
                            key: const ValueKey('brightness_dock_settings'),
                            customBorder: const CircleBorder(),
                            onTap: () {
                              onInteraction();
                              onOpenSettings!();
                            },
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: Icon(
                                Icons.tune_rounded,
                                size: 18,
                                color: iconColor,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10),
                  // Control row: [-]  [==== Luminous Track ====]  [+]
                  Row(
                    children: [
                      _StepperPill(
                        key: const ValueKey('brightness_dock_minus'),
                        icon: Icons.remove_rounded,
                        enabled: value > min + 0.001,
                        bgColor: pillIdleBg,
                        activeIconColor: iconColor,
                        disabledIconColor:
                            scheme.onSurface.withValues(alpha: 0.28),
                        onTap: () => _stepBy(-step),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _LuminousLightTrack(
                          normalized: _normalized,
                          accentStart: accentStart,
                          accentEnd: accentEnd,
                          trackBgColor: trackBg,
                          tickColor: tickColor,
                          thumbFillColor: thumbFill,
                          onNormalizedChanged: (t) {
                            onInteraction();
                            onChanged((min + (max - min) * t).clamp(min, max));
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      _StepperPill(
                        key: const ValueKey('brightness_dock_plus'),
                        icon: Icons.add_rounded,
                        enabled: value < max - 0.001,
                        bgColor: pillIdleBg,
                        activeIconColor: iconColor,
                        disabledIconColor:
                            scheme.onSurface.withValues(alpha: 0.28),
                        onTap: () => _stepBy(step),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StepperPill extends StatelessWidget {
  const _StepperPill({
    super.key,
    required this.icon,
    required this.enabled,
    required this.bgColor,
    required this.activeIconColor,
    required this.disabledIconColor,
    required this.onTap,
  });

  final IconData icon;
  final bool enabled;
  final Color bgColor;
  final Color activeIconColor;
  final Color disabledIconColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: enabled ? bgColor : bgColor.withValues(alpha: 0.4),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: enabled ? onTap : null,
        child: SizedBox(
          width: 32,
          height: 32,
          child: Icon(
            icon,
            size: 18,
            color: enabled ? activeIconColor : disabledIconColor,
          ),
        ),
      ),
    );
  }
}

class _CelestialModeBadge extends StatelessWidget {
  const _CelestialModeBadge({
    required this.mode,
    required this.normalized,
    required this.isDark,
    required this.accentStart,
    required this.accentEnd,
  });

  final ReaderHudMode mode;
  final double normalized;
  final bool isDark;
  final Color accentStart;
  final Color accentEnd;

  @override
  Widget build(BuildContext context) {
    if (mode == ReaderHudMode.brightness) {
      return SizedBox(
        width: 28,
        height: 28,
        child: CustomPaint(
          painter: _CelestialOrbPainter(
            level: normalized,
            isDark: isDark,
            accentStart: accentStart,
            accentEnd: accentEnd,
          ),
        ),
      );
    }
    final glyphColor = isDark ? accentEnd : accentStart;
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accentStart.withValues(alpha: isDark ? 0.32 : 0.18),
            accentEnd.withValues(alpha: isDark ? 0.18 : 0.10),
          ],
        ),
      ),
      child: Icon(
        mode == ReaderHudMode.fontSize
            ? Icons.text_fields_rounded
            : Icons.wb_twilight_rounded,
        size: 16,
        color: glyphColor,
      ),
    );
  }
}

/// Morphs smoothly from a crescent moon (`level = 0.0`) through a glowing
/// twilight eclipse (`0.45`) into a radiant sun with rays (`1.0`), tinted in
/// the user's chosen App Theme accent.
class _CelestialOrbPainter extends CustomPainter {
  const _CelestialOrbPainter({
    required this.level,
    required this.isDark,
    required this.accentStart,
    required this.accentEnd,
  });

  final double level;
  final bool isDark;
  final Color accentStart;
  final Color accentEnd;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final t = level.clamp(0.0, 1.0);
    final brightColor = isDark ? accentEnd : accentStart;

    // Ambient halo that blooms brighter as level rises.
    canvas.drawCircle(
      center,
      size.width * (0.42 + 0.12 * t),
      Paint()
        ..color = brightColor.withValues(alpha: 0.12 + 0.16 * t)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );

    // Radiant sun rays fade in smoothly above 38% brightness.
    final rayStrength = ((t - 0.38) / 0.62).clamp(0.0, 1.0);
    if (rayStrength > 0.01) {
      final rayPaint = Paint()
        ..color = brightColor.withValues(alpha: 0.88 * rayStrength)
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round;
      const rayCount = 8;
      final innerR = size.width * 0.33;
      final outerR = size.width * (0.37 + 0.11 * rayStrength);
      final spin = t * math.pi * 0.25;
      for (var i = 0; i < rayCount; i++) {
        final angle = spin + (i * 2 * math.pi / rayCount);
        canvas.drawLine(
          center + Offset(math.cos(angle) * innerR, math.sin(angle) * innerR),
          center + Offset(math.cos(angle) * outerR, math.sin(angle) * outerR),
          rayPaint,
        );
      }
    }

    // Core celestial disc in the user's chosen theme gradient.
    final coreR = size.width * (0.30 - 0.04 * rayStrength);
    final discHighlight = isDark
        ? Colors.white.withValues(alpha: 0.92)
        : Color.lerp(accentEnd, Colors.white, 0.45)!;

    // Save layer so the lunar shadow cutout carves a crisp crescent at low levels.
    canvas.saveLayer(Offset.zero & size, Paint());
    canvas.drawCircle(
      center,
      coreR,
      Paint()
        ..shader = RadialGradient(
          colors: [
            discHighlight,
            brightColor,
            accentStart,
          ],
          stops: const [0.0, 0.58, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: coreR)),
    );

    // Shadow disc slides away from the moon as brightness rises from 0 -> 0.55.
    final moonPhase = (1.0 - (t / 0.55)).clamp(0.0, 1.0);
    if (moonPhase > 0.01) {
      final cutoutOffset = Offset(
        coreR * (1.85 - 1.25 * moonPhase),
        -coreR * (1.0 - 0.75 * moonPhase),
      );
      canvas.drawCircle(
        center + cutoutOffset,
        coreR * 0.88,
        Paint()..blendMode = BlendMode.dstOut,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CelestialOrbPainter oldDelegate) =>
      (oldDelegate.level - level).abs() > 0.005 ||
      oldDelegate.isDark != isDark ||
      oldDelegate.accentStart != accentStart ||
      oldDelegate.accentEnd != accentEnd;
}

/// Custom-painted luminous pill bar with subtle graduated tick marks, glowing
/// theme-colored light fill, and full tap + horizontal drag scrubbing.
class _LuminousLightTrack extends StatelessWidget {
  const _LuminousLightTrack({
    required this.normalized,
    required this.accentStart,
    required this.accentEnd,
    required this.trackBgColor,
    required this.tickColor,
    required this.thumbFillColor,
    required this.onNormalizedChanged,
  });

  final double normalized;
  final Color accentStart;
  final Color accentEnd;
  final Color trackBgColor;
  final Color tickColor;
  final Color thumbFillColor;
  final ValueChanged<double> onNormalizedChanged;

  void _emitFromDx(double dx, double width) {
    if (width <= 0) return;
    onNormalizedChanged((dx / width).clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _emitFromDx(d.localPosition.dx, width),
          onHorizontalDragStart: (d) => _emitFromDx(d.localPosition.dx, width),
          onHorizontalDragUpdate: (d) => _emitFromDx(d.localPosition.dx, width),
          child: SizedBox(
            height: 32,
            width: double.infinity,
            child: CustomPaint(
              painter: _LuminousTrackPainter(
                normalized: normalized,
                accentStart: accentStart,
                accentEnd: accentEnd,
                trackBgColor: trackBgColor,
                tickColor: tickColor,
                thumbFillColor: thumbFillColor,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _LuminousTrackPainter extends CustomPainter {
  const _LuminousTrackPainter({
    required this.normalized,
    required this.accentStart,
    required this.accentEnd,
    required this.trackBgColor,
    required this.tickColor,
    required this.thumbFillColor,
  });

  final double normalized;
  final Color accentStart;
  final Color accentEnd;
  final Color trackBgColor;
  final Color tickColor;
  final Color thumbFillColor;

  @override
  void paint(Canvas canvas, Size size) {
    final t = normalized.clamp(0.0, 1.0);
    const trackHeight = 14.0;
    final trackTop = (size.height - trackHeight) / 2;
    final trackRect = Rect.fromLTWH(0, trackTop, size.width, trackHeight);
    final trackRRect = RRect.fromRectAndRadius(
      trackRect,
      const Radius.circular(999),
    );

    // Base glass trough
    canvas.drawRRect(
      trackRRect,
      Paint()..color = trackBgColor,
    );

    // Subtle graduated tick marks inside the trough
    const tickCount = 12;
    final tickPaint = Paint()
      ..color = tickColor
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round;
    for (var i = 1; i < tickCount; i++) {
      final x = size.width * (i / tickCount);
      final isMajor = i % 3 == 0;
      final h = isMajor ? 5.0 : 3.0;
      canvas.drawLine(
        Offset(x, size.height / 2 - h / 2),
        Offset(x, size.height / 2 + h / 2),
        tickPaint,
      );
    }

    // Active luminous gradient fill
    final fillWidth = math.max(trackHeight, size.width * t);
    final fillRect = Rect.fromLTWH(0, trackTop, fillWidth, trackHeight);
    final fillRRect = RRect.fromRectAndRadius(
      fillRect,
      const Radius.circular(999),
    );

    // Soft outer glow under the illuminated beam
    if (t > 0.02) {
      canvas.drawRRect(
        fillRRect.inflate(1.5),
        Paint()
          ..color = accentEnd.withValues(alpha: 0.16 + 0.16 * t)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }

    canvas.drawRRect(
      fillRRect,
      Paint()
        ..shader = LinearGradient(
          colors: [accentStart, accentEnd],
        ).createShader(trackRect),
    );

    // Crisp luminous pill handle at the beam tip
    final thumbX =
        (size.width * t).clamp(9.0, math.max(9.0, size.width - 9.0)).toDouble();
    final thumbCenter = Offset(thumbX, size.height / 2);
    canvas.drawCircle(
      thumbCenter,
      9.5,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.24)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawCircle(
      thumbCenter,
      8.0,
      Paint()..color = thumbFillColor,
    );
    canvas.drawCircle(
      thumbCenter,
      3.0,
      Paint()..color = accentStart,
    );
  }

  @override
  bool shouldRepaint(covariant _LuminousTrackPainter oldDelegate) =>
      (oldDelegate.normalized - normalized).abs() > 0.002 ||
      oldDelegate.accentStart != accentStart ||
      oldDelegate.accentEnd != accentEnd ||
      oldDelegate.trackBgColor != trackBgColor ||
      oldDelegate.thumbFillColor != thumbFillColor;
}
