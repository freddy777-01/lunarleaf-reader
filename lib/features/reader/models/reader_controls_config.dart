import 'package:flutter/material.dart';

/// All reader actions that can be mapped to 9-zone taps, swipes, or hardware keys.
enum ReaderCommand {
  none('none', 'None', Icons.do_not_disturb_alt_outlined),
  nextPage('next_page', 'Next Page', Icons.chevron_right_rounded),
  prevPage('prev_page', 'Prev Page', Icons.chevron_left_rounded),
  toggleMenu('toggle_menu', 'Menu', Icons.menu_rounded),
  toggleDayNight('toggle_day_night', 'Day / Night', Icons.brightness_6_outlined),
  openToc('open_toc', 'TOC', Icons.toc_rounded),
  openSearch('open_search', 'Search', Icons.search_rounded),
  openVisualSettings('open_visual', 'Display', Icons.tune_rounded),
  openControls('open_controls', 'Controls', Icons.touch_app_outlined),
  quickBookmark('quick_bookmark', 'Bookmark', Icons.bookmark_add_outlined),
  toggleFullscreen('toggle_fullscreen', 'Fullscreen', Icons.fullscreen_rounded),
  brightnessUp('brightness_up', 'Bright +', Icons.brightness_high_outlined),
  brightnessDown('brightness_down', 'Bright -', Icons.brightness_low_outlined),
  fontSizeUp('font_up', 'Font +', Icons.text_increase_rounded),
  fontSizeDown('font_down', 'Font -', Icons.text_decrease_rounded),
  historyBack('history_back', 'Back Jump', Icons.undo_rounded),
  toggleAutoScroll('toggle_autoscroll', 'Auto-Scroll', Icons.play_circle_outline),
  toggleTts('toggle_tts', 'Read Aloud', Icons.headphones_outlined);

  const ReaderCommand(this.id, this.label, this.icon);

  final String id;
  final String label;
  final IconData icon;

  static ReaderCommand fromId(String? id) => ReaderCommand.values.firstWhere(
        (c) => c.id == id,
        orElse: () => ReaderCommand.none,
      );
}

enum EdgeGestureAction {
  brightness('brightness', 'Brightness / Dimmer'),
  fontSize('font_size', 'Font Size'),
  blueLight('blue_light', 'Blue-Light Filter'),
  none('none', 'Disabled');

  const EdgeGestureAction(this.id, this.label);
  final String id;
  final String label;

  static EdgeGestureAction fromId(String? id) =>
      EdgeGestureAction.values.firstWhere(
        (a) => a.id == id,
        orElse: () => EdgeGestureAction.none,
      );
}

enum TapZonePreset {
  classic('Classic'),
  oneHandRight('Right-Hand'),
  oneHandLeft('Left-Hand'),
  topBottom('Top / Bottom');

  const TapZonePreset(this.label);
  final String label;
}

/// Complete Moon+ Reader controls, 9-zone tap grid, gestures, hardware keys,
/// and screen/eye-care ergonomics configuration.
class ReaderControlsConfig {
  const ReaderControlsConfig({
    this.tapZones = defaultClassicTapZones,
    this.leftEdgeAction = EdgeGestureAction.brightness,
    this.rightEdgeAction = EdgeGestureAction.fontSize,
    this.softwareBrightness = 1.0,
    this.swipeUpAction = ReaderCommand.toggleDayNight,
    this.swipeDownAction = ReaderCommand.quickBookmark,
    this.pinchToZoomFont = true,
    this.volumeKeysTurnPages = true,
    this.invertVolumeKeys = false,
    this.bluetoothKeysEnabled = true,
    this.keepScreenAwakeMinutes = 10,
    this.eyeRestIntervalMinutes = 0,
  });

  static const String storageKey = 'reader_controls_config_v1';

