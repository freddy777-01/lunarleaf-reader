import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../models/reader_controls_config.dart';
import 'reader_brightness_dock.dart';

enum _ActiveDragKind { none, pending, leftEdge, rightEdge, centerSwipe, pinch }

/// Unified LunarLeaf Reader gesture surface handling:
/// - 9-zone Tap Grid
/// - Left & Right edge vertical slide gestures (brightness / font / blue-light)
///   in both Paginated and Continuous Scroll modes
/// - Center & edge-initiated horizontal page-opening swipes with live drag progress
/// - Vertical swipes & two-finger pinch-to-zoom font scaling
/// with the floating bottom Lunar Lumina interactive dock.
class ReaderGestureLayer extends StatefulWidget {
  const ReaderGestureLayer({
    super.key,
    required this.config,
    required this.isPaginated,
    required this.isRtl,
    required this.currentFontSize,
    required this.currentBlueLight,
    required this.onCommand,
    required this.onSoftwareBrightnessChanged,
    required this.onFontSizeChanged,
    required this.onBlueLightChanged,
    required this.onUserInteraction,
    this.controlsVisible = false,
    this.onHorizontalDragProgress,
    this.onHorizontalDragFinished,
    required this.child,
  });

  final ReaderControlsConfig config;
  final bool isPaginated;
  final bool isRtl;
  final double currentFontSize;
  final double currentBlueLight;
  final bool controlsVisible;
  final ValueChanged<ReaderCommand> onCommand;
  final ValueChanged<double> onSoftwareBrightnessChanged;
  final ValueChanged<double> onFontSizeChanged;
  final ValueChanged<double> onBlueLightChanged;
  final VoidCallback onUserInteraction;

  /// Emits signed normalized horizontal drag progress in `[-0.98, 0.98]` while
  /// the user drags horizontally in paginated mode (for live page-opening effect).
  final ValueChanged<double>? onHorizontalDragProgress;

  /// Called when a horizontal drag finishes (so live drag preview clears cleanly).
  final VoidCallback? onHorizontalDragFinished;

  final Widget child;

  @override
  State<ReaderGestureLayer> createState() => _ReaderGestureLayerState();
}

class _ReaderGestureLayerState extends State<ReaderGestureLayer> {
  static const Duration _hudLingerDuration = Duration(milliseconds: 2600);

  /// Narrow vertical-only edge strip width used in continuous scroll mode so
  /// left/right edge brightness, font-size, and blue-light slides work cleanly
  /// without stealing normal vertical scrolling in the middle of the page.
  static const double scrollEdgeStripWidth = 30.0;

  _ActiveDragKind _dragKind = _ActiveDragKind.none;
  Offset _startFocal = Offset.zero;
  Offset _lastFocal = Offset.zero;
  Size _viewportSize = Size.zero;
  double _initialFontSize = 18.0;
  double _initialBrightness = 1.0;
  double _initialBlueLight = 0.0;
  ReaderHudMode? _activeHudMode;
  Timer? _hudDismissTimer;

  @override
  void dispose() {
    _hudDismissTimer?.cancel();
    super.dispose();
  }

  void _showHudMode(ReaderHudMode mode) {
    _hudDismissTimer?.cancel();
    if (_activeHudMode != mode) {
      setState(() => _activeHudMode = mode);
    }
  }

  void _scheduleHudDismiss() {
    _hudDismissTimer?.cancel();
    if (_activeHudMode == null) return;
    _hudDismissTimer = Timer(_hudLingerDuration, () {
      if (mounted && _activeHudMode != null) {
        setState(() => _activeHudMode = null);
      }
    });
  }

  void _dismissHudNow() {
    _hudDismissTimer?.cancel();
    if (_activeHudMode != null) {
      setState(() => _activeHudMode = null);
    }
  }

