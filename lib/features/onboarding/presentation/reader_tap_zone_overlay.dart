import 'package:flutter/material.dart';

import '../../reader/models/reader_controls_config.dart';

/// Semi-transparent 3×3 tap-zone map & edge-slide/swipe guide shown the first
/// time a user opens a book (and re-accessible anytime from Controls).
class ReaderTapZoneOverlay extends StatelessWidget {
  const ReaderTapZoneOverlay({
    super.key,
    required this.config,
    required this.isPaginated,
    required this.onDismiss,
  });

  final ReaderControlsConfig config;
  final bool isPaginated;
  final VoidCallback onDismiss;

  String _effectiveZoneLabel(int index) {
    final cmd = config.commandForZone(index);
    if (!isPaginated &&
        (cmd == ReaderCommand.nextPage ||
            cmd == ReaderCommand.prevPage ||
            cmd == ReaderCommand.none)) {
      return 'Menu';
    }
    return cmd.label;
  }

  IconData _effectiveZoneIcon(int index) {
    final cmd = config.commandForZone(index);
    if (!isPaginated &&
        (cmd == ReaderCommand.nextPage ||
            cmd == ReaderCommand.prevPage ||
            cmd == ReaderCommand.none)) {
      return Icons.menu_rounded;
    }
    return cmd.icon;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;

    return Material(
      key: const ValueKey('reader_tap_zone_guide_overlay'),
      color: Colors.black.withValues(alpha: 0.78),
      child: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Semi-transparent 3×3 Tap-Zone Grid background
            Padding(
              padding: const EdgeInsets.fromLTRB(34, 62, 34, 152),
              child: Column(
                children: [
                  for (var row = 0; row < 3; row++)
                    Expanded(
                      child: Row(
                        children: [
                          for (var col = 0; col < 3; col++)
                            Expanded(
                              child: _ZoneCell(
                                label: _effectiveZoneLabel(row * 3 + col),
                                icon: _effectiveZoneIcon(row * 3 + col),
                                accent: accent,
                                highlight: row == 1 && col == 1,
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),

            // Left Edge Slide callout pill
            if (config.leftEdgeAction != EdgeGestureAction.none)
              Positioned(
                left: 6,
                top: 0,
                bottom: 90,
                child: Center(
                  child: RotatedBox(
                    quarterTurns: 3,
                    child: _EdgeHintPill(
                      icon: Icons.swap_horiz_rounded,
                      text: 'Left Edge · ${config.leftEdgeAction.label}',
                      accent: accent,
                    ),
                  ),
                ),
              ),

            // Right Edge Slide callout pill
            if (config.rightEdgeAction != EdgeGestureAction.none)
              Positioned(
                right: 6,
                top: 0,
                bottom: 90,
                child: Center(
                  child: RotatedBox(
                    quarterTurns: 1,
                    child: _EdgeHintPill(
                      icon: Icons.swap_horiz_rounded,
                      text: 'Right Edge · ${config.rightEdgeAction.label}',
                      accent: accent,
                    ),
                  ),
                ),
              ),

            // Top Header + Skip button
            Positioned(
              top: 8,
              left: 16,
              right: 8,
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Reader Tap Zones & Gestures',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('reader_guide_skip_button'),
                    onPressed: onDismiss,
                    style: TextButton.styleFrom(foregroundColor: Colors.white70),
                    child: const Text('Skip'),
                  ),
                ],
              ),
            ),

            // Bottom Gesture Summary + "Got it" button
            Positioned(
              left: 18,
              right: 18,
              bottom: 16,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                decoration: BoxDecoration(
                  color: const Color(0xE61A1917),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: accent.withValues(alpha: 0.35),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      isPaginated
                          ? 'Swipe horizontally to turn pages · Long-press text to highlight or images to zoom · Customize anytime in Controls.'
                          : 'Scroll vertically to read · Pull past top/bottom for next section · Long-press text to highlight or images to zoom.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFFE5E0D5),
                        fontSize: 12.5,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        key: const ValueKey('reader_guide_got_it_button'),
                        onPressed: onDismiss,
                        child: const Text('Got it'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ZoneCell extends StatelessWidget {
  const _ZoneCell({
    required this.label,
    required this.icon,
    required this.accent,
    required this.highlight,
  });

  final String label;
  final IconData icon;
  final Color accent;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: highlight
            ? accent.withValues(alpha: 0.22)
            : Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: highlight
              ? accent.withValues(alpha: 0.72)
              : Colors.white.withValues(alpha: 0.22),
          width: highlight ? 1.5 : 1,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            icon,
            size: 20,
            color: highlight ? accent : Colors.white,
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              label,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: highlight ? Colors.white : const Color(0xFFE7E2D8),
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EdgeHintPill extends StatelessWidget {
  const _EdgeHintPill({
    required this.icon,
    required this.text,
    required this.accent,
  });

  final IconData icon;
  final String text;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: accent.withValues(alpha: 0.65)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: Colors.white),
          const SizedBox(width: 5),
          Text(
            text,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
