import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Moon+ Reader style continuous vertical scroll view with elastic overscroll
/// animation and a circular progress loader at both the top and bottom edges.
///
/// Pulling past the top or bottom edge stretches the page elastically while a
/// compact circular loader sweeps to completion (0% → 100%) before smoothly
/// transitioning to the previous or next chapter. Even on the very first/last
/// chapter (top/bottom of the book), the elastic animation and circular loader
/// still display cleanly to give clear boundary feedback.
class ContinuousChapterScrollView extends StatefulWidget {
  const ContinuousChapterScrollView({
    super.key,
    required this.controller,
    required this.chapterIndex,
    required this.hasPreviousChapter,
    required this.hasNextChapter,
    required this.accentColor,
    required this.backgroundColor,
    required this.textColor,
    required this.padding,
    required this.itemCount,
    required this.itemBuilder,
    required this.onPreviousChapter,
    required this.onNextChapter,
    this.previousChapterTitle,
    this.nextChapterTitle,
    this.transitionKey,
    this.onTap,
    this.triggerDistance = 68.0,
  });

  final ScrollController controller;
  final int chapterIndex;
  final Object? transitionKey;
  final bool hasPreviousChapter;
  final bool hasNextChapter;
  final String? previousChapterTitle;
  final String? nextChapterTitle;
  final Color accentColor;
  final Color backgroundColor;
  final Color textColor;
  final EdgeInsetsGeometry padding;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final Future<void> Function() onPreviousChapter;
  final Future<void> Function() onNextChapter;
  final VoidCallback? onTap;
  final double triggerDistance;

  @override
  State<ContinuousChapterScrollView> createState() =>
      _ContinuousChapterScrollViewState();
}

enum _EdgeDirection { none, top, bottom }