  void _handleTapUp(TapUpDetails details, Size size) {
    widget.onUserInteraction();
    _dismissHudNow();

    // Moon+ Reader behavior: when the top/bottom overlay bars are open,
    // a single tap anywhere on the reading page immediately dismisses them
    // back into clean full-screen reading view.
    if (widget.controlsVisible) {
      widget.onCommand(ReaderCommand.toggleMenu);
      return;
    }

    final rawIdx = ReaderControlsConfig.resolveZoneIndex(
      details.localPosition,
      size,
    );
    var cmd = widget.config.commandForZone(rawIdx);

    // In continuous vertical scroll mode, page-turn tap zones act as
    // single-tap menu toggle so tapping anywhere reveals the top/bottom bars.
    if (!widget.isPaginated) {
      if (cmd == ReaderCommand.nextPage ||
          cmd == ReaderCommand.prevPage ||
          cmd == ReaderCommand.none) {
        cmd = ReaderCommand.toggleMenu;
      }
    } else if (widget.isRtl) {
      // In RTL paginated books, mirror horizontal page-turn taps intuitively.
      if (cmd == ReaderCommand.nextPage) {
        cmd = ReaderCommand.prevPage;
      } else if (cmd == ReaderCommand.prevPage) {
        cmd = ReaderCommand.nextPage;
      }
    }

    if (cmd != ReaderCommand.none) {
      widget.onCommand(cmd);
    }
  }

  void _handleScaleStart(ScaleStartDetails details, Size size) {
    widget.onUserInteraction();
    _viewportSize = size;
    _startFocal = details.localFocalPoint;
    _lastFocal = details.localFocalPoint;
    _initialFontSize = widget.currentFontSize;
    _initialBrightness = widget.config.softwareBrightness;
    _initialBlueLight = widget.currentBlueLight;

    if (details.pointerCount >= 2 && widget.config.pinchToZoomFont) {
      _dragKind = _ActiveDragKind.pinch;
      return;
    }

    // Defer locking edge vs horizontal page-turn until we see drag direction,
    // so swiping right-to-left starting from the right edge opens the page!
    _dragKind = _ActiveDragKind.pending;
  }

  void _handleScaleUpdate(ScaleUpdateDetails details, Size size) {
    _viewportSize = size;
    _lastFocal = details.localFocalPoint;

    if (details.pointerCount >= 2 && widget.config.pinchToZoomFont) {
      if (_dragKind == _ActiveDragKind.centerSwipe) {
        widget.onHorizontalDragFinished?.call();
      }
      _dragKind = _ActiveDragKind.pinch;
    }

    if (_dragKind == _ActiveDragKind.pinch) {
      final scaled = (_initialFontSize * details.scale).clamp(12.0, 34.0);
      widget.onFontSizeChanged(scaled);
      _showHudMode(ReaderHudMode.fontSize);
      return;
    }

    final delta = details.localFocalPoint - _startFocal;

    if (_dragKind == _ActiveDragKind.pending) {
      if (delta.distance < 8.0) return;
      final isHorizontal = delta.dx.abs() >= delta.dy.abs();
      if (isHorizontal) {
        _dragKind = _ActiveDragKind.centerSwipe;
      } else {
        final xRatio = _startFocal.dx / (size.width > 0 ? size.width : 1.0);
        if (xRatio <= 0.18 &&
            widget.config.leftEdgeAction != EdgeGestureAction.none) {
          _dragKind = _ActiveDragKind.leftEdge;
        } else if (xRatio >= 0.82 &&
            widget.config.rightEdgeAction != EdgeGestureAction.none) {
          _dragKind = _ActiveDragKind.rightEdge;
        } else {
          _dragKind = _ActiveDragKind.centerSwipe;
        }
      }
    }

    if (_dragKind == _ActiveDragKind.centerSwipe) {
      if (widget.isPaginated &&
          delta.dx.abs() >= delta.dy.abs() &&
          size.width > 0) {
        final progress = (delta.dx / size.width).clamp(-0.98, 0.98);
        widget.onHorizontalDragProgress?.call(progress);
      }
      return;
    }

    if (_dragKind == _ActiveDragKind.leftEdge ||
        _dragKind == _ActiveDragKind.rightEdge) {
      final dy = _startFocal.dy - details.localFocalPoint.dy; // drag up = positive
      final normalizedDelta = dy / (size.height * 0.6);
      final action = _dragKind == _ActiveDragKind.leftEdge
          ? widget.config.leftEdgeAction
          : widget.config.rightEdgeAction;
      _applyEdgeAction(action, normalizedDelta);
    }
  }