  /// 3x3 row-major grid:
  /// [0: TL, 1: TC, 2: TR]
  /// [3: ML, 4: MC, 5: MR]
  /// [6: BL, 7: BC, 8: BR]
  static const List<ReaderCommand> defaultClassicTapZones = [
    ReaderCommand.prevPage,
    ReaderCommand.toggleMenu,
    ReaderCommand.nextPage,
    ReaderCommand.prevPage,
    ReaderCommand.toggleMenu,
    ReaderCommand.nextPage,
    ReaderCommand.prevPage,
    ReaderCommand.nextPage,
    ReaderCommand.nextPage,
  ];

  static const List<ReaderCommand> oneHandRightTapZones = [
    ReaderCommand.toggleMenu,
    ReaderCommand.prevPage,
    ReaderCommand.nextPage,
    ReaderCommand.prevPage,
    ReaderCommand.nextPage,
    ReaderCommand.nextPage,
    ReaderCommand.prevPage,
    ReaderCommand.nextPage,
    ReaderCommand.nextPage,
  ];

  static const List<ReaderCommand> oneHandLeftTapZones = [
    ReaderCommand.nextPage,
    ReaderCommand.prevPage,
    ReaderCommand.toggleMenu,
    ReaderCommand.nextPage,
    ReaderCommand.nextPage,
    ReaderCommand.prevPage,
    ReaderCommand.nextPage,
    ReaderCommand.nextPage,
    ReaderCommand.prevPage,
  ];

  static const List<ReaderCommand> topBottomTapZones = [
    ReaderCommand.prevPage,
    ReaderCommand.prevPage,
    ReaderCommand.prevPage,
    ReaderCommand.prevPage,
    ReaderCommand.toggleMenu,
    ReaderCommand.nextPage,
    ReaderCommand.nextPage,
    ReaderCommand.nextPage,
    ReaderCommand.nextPage,
  ];

  static List<ReaderCommand> zonesForPreset(TapZonePreset preset) =>
      switch (preset) {
        TapZonePreset.classic => defaultClassicTapZones,
        TapZonePreset.oneHandRight => oneHandRightTapZones,
        TapZonePreset.oneHandLeft => oneHandLeftTapZones,
        TapZonePreset.topBottom => topBottomTapZones,
      };

  final List<ReaderCommand> tapZones;
  final EdgeGestureAction leftEdgeAction;
  final EdgeGestureAction rightEdgeAction;

  /// 1.0 = normal brightness (no software dimmer veil), down to 0.15 = ultra-dim.
  final double softwareBrightness;

  final ReaderCommand swipeUpAction;
  final ReaderCommand swipeDownAction;
  final bool pinchToZoomFont;

  final bool volumeKeysTurnPages;
  final bool invertVolumeKeys;
  final bool bluetoothKeysEnabled;

  /// `0` = system default, `-1` = always on while reading, `> 0` = minutes timeout.
  final int keepScreenAwakeMinutes;

  /// `0` = disabled, `> 0` = remind every N minutes (15, 30, 45, 60).
  final int eyeRestIntervalMinutes;

  /// Maps a tap at `(dx, dy)` within `(width, height)` to a 0..8 grid index.
  static int resolveZoneIndex(Offset localPosition, Size size) {
    final col = ((localPosition.dx / size.width) * 3).floor().clamp(0, 2);
    final row = ((localPosition.dy / size.height) * 3).floor().clamp(0, 2);
    return row * 3 + col;
  }

  ReaderCommand commandForZone(int index) {
    if (index < 0 || index >= tapZones.length) return ReaderCommand.none;
    return tapZones[index];
  }

  ReaderControlsConfig withZoneCommand(int index, ReaderCommand command) {
    final next = List<ReaderCommand>.from(tapZones);
    if (index >= 0 && index < next.length) {
      next[index] = command;
    }
    return copyWith(tapZones: next);
  }