class _ContinuousChapterScrollViewState
    extends State<ContinuousChapterScrollView>
    with TickerProviderStateMixin {
  double _topPull = 0.0;
  double _bottomPull = 0.0;
  bool _userDraggedPastEdge = false;
  bool _hapticFiredForEdge = false;
  bool _isCompleting = false;
  _EdgeDirection _completingDirection = _EdgeDirection.none;
  double _completingStartProgress = 0.0;
  bool _inCooldown = false;
  Timer? _cooldownTimer;

  late final AnimationController _completeController;
  late final AnimationController _revealController;
  int _lastSlideSign = 0; // +1 = entered from bottom (next), -1 = entered from top (prev)

  @override
  void initState() {
    super.initState();
    _completeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    _revealController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      value: 1.0,
    );
  }

  void _startCooldown() {
    _cooldownTimer?.cancel();
    _inCooldown = true;
    _cooldownTimer = Timer(const Duration(milliseconds: 280), () {
      _inCooldown = false;
    });
  }

  @override
  void didUpdateWidget(covariant ContinuousChapterScrollView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldKey = oldWidget.transitionKey ?? oldWidget.chapterIndex;
    final newKey = widget.transitionKey ?? widget.chapterIndex;
    if (oldKey != newKey) {
      _topPull = 0.0;
      _bottomPull = 0.0;
      _userDraggedPastEdge = false;
      _hapticFiredForEdge = false;
      _startCooldown();
      if (_lastSlideSign != 0) {
        _revealController.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _completeController.dispose();
    _revealController.dispose();
    super.dispose();
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (_isCompleting || _inCooldown) return false;

    final metrics = notification.metrics;
    if (metrics.axis != Axis.vertical) return false;

    if (notification is ScrollUpdateNotification) {
      final isUserDrag = notification.dragDetails != null;
      final topOverscroll = metrics.pixels < metrics.minScrollExtent
          ? (metrics.minScrollExtent - metrics.pixels)
          : 0.0;
      final bottomOverscroll = metrics.pixels > metrics.maxScrollExtent
          ? (metrics.pixels - metrics.maxScrollExtent)
          : 0.0;

      if (isUserDrag && (topOverscroll > 2.0 || bottomOverscroll > 2.0)) {
        _userDraggedPastEdge = true;
      }

      if ((topOverscroll - _topPull).abs() > 0.5 ||
          (bottomOverscroll - _bottomPull).abs() > 0.5) {
        setState(() {
          _topPull = topOverscroll;
          _bottomPull = bottomOverscroll;
        });
      }

      if (_userDraggedPastEdge) {
        final activePull =
            topOverscroll > bottomOverscroll ? topOverscroll : bottomOverscroll;
        final progress = (activePull / widget.triggerDistance).clamp(0.0, 1.0);

        if (progress >= 1.0 && !_hapticFiredForEdge) {
          _hapticFiredForEdge = true;
          HapticFeedback.mediumImpact();
          if (topOverscroll > bottomOverscroll && widget.hasPreviousChapter) {
            _startCompletionTransition(_EdgeDirection.top, 1.0);
          } else if (bottomOverscroll > topOverscroll &&
              widget.hasNextChapter) {
            _startCompletionTransition(_EdgeDirection.bottom, 1.0);
          }
        } else if (progress < 0.75) {
          _hapticFiredForEdge = false;
        }
      }
    } else if (notification is ScrollEndNotification) {
      final topProgress = (_topPull / widget.triggerDistance).clamp(0.0, 1.0);
      final bottomProgress =
          (_bottomPull / widget.triggerDistance).clamp(0.0, 1.0);

      if (_userDraggedPastEdge &&
          topProgress >= 0.78 &&
          widget.hasPreviousChapter) {
        HapticFeedback.lightImpact();
        _startCompletionTransition(_EdgeDirection.top, topProgress);
      } else if (_userDraggedPastEdge &&
          bottomProgress >= 0.78 &&
          widget.hasNextChapter) {
        HapticFeedback.lightImpact();
        _startCompletionTransition(_EdgeDirection.bottom, bottomProgress);
      } else {
        if (_topPull != 0.0 || _bottomPull != 0.0) {
          setState(() {
            _topPull = 0.0;
            _bottomPull = 0.0;
          });
        }
        _userDraggedPastEdge = false;
        _hapticFiredForEdge = false;
      }
    }
    return false;
  }

  Future<void> _startCompletionTransition(
    _EdgeDirection direction,
    double startProgress,
  ) async {
    if (_isCompleting) return;
    setState(() {
      _isCompleting = true;
      _completingDirection = direction;
      _completingStartProgress = startProgress.clamp(0.0, 1.0);
    });

    await _completeController.forward(from: 0.0);
    if (!mounted) return;

    _lastSlideSign = direction == _EdgeDirection.bottom ? 1 : -1;

    try {
      if (direction == _EdgeDirection.bottom) {
        await widget.onNextChapter();
      } else if (direction == _EdgeDirection.top) {
        await widget.onPreviousChapter();
      }
    } finally {
      if (mounted) {
        setState(() {
          _isCompleting = false;
          _completingDirection = _EdgeDirection.none;
          _topPull = 0.0;
          _bottomPull = 0.0;
          _userDraggedPastEdge = false;
          _hapticFiredForEdge = false;
          _startCooldown();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final topActive =
        _topPull > 2.0 || _completingDirection == _EdgeDirection.top;
    final bottomActive =
        _bottomPull > 2.0 || _completingDirection == _EdgeDirection.bottom;

    final stack = Stack(
        fit: StackFit.expand,
        children: [
          AnimatedBuilder(
            animation: _revealController,
            builder: (context, child) {
              final t = Curves.easeOutCubic.transform(_revealController.value);
              final dy = _lastSlideSign * 26.0 * (1.0 - t);
              return Opacity(
                opacity: (0.45 + 0.55 * t).clamp(0.0, 1.0),
                child: Transform.translate(
                  offset: Offset(0, dy),
                  child: child,
                ),
              );
            },
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(
                overscroll: false,
              ),
              child: NotificationListener<ScrollNotification>(
                onNotification: _handleScrollNotification,
                child: ListView.builder(
                  key: const ValueKey('reader_vertical_scroll_view'),
                  controller: widget.controller,
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  padding: widget.padding,
                  itemCount: widget.itemCount,
                  itemBuilder: widget.itemBuilder,
                ),
              ),
            ),
          ),

          // Top elastic overscroll circular loader (shows even on top page!)
          if (topActive)
            Positioned(
              top: 12,
              left: 16,
              right: 16,
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _completeController,
                  builder: (context, _) {
                    final completing =
                        _completingDirection == _EdgeDirection.top;
                    final rawProgress = completing
                        ? _completingStartProgress +
                            (1.0 - _completingStartProgress) *
                                Curves.easeOutCubic
                                    .transform(_completeController.value)
                        : (_topPull / widget.triggerDistance).clamp(0.0, 1.0);
                    final elasticOffset = completing
                        ? 18.0 *
                            (1.0 -
                                Curves.easeOutBack
                                    .transform(_completeController.value)
                                    .clamp(0.0, 1.2) *
                                    0.35)
                        : math.min(_topPull * 0.36, 36.0);
                    return _EdgeChapterLoaderBadge(
                      key: const ValueKey('continuous_top_edge_loader'),
                      progress: rawProgress,
                      completing: completing,
                      completeAnimValue: _completeController.value,
                      elasticOffsetY: elasticOffset,
                      isTop: true,
                      hasTarget: widget.hasPreviousChapter,
                      targetTitle: widget.previousChapterTitle,
                      accentColor: widget.accentColor,
                      backgroundColor: widget.backgroundColor,
                      textColor: widget.textColor,
                    );
                  },
                ),
              ),
            ),

          // Bottom elastic overscroll circular loader
          if (bottomActive)
            Positioned(
              bottom: 14,
              left: 16,
              right: 16,
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _completeController,
                  builder: (context, _) {
                    final completing =
                        _completingDirection == _EdgeDirection.bottom;
                    final rawProgress = completing
                        ? _completingStartProgress +
                            (1.0 - _completingStartProgress) *
                                Curves.easeOutCubic
                                    .transform(_completeController.value)
                        : (_bottomPull / widget.triggerDistance)
                            .clamp(0.0, 1.0);
                    final elasticOffset = completing
                        ? -18.0 *
                            (1.0 -
                                Curves.easeOutBack
                                    .transform(_completeController.value)
                                    .clamp(0.0, 1.2) *
                                    0.35)
                        : -math.min(_bottomPull * 0.36, 36.0);
                    return _EdgeChapterLoaderBadge(
                      key: const ValueKey('continuous_bottom_edge_loader'),
                      progress: rawProgress,
                      completing: completing,
                      completeAnimValue: _completeController.value,
                      elasticOffsetY: elasticOffset,
                      isTop: false,
                      hasTarget: widget.hasNextChapter,
                      targetTitle: widget.nextChapterTitle,
                      accentColor: widget.accentColor,
                      backgroundColor: widget.backgroundColor,
                      textColor: widget.textColor,
                    );
                  },
                ),
              ),
            ),
        ],
      );

    if (widget.onTap == null) return stack;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: widget.onTap,
      child: stack,
    );
  }
}

