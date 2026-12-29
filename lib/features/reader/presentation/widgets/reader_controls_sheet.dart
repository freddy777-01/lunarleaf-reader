import 'package:flutter/material.dart';

import '../../models/reader_controls_config.dart';

/// Moon+ Reader Controls & Ergonomics sheet featuring:
/// - Visual 3x3 Tap-Zone Grid Editor + 4 presets
/// - Left/Right Edge Slide & Vertical Swipe gesture mapping
/// - Pinch-to-Zoom & Software Ultra-Dim Brightness
/// - Hardware Volume / Bluetooth Key bindings
/// - Keep Screen Awake timeout & Eye-Rest Reminder alerts
class ReaderControlsSheet extends StatefulWidget {
  const ReaderControlsSheet({
    super.key,
    required this.config,
    required this.onChanged,
    required this.onPreviewEyeRest,
    this.onShowGestureGuide,
  });

  final ReaderControlsConfig config;
  final ValueChanged<ReaderControlsConfig> onChanged;
  final VoidCallback onPreviewEyeRest;
  final VoidCallback? onShowGestureGuide;

  @override
  State<ReaderControlsSheet> createState() => _ReaderControlsSheetState();
}

class _ReaderControlsSheetState extends State<ReaderControlsSheet> {
  late ReaderControlsConfig _config;

  @override
  void initState() {
    super.initState();
    _config = widget.config;
  }

  void _update(ReaderControlsConfig next) {
    setState(() => _config = next);
    widget.onChanged(next);
  }