  void _applyEdgeAction(EdgeGestureAction action, double normalizedDelta) {
    switch (action) {
      case EdgeGestureAction.none:
        return;
      case EdgeGestureAction.brightness:
        final next = (_initialBrightness + normalizedDelta).clamp(0.15, 1.0);
        widget.onSoftwareBrightnessChanged(next);
        _showHudMode(ReaderHudMode.brightness);
      case EdgeGestureAction.fontSize:
        final next = (_initialFontSize + normalizedDelta * 14).clamp(12.0, 34.0);
        widget.onFontSizeChanged(next);
        _showHudMode(ReaderHudMode.fontSize);
      case EdgeGestureAction.blueLight:
        final next = (_initialBlueLight + normalizedDelta).clamp(0.0, 0.95);
        widget.onBlueLightChanged(next);
        _showHudMode(ReaderHudMode.blueLight);
    }
  }

  void _handleScaleEnd(ScaleEndDetails details) {
    if (_dragKind == _ActiveDragKind.centerSwipe && widget.isPaginated) {
      final delta = _lastFocal - _startFocal;
      final velocity = details.velocity.pixelsPerSecond;
      final isHorizontal = delta.dx.abs() >= delta.dy.abs();
      final thresholdPx = (_viewportSize.width * 0.15).clamp(36.0, 72.0);

      widget.onHorizontalDragFinished?.call();

      if (isHorizontal &&
          (delta.dx.abs() > thresholdPx || velocity.dx.abs() > 260)) {
        final swipedLeft = delta.dx < 0;
        if (swipedLeft) {
          widget.onCommand(
            widget.isRtl ? ReaderCommand.prevPage : ReaderCommand.nextPage,
          );
        } else {
          widget.onCommand(
            widget.isRtl ? ReaderCommand.nextPage : ReaderCommand.prevPage,
          );
        }
      } else if (!isHorizontal &&
          (delta.dy.abs() > 56 || velocity.dy.abs() > 320)) {
        final swipedUp = delta.dy < 0;
        final cmd = swipedUp
            ? widget.config.swipeUpAction
            : widget.config.swipeDownAction;
        if (cmd != ReaderCommand.none) {
          widget.onCommand(cmd);
        }
      }
    }

    _dragKind = _ActiveDragKind.none;
    _scheduleHudDismiss();
  }

  void _handleEdgeVerticalDragStart(
    DragStartDetails details,
    Size size,
    bool isLeft,
  ) {
    widget.onUserInteraction();
    _viewportSize = size;
    _startFocal = details.localPosition;
    _lastFocal = details.localPosition;
    _initialFontSize = widget.currentFontSize;
    _initialBrightness = widget.config.softwareBrightness;
    _initialBlueLight = widget.currentBlueLight;
    _dragKind = isLeft ? _ActiveDragKind.leftEdge : _ActiveDragKind.rightEdge;
  }

  void _handleEdgeVerticalDragUpdate(
    DragUpdateDetails details,
    Size size,
    EdgeGestureAction action,
  ) {
    _viewportSize = size;
    _lastFocal = details.localPosition;
    final dy = _startFocal.dy - details.localPosition.dy; // drag up = positive
    final divisor = size.height > 0 ? size.height * 0.6 : 360.0;
    _applyEdgeAction(action, dy / divisor);
  }

  void _handleEdgeVerticalDragEnd() {
    _dragKind = _ActiveDragKind.none;
    _scheduleHudDismiss();
  }