class _EdgeChapterLoaderBadge extends StatelessWidget {
  const _EdgeChapterLoaderBadge({
    super.key,
    required this.progress,
    required this.completing,
    required this.completeAnimValue,
    required this.elasticOffsetY,
    required this.isTop,
    required this.hasTarget,
    required this.targetTitle,
    required this.accentColor,
    required this.backgroundColor,
    required this.textColor,
  });

  final double progress;
  final bool completing;
  final double completeAnimValue;
  final double elasticOffsetY;
  final bool isTop;
  final bool hasTarget;
  final String? targetTitle;
  final Color accentColor;
  final Color backgroundColor;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    final isDark = backgroundColor.computeLuminance() < 0.35;
    final pillColor = isDark
        ? Color.lerp(backgroundColor, Colors.white, 0.12)!
        : Color.lerp(backgroundColor, Colors.white, 0.72)!;
    final opacity =
        completing ? 1.0 : (progress * 2.4).clamp(0.0, 1.0);
    final elasticScale = completing
        ? 1.0 + 0.08 * math.sin(completeAnimValue * math.pi)
        : 0.78 + 0.22 * Curves.easeOutBack.transform(progress.clamp(0.0, 1.0));

    final String label;
    if (!hasTarget) {
      label = isTop ? 'Start of book' : 'End of book';
    } else if (completing || progress >= 1.0) {
      final cleanTitle = targetTitle?.trim();
      label = (cleanTitle != null && cleanTitle.isNotEmpty)
          ? cleanTitle
          : (isTop ? 'Previous chapter' : 'Next chapter');
    } else {
      final cleanTitle = targetTitle?.trim();
      if (cleanTitle != null && cleanTitle.isNotEmpty) {
        label = isTop ? 'Prev: $cleanTitle' : 'Next: $cleanTitle';
      } else {
        label = isTop ? 'Pull for previous chapter' : 'Pull for next chapter';
      }
    }

    return Center(
      child: Opacity(
        opacity: opacity,
        child: Transform.translate(
          offset: Offset(0, elasticOffsetY),
          child: Transform.scale(
            scale: elasticScale.clamp(0.6, 1.15),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 260),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: pillColor.withValues(alpha: 0.96),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: accentColor.withValues(
                    alpha: progress >= 0.99 ? 0.65 : 0.25,
                  ),
                  width: 1.0,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.14),
                    blurRadius: 12,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CustomPaint(
                          size: const Size(24, 24),
                          painter: _CircularLoaderRingPainter(
                            progress: progress,
                            color: hasTarget
                                ? accentColor
                                : textColor.withValues(alpha: 0.45),
                            rotationOffset: completing
                                ? completeAnimValue * math.pi * 0.6
                                : 0.0,
                          ),
                        ),
                        Icon(
                          !hasTarget
                              ? (isTop
                                  ? Icons.vertical_align_top_rounded
                                  : Icons.vertical_align_bottom_rounded)
                              : (completing || progress >= 0.99
                                  ? Icons.check_rounded
                                  : (isTop
                                      ? Icons.arrow_downward_rounded
                                      : Icons.arrow_upward_rounded)),
                          size: 13,
                          color: hasTarget
                              ? accentColor
                              : textColor.withValues(alpha: 0.6),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: textColor.withValues(alpha: 0.9),
                      ),
                    ),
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

class _CircularLoaderRingPainter extends CustomPainter {
  const _CircularLoaderRingPainter({
    required this.progress,
    required this.color,
    this.rotationOffset = 0.0,
  });

  final double progress;
  final Color color;
  final double rotationOffset;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 2.0;

    final trackPaint = Paint()
      ..color = color.withValues(alpha: 0.18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4;
    canvas.drawCircle(center, radius, trackPaint);

    final sweep = (progress.clamp(0.0, 1.0)) * 2 * math.pi;
    if (sweep <= 0.01) return;

    final arcPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2 + rotationOffset,
      sweep,
      false,
      arcPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _CircularLoaderRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.rotationOffset != rotationOffset;
}