  Future<void> _pickCommandForZone(int zoneIndex) async {
    final chosen = await showDialog<ReaderCommand>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Assign Tap Zone ${zoneIndex + 1}'),
        children: [
          for (final cmd in ReaderCommand.values)
            SimpleDialogOption(
              key: ValueKey('zone_cmd_${cmd.id}'),
              onPressed: () => Navigator.of(ctx).pop(cmd),
              child: Row(
                children: [
                  Icon(cmd.icon, size: 18),
                  const SizedBox(width: 12),
                  Expanded(child: Text(cmd.label)),
                  if (_config.commandForZone(zoneIndex) == cmd)
                    Icon(
                      Icons.check,
                      size: 18,
                      color: Theme.of(ctx).colorScheme.primary,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
    if (chosen != null) {
      _update(_config.withZoneCommand(zoneIndex, chosen));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      maxChildSize: 0.94,
      builder: (_, scrollCtrl) => ListView(
        controller: scrollCtrl,
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          Text(
            'Controls, Gestures & Ergonomics',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Tap any zone in the 3×3 grid to customize its reader action.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (widget.onShowGestureGuide != null) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const ValueKey('controls_show_gesture_guide_button'),
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onShowGestureGuide!();
                },
                icon: const Icon(Icons.grid_view_rounded, size: 17),
                label: const Text('Show Tap-Zone & Gesture Guide'),
              ),
            ),
          ],
          const SizedBox(height: 12),

          // Tap-zone quick presets
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final preset in TapZonePreset.values)
                ActionChip(
                  label: Text(preset.label),
                  onPressed: () => _update(
                    _config.copyWith(
                      tapZones: ReaderControlsConfig.zonesForPreset(preset),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),

          // Interactive Visual 3x3 Tap-Zone Grid
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: 9,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 1.55,
            ),
            itemBuilder: (_, idx) {
              final cmd = _config.commandForZone(idx);
              final isCenter = idx == 4;
              return InkWell(
                key: ValueKey('tap_zone_cell_$idx'),
                onTap: () => _pickCommandForZone(idx),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: isCenter
                        ? theme.colorScheme.primaryContainer.withValues(alpha: 0.55)
                        : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
                    border: Border.all(
                      color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
                    ),
                  ),
                  padding: const EdgeInsets.all(6),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(cmd.icon, size: 18),
                      const SizedBox(height: 4),
                      Text(
                        cmd.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),

          const Divider(height: 28),
          Text(
            'Edge Slide & Touch Gestures',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),

          _EdgeActionRow(
            label: 'Left-Edge Slide',
            value: _config.leftEdgeAction,
            onChanged: (v) => _update(_config.copyWith(leftEdgeAction: v)),
          ),
          _EdgeActionRow(
            label: 'Right-Edge Slide',
            value: _config.rightEdgeAction,
            onChanged: (v) => _update(_config.copyWith(rightEdgeAction: v)),
          ),
          _CommandDropdownRow(
            label: 'Swipe Up',
            value: _config.swipeUpAction,
            onChanged: (v) => _update(_config.copyWith(swipeUpAction: v)),
          ),
          _CommandDropdownRow(
            label: 'Swipe Down',
            value: _config.swipeDownAction,
            onChanged: (v) => _update(_config.copyWith(swipeDownAction: v)),
          ),

          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Pinch-to-Zoom Font Size'),
            subtitle: const Text('Two-finger pinch scales text size live'),
            value: _config.pinchToZoomFont,
            onChanged: (v) => _update(_config.copyWith(pinchToZoomFont: v)),
          ),

          Row(
            children: [
              const SizedBox(
                width: 112,
                child: Text('Dimmer Level', style: TextStyle(fontSize: 13)),
              ),
              Expanded(
                child: Slider(
                  value: _config.softwareBrightness,
                  min: 0.15,
                  max: 1.0,
                  divisions: 17,
                  label: '${(_config.softwareBrightness * 100).round()}%',
                  onChanged: (v) =>
                      _update(_config.copyWith(softwareBrightness: v)),
                ),
              ),
              SizedBox(
                width: 44,
                child: Text(
                  '${(_config.softwareBrightness * 100).round()}%',
                  textAlign: TextAlign.end,
                  style: theme.textTheme.labelSmall,
                ),
              ),
            ],
          ),

          const Divider(height: 28),
          Text(
            'Hardware Keys',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Volume Keys Turn Pages'),
            subtitle: const Text('Use Volume Up / Down while reading'),
            value: _config.volumeKeysTurnPages,
            onChanged: (v) => _update(_config.copyWith(volumeKeysTurnPages: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Invert Volume Keys'),
            subtitle: const Text('Volume Up = Next, Volume Down = Previous'),
            value: _config.invertVolumeKeys,
            onChanged: _config.volumeKeysTurnPages
                ? (v) => _update(_config.copyWith(invertVolumeKeys: v))
                : null,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Bluetooth / Keyboard / Remote Keys'),
            subtitle: const Text('Arrow keys, Page Up/Down, Space & media buttons'),
            value: _config.bluetoothKeysEnabled,
            onChanged: (v) =>
                _update(_config.copyWith(bluetoothKeysEnabled: v)),
          ),

          const Divider(height: 28),
          Text(
            'Screen & Eye-Care Ergonomics',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          const Text('Keep Screen Awake', style: TextStyle(fontSize: 13)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final entry in const [
                (0, 'System'),
                (5, '5 min'),
                (10, '10 min'),
                (30, '30 min'),
                (-1, 'Always'),
              ])
                ChoiceChip(
                  label: Text(entry.$2),
                  selected: _config.keepScreenAwakeMinutes == entry.$1,
                  onSelected: (_) => _update(
                    _config.copyWith(keepScreenAwakeMinutes: entry.$1),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Eye-Rest Reminder', style: TextStyle(fontSize: 13)),
              TextButton(
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onPreviewEyeRest();
                },
                child: const Text('Preview Alert'),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final mins in const [0, 15, 30, 45, 60])
                ChoiceChip(
                  label: Text(mins == 0 ? 'Off' : '$mins min'),
                  selected: _config.eyeRestIntervalMinutes == mins,
                  onSelected: (_) => _update(
                    _config.copyWith(eyeRestIntervalMinutes: mins),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EdgeActionRow extends StatelessWidget {
  const _EdgeActionRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final EdgeGestureAction value;
  final ValueChanged<EdgeGestureAction> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
        DropdownButton<EdgeGestureAction>(
          value: value,
          underline: const SizedBox.shrink(),
          items: [
            for (final action in EdgeGestureAction.values)
              DropdownMenuItem(value: action, child: Text(action.label)),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ],
    );
  }
}

class _CommandDropdownRow extends StatelessWidget {
  const _CommandDropdownRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final ReaderCommand value;
  final ValueChanged<ReaderCommand> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
        DropdownButton<ReaderCommand>(
          value: value,
          underline: const SizedBox.shrink(),
          items: [
            for (final cmd in ReaderCommand.values)
              DropdownMenuItem(value: cmd, child: Text(cmd.label)),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ],
    );
  }
}