  Widget _buildScrollEdgeStrip({
    required Key key,
    required bool isLeft,
    required Size viewportSize,
    required EdgeGestureAction action,
  }) {
    final stripWidth = scrollEdgeStripWidth.clamp(0.0, viewportSize.width * 0.2);
    return Positioned(
      left: isLeft ? 0 : null,
      right: isLeft ? null : 0,
      top: 0,
      bottom: 0,
      width: stripWidth,
      child: GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onTapUp: (d) {
          final mappedLocal = Offset(
            isLeft
                ? d.localPosition.dx
                : (viewportSize.width - stripWidth + d.localPosition.dx),
            d.localPosition.dy,
          );
          _handleTapUp(
            TapUpDetails(
              kind: d.kind,
              globalPosition: d.globalPosition,
              localPosition: mappedLocal,
            ),
            viewportSize,
          );
        },
        onVerticalDragStart: (d) =>
            _handleEdgeVerticalDragStart(d, viewportSize, isLeft),
        onVerticalDragUpdate: (d) =>
            _handleEdgeVerticalDragUpdate(d, viewportSize, action),
        onVerticalDragEnd: (_) => _handleEdgeVerticalDragEnd(),
        onVerticalDragCancel: _handleEdgeVerticalDragEnd,
      ),
    );
  }

  Widget _buildActiveDock(ReaderHudMode mode) {
    return switch (mode) {
      ReaderHudMode.brightness => ReaderEdgeHudDock(
          mode: ReaderHudMode.brightness,
          value: widget.config.softwareBrightness,
          min: 0.15,
          max: 1.0,
          step: 0.05,
          onChanged: widget.onSoftwareBrightnessChanged,
          onReset: () => widget.onSoftwareBrightnessChanged(1.0),
          onInteraction: () {
            widget.onUserInteraction();
            _scheduleHudDismiss();
          },
          onOpenSettings: () {
            _dismissHudNow();
            widget.onCommand(ReaderCommand.openControls);
          },
        ),
      ReaderHudMode.fontSize => ReaderEdgeHudDock(
          mode: ReaderHudMode.fontSize,
          value: widget.currentFontSize,
          min: 12.0,
          max: 34.0,
          step: 1.0,
          onChanged: widget.onFontSizeChanged,
          onReset: () => widget.onFontSizeChanged(18.0),
          onInteraction: () {
            widget.onUserInteraction();
            _scheduleHudDismiss();
          },
          onOpenSettings: () {
            _dismissHudNow();
            widget.onCommand(ReaderCommand.openControls);
          },
        ),
      ReaderHudMode.blueLight => ReaderEdgeHudDock(
          mode: ReaderHudMode.blueLight,
          value: widget.currentBlueLight,
          min: 0.0,
          max: 0.95,
          step: 0.05,
          onChanged: widget.onBlueLightChanged,
          onReset: () => widget.onBlueLightChanged(0.0),
          onInteraction: () {
            widget.onUserInteraction();
            _scheduleHudDismiss();
          },
          onOpenSettings: () {
            _dismissHudNow();
            widget.onCommand(ReaderCommand.openControls);
          },
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final showLeftScrollStrip = !widget.isPaginated &&
            widget.config.leftEdgeAction != EdgeGestureAction.none;
        final showRightScrollStrip = !widget.isPaginated &&
            widget.config.rightEdgeAction != EdgeGestureAction.none;
        final activeMode = _activeHudMode;

        return Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              key: const ValueKey('reader_gesture_surface'),
              behavior: HitTestBehavior.translucent,
              onTapUp: (d) => _handleTapUp(d, size),
              onScaleStart: widget.isPaginated
                  ? (d) => _handleScaleStart(d, size)
                  : null,
              onScaleUpdate: widget.isPaginated
                  ? (d) => _handleScaleUpdate(d, size)
                  : null,
              onScaleEnd: widget.isPaginated ? _handleScaleEnd : null,
              child: widget.child,
            ),
            if (showLeftScrollStrip)
              _buildScrollEdgeStrip(
                key: const ValueKey('reader_left_edge_strip'),
                isLeft: true,
                viewportSize: size,
                action: widget.config.leftEdgeAction,
              ),
            if (showRightScrollStrip)
              _buildScrollEdgeStrip(
                key: const ValueKey('reader_right_edge_strip'),
                isLeft: false,
                viewportSize: size,
                action: widget.config.rightEdgeAction,
              ),
            if (activeMode != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: _buildActiveDock(activeMode),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Thin vertical-only brightness slide strips for scrollable readers (such as
/// the PDF reader) that honor the user's Left-Edge / Right-Edge brightness
/// configuration and display the floating bottom Lunar Lumina brightness dock.
class ReaderBrightnessEdgeStrips extends StatefulWidget {
  const ReaderBrightnessEdgeStrips({
    super.key,
    required this.config,
    required this.onBrightnessChanged,
    this.enabled = true,
    this.onTap,
    this.onOpenSettings,
  });

  final ReaderControlsConfig config;
  final ValueChanged<double> onBrightnessChanged;
  final bool enabled;
  final VoidCallback? onTap;
  final VoidCallback? onOpenSettings;

  @override
  State<ReaderBrightnessEdgeStrips> createState() =>
      _ReaderBrightnessEdgeStripsState();
}

class _ReaderBrightnessEdgeStripsState
    extends State<ReaderBrightnessEdgeStrips> {
  static const Duration _hudLingerDuration = Duration(milliseconds: 2600);

  double _startDy = 0.0;
  double _initialBrightness = 1.0;
  bool _dockVisible = false;
  Timer? _dismissTimer;

  @override
  void dispose() {
    _dismissTimer?.cancel();
    super.dispose();
  }

  void _startDrag(DragStartDetails details) {
    _dismissTimer?.cancel();
    _startDy = details.localPosition.dy;
    _initialBrightness = widget.config.softwareBrightness;
  }

  void _updateDrag(DragUpdateDetails details, double viewportHeight) {
    _dismissTimer?.cancel();
    final dy = _startDy - details.localPosition.dy;
    final divisor = viewportHeight > 0 ? viewportHeight * 0.6 : 360.0;
    final next = (_initialBrightness + dy / divisor).clamp(0.15, 1.0);
    widget.onBrightnessChanged(next);
    if (!_dockVisible) {
      setState(() => _dockVisible = true);
    }
  }

  void _scheduleDismiss() {
    _dismissTimer?.cancel();
    if (!_dockVisible) return;
    _dismissTimer = Timer(_hudLingerDuration, () {
      if (mounted && _dockVisible) {
        setState(() => _dockVisible = false);
      }
    });
  }

  void _dismissNow() {
    _dismissTimer?.cancel();
    if (_dockVisible) {
      setState(() => _dockVisible = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return const SizedBox.shrink();
    final showLeft = widget.config.leftEdgeAction == EdgeGestureAction.brightness;
    final showRight =
        widget.config.rightEdgeAction == EdgeGestureAction.brightness;
    if (!showLeft && !showRight) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final stripWidth = _ReaderGestureLayerState.scrollEdgeStripWidth
            .clamp(0.0, constraints.maxWidth * 0.2);
        return Stack(
          fit: StackFit.expand,
          children: [
            if (showLeft)
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: stripWidth,
                child: GestureDetector(
                  key: const ValueKey('pdf_left_brightness_strip'),
                  behavior: HitTestBehavior.opaque,
                  dragStartBehavior: DragStartBehavior.down,
                  onTap: () {
                    _dismissNow();
                    widget.onTap?.call();
                  },
                  onVerticalDragStart: _startDrag,
                  onVerticalDragUpdate: (d) =>
                      _updateDrag(d, constraints.maxHeight),
                  onVerticalDragEnd: (_) => _scheduleDismiss(),
                  onVerticalDragCancel: _scheduleDismiss,
                ),
              ),
            if (showRight)
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: stripWidth,
                child: GestureDetector(
                  key: const ValueKey('pdf_right_brightness_strip'),
                  behavior: HitTestBehavior.opaque,
                  dragStartBehavior: DragStartBehavior.down,
                  onTap: () {
                    _dismissNow();
                    widget.onTap?.call();
                  },
                  onVerticalDragStart: _startDrag,
                  onVerticalDragUpdate: (d) =>
                      _updateDrag(d, constraints.maxHeight),
                  onVerticalDragEnd: (_) => _scheduleDismiss(),
                  onVerticalDragCancel: _scheduleDismiss,
                ),
              ),
            if (_dockVisible)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: ReaderEdgeHudDock(
                  hudKey: const ValueKey('pdf_brightness_hud'),
                  mode: ReaderHudMode.brightness,
                  value: widget.config.softwareBrightness,
                  min: 0.15,
                  max: 1.0,
                  step: 0.05,
                  onChanged: widget.onBrightnessChanged,
                  onReset: () => widget.onBrightnessChanged(1.0),
                  onInteraction: _scheduleDismiss,
                  onOpenSettings: widget.onOpenSettings == null
                      ? null
                      : () {
                          _dismissNow();
                          widget.onOpenSettings!();
                        },
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Ultra-dim software brightness veil below system minimum (1.0 = off, 0.15 = 85% dim).
class SoftwareDimmerOverlay extends StatelessWidget {
  const SoftwareDimmerOverlay({
    super.key,
    required this.brightness,
  });

  final double brightness;

  @override
  Widget build(BuildContext context) {
    final dimOpacity = (1.0 - brightness.clamp(0.15, 1.0)).clamp(0.0, 0.85);
    if (dimOpacity <= 0.005) return const SizedBox.shrink();
    return IgnorePointer(
      key: const ValueKey('software_dimmer_overlay'),
      child: ColoredBox(color: Colors.black.withValues(alpha: dimOpacity)),
    );
  }
}
