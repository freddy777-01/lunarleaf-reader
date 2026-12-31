import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/reader_settings.dart';

/// Renders the reading background color, optional custom texture image,
/// and subtle procedural paper textures (Parchment, Linen, Warm Grain, Classic Paper).
class ReaderBackgroundSurface extends StatelessWidget {
  const ReaderBackgroundSurface({
    super.key,
    required this.backgroundColor,
    required this.texture,
    this.backgroundImagePath,
    required this.child,
  });

  final Color backgroundColor;
  final PaperTextureType texture;
  final String? backgroundImagePath;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final hasImage = backgroundImagePath != null &&
        backgroundImagePath!.isNotEmpty &&
        File(backgroundImagePath!).existsSync();
    final isDark =
        ThemeData.estimateBrightnessForColor(backgroundColor) == Brightness.dark;

    return ColoredBox(
      color: backgroundColor,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Keep fixed child slots so toggling background images or paper
          // textures never shifts `child`'s Stack index or resets scroll state.
          hasImage
              ? Opacity(
                  opacity: isDark ? 0.22 : 0.35,
                  child: Image.file(
                    File(backgroundImagePath!),
                    fit: BoxFit.cover,
                  ),
                )
              : const SizedBox.shrink(),
          texture != PaperTextureType.none
              ? IgnorePointer(
                  child: CustomPaint(
                    painter: _PaperTexturePainter(
                      texture: texture,
                      isDark: isDark,
                    ),
                  ),
                )
              : const SizedBox.shrink(),
          child,
        ],
      ),
    );
  }
}

class _PaperTexturePainter extends CustomPainter {
  const _PaperTexturePainter({
    required this.texture,
    required this.isDark,
  });

  final PaperTextureType texture;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final baseTint = isDark ? Colors.white : const Color(0xFF5C4428);

    switch (texture) {
      case PaperTextureType.none:
        return;
      case PaperTextureType.parchment:
        // Soft aged vignette + delicate paper fibers
        final rect = Offset.zero & size;
        final vignette = RadialGradient(
          radius: 0.95,
          colors: [
            Colors.transparent,
            baseTint.withValues(alpha: isDark ? 0.04 : 0.08),
          ],
        );
        canvas.drawRect(rect, Paint()..shader = vignette.createShader(rect));
        _drawSpeckles(canvas, size, baseTint, count: 140, alpha: isDark ? 0.04 : 0.055);
      case PaperTextureType.linen:
        final linePaint = Paint()
          ..color = baseTint.withValues(alpha: isDark ? 0.035 : 0.045)
          ..strokeWidth = 0.7;
        for (double y = 0; y < size.height; y += 7) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
        }
        for (double x = 0; x < size.width; x += 9) {
          canvas.drawLine(Offset(x, 0), Offset(x, size.height), linePaint);
        }
      case PaperTextureType.warmGrain:
        _drawSpeckles(canvas, size, baseTint, count: 260, alpha: isDark ? 0.05 : 0.065);
      case PaperTextureType.classicPaper:
        final fiberPaint = Paint()
          ..color = baseTint.withValues(alpha: isDark ? 0.03 : 0.04)
          ..strokeWidth = 0.8;
        final rng = math.Random(42);
        for (var i = 0; i < 65; i++) {
          final x = rng.nextDouble() * size.width;
          final y = rng.nextDouble() * size.height;
          final len = 8 + rng.nextDouble() * 18;
          final angle = rng.nextDouble() * math.pi;
          canvas.drawLine(
            Offset(x, y),
            Offset(x + math.cos(angle) * len, y + math.sin(angle) * len),
            fiberPaint,
          );
        }
    }
  }

  void _drawSpeckles(
    Canvas canvas,
    Size size,
    Color tint, {
    required int count,
    required double alpha,
  }) {
    final paint = Paint()..color = tint.withValues(alpha: alpha);
    final rng = math.Random(1337);
    for (var i = 0; i < count; i++) {
      final dx = rng.nextDouble() * size.width;
      final dy = rng.nextDouble() * size.height;
      final r = 0.6 + rng.nextDouble() * 1.4;
      canvas.drawCircle(Offset(dx, dy), r, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _PaperTexturePainter oldDelegate) =>
      oldDelegate.texture != texture || oldDelegate.isDark != isDark;
}

/// Non-blocking warm amber blue-light filter overlay (0% to 95%).
class BlueLightFilterOverlay extends StatelessWidget {
  const BlueLightFilterOverlay({
    super.key,
    required this.strength,
  });

  /// Filter intensity from 0.0 (off) to 0.95 (maximum eye-care amber).
  final double strength;

  @override
  Widget build(BuildContext context) {
    final clamped = strength.clamp(0.0, 0.95);
    if (clamped <= 0.005) return const SizedBox.shrink();

    return IgnorePointer(
      key: const ValueKey('blue_light_filter_overlay'),
      child: ColoredBox(
        color: const Color(0xFFFF9826).withValues(alpha: clamped * 0.48),
      ),
    );
  }
}