  ReaderControlsConfig copyWith({
    List<ReaderCommand>? tapZones,
    EdgeGestureAction? leftEdgeAction,
    EdgeGestureAction? rightEdgeAction,
    double? softwareBrightness,
    ReaderCommand? swipeUpAction,
    ReaderCommand? swipeDownAction,
    bool? pinchToZoomFont,
    bool? volumeKeysTurnPages,
    bool? invertVolumeKeys,
    bool? bluetoothKeysEnabled,
    int? keepScreenAwakeMinutes,
    int? eyeRestIntervalMinutes,
  }) {
    return ReaderControlsConfig(
      tapZones: tapZones ?? this.tapZones,
      leftEdgeAction: leftEdgeAction ?? this.leftEdgeAction,
      rightEdgeAction: rightEdgeAction ?? this.rightEdgeAction,
      softwareBrightness: softwareBrightness ?? this.softwareBrightness,
      swipeUpAction: swipeUpAction ?? this.swipeUpAction,
      swipeDownAction: swipeDownAction ?? this.swipeDownAction,
      pinchToZoomFont: pinchToZoomFont ?? this.pinchToZoomFont,
      volumeKeysTurnPages: volumeKeysTurnPages ?? this.volumeKeysTurnPages,
      invertVolumeKeys: invertVolumeKeys ?? this.invertVolumeKeys,
      bluetoothKeysEnabled: bluetoothKeysEnabled ?? this.bluetoothKeysEnabled,
      keepScreenAwakeMinutes:
          keepScreenAwakeMinutes ?? this.keepScreenAwakeMinutes,
      eyeRestIntervalMinutes:
          eyeRestIntervalMinutes ?? this.eyeRestIntervalMinutes,
    );
  }

  Map<String, Object?> toJson() => {
        'tapZones': [for (final z in tapZones) z.id],
        'leftEdgeAction': leftEdgeAction.id,
        'rightEdgeAction': rightEdgeAction.id,
        'softwareBrightness': softwareBrightness,
        'swipeUpAction': swipeUpAction.id,
        'swipeDownAction': swipeDownAction.id,
        'pinchToZoomFont': pinchToZoomFont,
        'volumeKeysTurnPages': volumeKeysTurnPages,
        'invertVolumeKeys': invertVolumeKeys,
        'bluetoothKeysEnabled': bluetoothKeysEnabled,
        'keepScreenAwakeMinutes': keepScreenAwakeMinutes,
        'eyeRestIntervalMinutes': eyeRestIntervalMinutes,
      };

  factory ReaderControlsConfig.fromJson(Map<String, Object?> json) {
    final rawZones = json['tapZones'];
    var parsedZones = defaultClassicTapZones;
    if (rawZones is List && rawZones.length == 9) {
      parsedZones = [
        for (final item in rawZones) ReaderCommand.fromId(item?.toString()),
      ];
    }

    return ReaderControlsConfig(
      tapZones: parsedZones,
      leftEdgeAction:
          EdgeGestureAction.fromId(json['leftEdgeAction'] as String?),
      rightEdgeAction:
          EdgeGestureAction.fromId(json['rightEdgeAction'] as String?),
      softwareBrightness:
          (json['softwareBrightness'] as num?)?.toDouble().clamp(0.15, 1.0) ??
              1.0,
      swipeUpAction: ReaderCommand.fromId(json['swipeUpAction'] as String?),
      swipeDownAction: ReaderCommand.fromId(json['swipeDownAction'] as String?),
      pinchToZoomFont: (json['pinchToZoomFont'] as bool?) ?? true,
      volumeKeysTurnPages: (json['volumeKeysTurnPages'] as bool?) ?? true,
      invertVolumeKeys: (json['invertVolumeKeys'] as bool?) ?? false,
      bluetoothKeysEnabled: (json['bluetoothKeysEnabled'] as bool?) ?? true,
      keepScreenAwakeMinutes: (json['keepScreenAwakeMinutes'] as int?) ?? 10,
      eyeRestIntervalMinutes: (json['eyeRestIntervalMinutes'] as int?) ?? 0,
    );
  }
}
