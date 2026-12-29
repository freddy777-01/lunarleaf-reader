import 'package:flutter/material.dart';

import '../../models/tts_autoscroll_models.dart';

/// Moon+ Reader's signature Rolling Blind sweeping reading curtain.
class RollingBlindCurtain extends StatelessWidget {
  const RollingBlindCurtain({
    super.key,
    required this.progress,
    required this.accentColor,
    required this.isDarkPage,
  });

  /// Vertical sweep position from 0.0 (top) to 1.0 (bottom).
  final double progress;
  final Color accentColor;
  final bool isDarkPage;

  @override
  Widget build(BuildContext context) {
    final clamped = progress.clamp(0.0, 1.0);
    return IgnorePointer(
      key: const ValueKey('rolling_blind_curtain'),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final lineY = constraints.maxHeight * clamped;
          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: lineY,
                child: ColoredBox(
                  color: (isDarkPage ? Colors.white : Colors.black)
                      .withValues(alpha: 0.06),
                ),
              ),
              Positioned(
                top: lineY.clamp(0.0, (constraints.maxHeight - 3).clamp(0.0, double.infinity)),
                left: 0,
                right: 0,
                child: Container(
                  height: 2.5,
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.82),
                    boxShadow: [
                      BoxShadow(
                        color: accentColor.withValues(alpha: 0.35),
                        blurRadius: 6,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Compact floating Auto-Scroll control bar for live speed, mode & pause control.
class AutoScrollControlBar extends StatelessWidget {
  const AutoScrollControlBar({
    super.key,
    required this.settings,
    required this.isPaused,
    required this.onTogglePause,
    required this.onSpeedChanged,
    required this.onModeChanged,
    required this.onStop,
  });

  final AutoScrollSettings settings;
  final bool isPaused;
  final VoidCallback onTogglePause;
  final ValueChanged<double> onSpeedChanged;
  final ValueChanged<AutoScrollMode> onModeChanged;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      key: const ValueKey('autoscroll_control_bar'),
      elevation: 6,
      borderRadius: BorderRadius.circular(18),
      color: theme.colorScheme.surface.withValues(alpha: 0.96),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          children: [
            IconButton(
              key: const ValueKey('autoscroll_pause_button'),
              visualDensity: VisualDensity.compact,
              tooltip: isPaused ? 'Resume auto-scroll' : 'Pause auto-scroll',
              onPressed: onTogglePause,
              icon: Icon(
                isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
              ),
            ),
            PopupMenuButton<AutoScrollMode>(
              tooltip: 'Auto-scroll mode',
              onSelected: onModeChanged,
              itemBuilder: (_) => [
                for (final mode in AutoScrollMode.values)
                  PopupMenuItem(
                    value: mode,
                    child: Row(
                      children: [
                        Expanded(child: Text(mode.label)),
                        if (settings.mode == mode)
                          Icon(
                            Icons.check,
                            size: 16,
                            color: theme.colorScheme.primary,
                          ),
                      ],
                    ),
                  ),
              ],
              child: Chip(
                label: Text(
                  settings.mode.label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                visualDensity: VisualDensity.compact,
              ),
            ),
            Expanded(
              child: Slider(
                value: settings.speed,
                min: 1.0,
                max: 10.0,
                divisions: 18,
                label: 'Speed ${settings.speed.toStringAsFixed(1)}',
                onChanged: onSpeedChanged,
              ),
            ),
            Text(
              '${settings.speed.toStringAsFixed(1)}x',
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            IconButton(
              key: const ValueKey('autoscroll_stop_button'),
              visualDensity: VisualDensity.compact,
              tooltip: 'Stop auto-scroll',
              onPressed: onStop,
              icon: const Icon(Icons.close_rounded, size: 20),
            ),
          ],
        ),
      ),
    );
  }
}
