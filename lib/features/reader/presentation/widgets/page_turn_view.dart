import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/reader_settings.dart';

/// Animated page-turn container supporting all 7 Moon+ Reader animations:
/// Book Open (3D hardcover leaf opening), 3D Curl (rolling paper peel),
/// Slide, Shift, Fade, 3D Flip, and None — with both tap/flick transitions
/// and live 1:1 finger-follow drag preview!
class PageTurnView extends StatelessWidget {
  const PageTurnView({
    super.key,
    required this.pageKey,
    required this.animation,
    required this.speed,
    required this.forward,
    required this.isRtl,
    this.pageBackColor = const Color(0xFFF3EFE6),
    this.interactiveDragProgress = 0.0,
    this.previewAdjacentChild,
    this.handleGestures = false,
    this.onNextPage,
    this.onPrevPage,
    this.onCenterTap,
    required this.child,
  });

  final Key pageKey;
  final PageTurnAnimation animation;
  final PageTurnSpeed speed;
  final bool forward;
  final bool isRtl;

  /// Background color used for the reverse side of a physically turning page leaf.
  final Color pageBackColor;

  /// Live signed horizontal drag progress in `[-1.0, 1.0]` during a finger drag:
  /// - `< 0`: dragging right-to-left (turning forward in LTR, backward in RTL)
  /// - `> 0`: dragging left-to-right (turning backward in LTR, forward in RTL)
  /// - `0.0`: no active drag (uses AnimatedSwitcher for tap/release transitions)
  final double interactiveDragProgress;

  /// Adjacent page widget (next or previous) rendered underneath during a live drag.
  final Widget? previewAdjacentChild;

  final bool handleGestures;
  final VoidCallback? onNextPage;
  final VoidCallback? onPrevPage;
  final VoidCallback? onCenterTap;
  final Widget child;

  void _handleTapUp(TapUpDetails details, double width) {
    final dx = details.localPosition.dx;
    if (dx < width * 0.28) {
      isRtl ? onNextPage?.call() : onPrevPage?.call();
    } else if (dx > width * 0.72) {
      isRtl ? onPrevPage?.call() : onNextPage?.call();
    } else {
      onCenterTap?.call();
    }
  }

  void _handleHorizontalDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (velocity.abs() < 180) return;
    if (velocity < 0) {
      isRtl ? onPrevPage?.call() : onNextPage?.call();
    } else {
      isRtl ? onNextPage?.call() : onPrevPage?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    // Live 1:1 finger-follow page opening / curling while dragging horizontally.
    if (interactiveDragProgress.abs() > 0.008 &&
        previewAdjacentChild != null &&
        animation != PageTurnAnimation.none) {
      final dragForward =
          isRtl ? interactiveDragProgress > 0 : interactiveDragProgress < 0;
      final t = interactiveDragProgress.abs().clamp(0.0, 1.0);
      return _buildInteractiveDragFrame(
        current: child,
        adjacent: previewAdjacentChild!,
        dragForward: dragForward,
        t: t,
      );
    }

    final duration = animation == PageTurnAnimation.none
        ? Duration.zero
        : speed.duration;

    final switcher = AnimatedSwitcher(
      duration: duration,
      reverseDuration: duration,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInOutCubic,
      layoutBuilder: (currentChild, previousChildren) {
        // For Book Open & 3D Curl:
        // - Going forward: previous (outgoing) page sits ON TOP and opens/peels
        //   away to reveal the incoming next page underneath!
        // - Going backward: incoming (previous) page swings back ON TOP over
        //   the outgoing page!
        final outgoingOnTop = forward &&
            (animation == PageTurnAnimation.bookOpen ||
                animation == PageTurnAnimation.curl);
        return Stack(
          fit: StackFit.expand,
          children: [
            if (outgoingOnTop) ...[
              ?currentChild,
              ...previousChildren,
            ] else ...[
              ...previousChildren,
              ?currentChild,
            ],
          ],
        );
      },
      transitionBuilder: (widgetChild, anim) {
        final isIncoming = widgetChild.key == pageKey;
        return _buildTransition(
          child: widgetChild,
          animation: anim,
          isIncoming: isIncoming,
        );
      },
      child: KeyedSubtree(
        key: pageKey,
        child: child,
      ),
    );

    if (!handleGestures) return switcher;

    return LayoutBuilder(
      builder: (context, constraints) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _handleTapUp(d, constraints.maxWidth),
          onHorizontalDragEnd: _handleHorizontalDragEnd,
          child: switcher,
        );
      },
    );
  }

  Widget _buildInteractiveDragFrame({
    required Widget current,
    required Widget adjacent,
    required bool dragForward,
    required double t,
  }) {
    final dirSign = (dragForward ? 1.0 : -1.0) * (isRtl ? -1.0 : 1.0);

    switch (animation) {
      case PageTurnAnimation.bookOpen:
        // Forward: current page opens off the book revealing adjacent (next) underneath.
        // Backward: adjacent (previous) page swings back from left over current.
        if (dragForward) {
          return Stack(
            key: const ValueKey('page_turn_book_open_drag'),
            fit: StackFit.expand,
            children: [
              _UnderPageShadowLayer(
                progress: t,
                fromRight: !isRtl,
                child: adjacent,
              ),
              _BookOpenLeaf(
                progress: t,
                hingeOnLeft: !isRtl,
                pageBackColor: pageBackColor,
                child: current,
              ),
            ],
          );
        } else {
          final openAmount = (1.0 - t).clamp(0.0, 1.0);
          return Stack(
            key: const ValueKey('page_turn_book_open_drag'),
            fit: StackFit.expand,
            children: [
              _UnderPageShadowLayer(
                progress: openAmount,
                fromRight: !isRtl,
                child: current,
              ),
              _BookOpenLeaf(
                progress: openAmount,
                hingeOnLeft: !isRtl,
                pageBackColor: pageBackColor,
                child: adjacent,
              ),
            ],
          );
        }

      case PageTurnAnimation.curl:
        if (dragForward) {
          return Stack(
            key: const ValueKey('page_turn_curl_drag'),
            fit: StackFit.expand,
            children: [
              adjacent,
              _PageCurlLeaf(
                progress: t,
                peelFromRight: !isRtl,
                pageBackColor: pageBackColor,
                child: current,
              ),
            ],
          );
        } else {
          final openAmount = (1.0 - t).clamp(0.0, 1.0);
          return Stack(
            key: const ValueKey('page_turn_curl_drag'),
            fit: StackFit.expand,
            children: [
              current,
              _PageCurlLeaf(
                progress: openAmount,
                peelFromRight: !isRtl,
                pageBackColor: pageBackColor,
                child: adjacent,
              ),
            ],
          );
        }

      case PageTurnAnimation.slide:
        return Stack(
          fit: StackFit.expand,
          children: [
            FractionalTranslation(
              translation: Offset(-dirSign * t, 0),
              child: current,
            ),
            FractionalTranslation(
              translation: Offset(dirSign * (1.0 - t), 0),
              child: adjacent,
            ),
          ],
        );

      case PageTurnAnimation.shift:
        return Stack(
          fit: StackFit.expand,
          children: [
            FractionalTranslation(
              translation: Offset(-dirSign * 0.22 * t, 0),
              child: current,
            ),
            FractionalTranslation(
              translation: Offset(dirSign * (1.0 - t), 0),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.28),
                      blurRadius: 18,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: adjacent,
              ),
            ),
          ],
        );

      case PageTurnAnimation.fade:
        return Stack(
          fit: StackFit.expand,
          children: [
            Opacity(opacity: (1.0 - t).clamp(0.0, 1.0), child: current),
            Opacity(opacity: t.clamp(0.0, 1.0), child: adjacent),
          ],
        );

      case PageTurnAnimation.flip:
        final showAdjacent = t >= 0.5;
        final angle = showAdjacent
            ? (1.0 - t) * math.pi * dirSign
            : -t * math.pi * dirSign;
        final matrix = Matrix4.identity()
          ..setEntry(3, 2, 0.0012)
          ..rotateY(angle);
        return Transform(
          alignment: Alignment.center,
          transform: matrix,
          child: showAdjacent ? adjacent : current,
        );

      case PageTurnAnimation.none:
        return current;
    }
  }

  Widget _buildTransition({
    required Widget child,
    required Animation<double> animation,
    required bool isIncoming,
  }) {
    final dirSign = (forward ? 1.0 : -1.0) * (isRtl ? -1.0 : 1.0);

    switch (this.animation) {
      case PageTurnAnimation.none:
        return child;

      case PageTurnAnimation.fade:
        return FadeTransition(opacity: animation, child: child);

      case PageTurnAnimation.slide:
        final offset = isIncoming
            ? Tween<Offset>(begin: Offset(dirSign, 0), end: Offset.zero)
            : Tween<Offset>(begin: Offset(-dirSign, 0), end: Offset.zero);
        return SlideTransition(position: offset.animate(animation), child: child);

      case PageTurnAnimation.shift:
        // Moon+ cover-slide: incoming slides over while outgoing slightly recedes.
        if (isIncoming) {
          return SlideTransition(
            position: Tween<Offset>(
              begin: Offset(dirSign, 0),
              end: Offset.zero,
            ).animate(animation),
            child: DecoratedBox(
              decoration: BoxDecoration(
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.28),
                    blurRadius: 18,
                    spreadRadius: 2,
                  ),
                ],
              ),
              child: child,
            ),
          );
        }
        return SlideTransition(
          position: Tween<Offset>(
            begin: Offset(-dirSign * 0.22, 0),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        );

      case PageTurnAnimation.flip:
        return AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (context, c) {
            final t = 1.0 - animation.value;
            final angle = t * (math.pi / 2) * (isIncoming ? dirSign : -dirSign);
            final matrix = Matrix4.identity()
              ..setEntry(3, 2, 0.0012)
              ..rotateY(angle);
            return Transform(
              alignment: Alignment.center,
              transform: matrix,
              child: Opacity(
                opacity: animation.value.clamp(0.0, 1.0),
                child: c,
              ),
            );
          },
        );

      case PageTurnAnimation.bookOpen:
        // Realistic physical hardcover book page opening hinged at the book spine.
        return AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (context, c) {
            if (forward) {
              // Incoming page sits underneath and brightens as the cast shadow clears.
              if (isIncoming) {
                return _UnderPageShadowLayer(
                  progress: animation.value,
                  fromRight: !isRtl,
                  child: c!,
                );
              }
              // Outgoing page swings open from 0° -> 180° around the spine!
              final openProgress = 1.0 - animation.value;
              return _BookOpenLeaf(
                progress: openProgress,
                hingeOnLeft: !isRtl,
                pageBackColor: pageBackColor,
                child: c!,
              );
            } else {
              // Going backward: incoming previous page swings back 180° -> 0° over outgoing!
              if (isIncoming) {
                final openProgress = 1.0 - animation.value;
                return _BookOpenLeaf(
                  progress: openProgress,
                  hingeOnLeft: !isRtl,
                  pageBackColor: pageBackColor,
                  child: c!,
                );
              }
              return _UnderPageShadowLayer(
                progress: animation.value,
                fromRight: !isRtl,
                child: c!,
              );
            }
          },
        );

      case PageTurnAnimation.curl:
        // Realistic 3D rolling paper curl with glossy curl lip & shadow cast underneath.
        return AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (context, c) {
            if (forward) {
              if (isIncoming) return c!;
              final peel = 1.0 - animation.value;
              return _PageCurlLeaf(
                progress: peel,
                peelFromRight: !isRtl,
                pageBackColor: pageBackColor,
                child: c!,
              );
            } else {
              if (isIncoming) {
                final peel = 1.0 - animation.value;
                return _PageCurlLeaf(
                  progress: peel,
                  peelFromRight: !isRtl,
                  pageBackColor: pageBackColor,
                  child: c!,
                );
              }
              return c!;
            }
          },
        );
    }
  }
}

/// Renders the under-page with a soft dynamic cast shadow thrown by the opening
/// page above it, receding smoothly as the page opens.
class _UnderPageShadowLayer extends StatelessWidget {
  const _UnderPageShadowLayer({
    required this.progress,
    required this.fromRight,
    required this.child,
  });

  /// `0.0` = top page flat closed (maximum shadow), `1.0` = fully open (no shadow).
  final double progress;
  final bool fromRight;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final shadowStrength = ((1.0 - progress) * 0.42).clamp(0.0, 0.42);
    if (shadowStrength <= 0.005) return child;

    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: fromRight ? Alignment.centerLeft : Alignment.centerRight,
                end: fromRight ? Alignment.centerRight : Alignment.centerLeft,
                colors: [
                  Colors.black.withValues(alpha: shadowStrength),
                  Colors.black.withValues(alpha: shadowStrength * 0.35),
                  Colors.transparent,
                ],
                stops: [
                  0.0,
                  (0.55 * (1.0 - progress)).clamp(0.08, 0.65),
                  (0.95 * (1.0 - progress) + 0.05).clamp(0.12, 1.0),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Physically rotates a single book page leaf around its spine hinge (`0° -> 180°`),
/// showing the front page up to `90°` and the realistic matte reverse side of the
/// paper leaf from `90° -> 180°` with lighting and paper-edge specular highlights.
class _BookOpenLeaf extends StatelessWidget {
  const _BookOpenLeaf({
    required this.progress,
    required this.hingeOnLeft,
    required this.pageBackColor,
    required this.child,
  });

  /// `0.0` = closed flat, `0.5` = lifted vertically at 90°, `1.0` = fully opened to the side.
  final double progress;
  final bool hingeOnLeft;
  final Color pageBackColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = progress.clamp(0.0, 1.0);
    if (t >= 0.995) return const SizedBox.shrink();

    final isBackVisible = t > 0.5;
    // Rotate around the spine edge: left spine rotates positively toward the viewer/left.
    final angle = (hingeOnLeft ? 1.0 : -1.0) * t * math.pi;

    final matrix = Matrix4.identity()
      ..setEntry(3, 2, 0.0014)
      ..rotateY(angle);

    // Subtle paper lighting as page lifts away from overhead light.
    final liftShade = math.sin(t * math.pi).clamp(0.0, 1.0);

    final Widget leafFace = isBackVisible
        ? _PageBackFace(
            baseColor: pageBackColor,
            hingeOnLeft: hingeOnLeft,
            liftShade: liftShade,
          )
        : Stack(
            fit: StackFit.expand,
            children: [
              child,
              // Subtle shading gradient across the turning page + crisp bright paper edge
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: hingeOnLeft
                          ? Alignment.centerLeft
                          : Alignment.centerRight,
                      end: hingeOnLeft
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      colors: [
                        Colors.black.withValues(alpha: 0.14 * liftShade),
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.24 * liftShade),
                        Colors.white.withValues(alpha: 0.22 * liftShade),
                      ],
                      stops: const [0.0, 0.35, 0.94, 1.0],
                    ),
                  ),
                ),
              ),
            ],
          );

    return Transform(
      alignment: hingeOnLeft ? Alignment.centerLeft : Alignment.centerRight,
      transform: matrix,
      child: DecoratedBox(
        decoration: BoxDecoration(
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.32 * liftShade),
              blurRadius: 22 * liftShade + 4,
              spreadRadius: 1,
            ),
          ],
        ),
        child: leafFace,
      ),
    );
  }
}

/// Realistic reverse side of the turning paper leaf (visible past 90°).
class _PageBackFace extends StatelessWidget {
  const _PageBackFace({
    required this.baseColor,
    required this.hingeOnLeft,
    required this.liftShade,
  });

  final Color baseColor;
  final bool hingeOnLeft;
  final double liftShade;

  @override
  Widget build(BuildContext context) {
    final backTint = Color.lerp(
          baseColor,
          baseColor.computeLuminance() > 0.5 ? const Color(0xFFE7DFCF) : Colors.black,
          0.14,
        ) ??
        baseColor;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: backTint,
        gradient: LinearGradient(
          begin: hingeOnLeft ? Alignment.centerLeft : Alignment.centerRight,
          end: hingeOnLeft ? Alignment.centerRight : Alignment.centerLeft,
          colors: [
            Colors.black.withValues(alpha: 0.26),
            backTint,
            Color.lerp(backTint, Colors.white, 0.14 * liftShade) ?? backTint,
          ],
          stops: const [0.0, 0.25, 1.0],
        ),
      ),
    );
  }
}

/// Realistic 3D rolling paper curl: clips the top page at the moving curl line
/// and draws a curved glossy paper fold strip + drop shadow over the next page.
class _PageCurlLeaf extends StatelessWidget {
  const _PageCurlLeaf({
    required this.progress,
    required this.peelFromRight,
    required this.pageBackColor,
    required this.child,
  });

  final double progress;
  final bool peelFromRight;
  final Color pageBackColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = progress.clamp(0.0, 1.0);
    if (t >= 0.995) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final foldX = peelFromRight ? w * (1.0 - t) : w * t;
        final curlStripWidth = (w * 0.16 * math.sin(t * math.pi)).clamp(0.0, 68.0);
        final shadowWidth = (w * 0.12 * math.sin(t * math.pi)).clamp(0.0, 48.0);

        return Stack(
          fit: StackFit.expand,
          children: [
            // Clipped remaining portion of the turning page
            ClipRect(
              clipper: _HorizontalSplitClipper(
                splitX: foldX,
                keepLeft: peelFromRight,
              ),
              child: child,
            ),
            // Cast shadow falling onto the revealed page beside the curl
            if (shadowWidth > 1)
              Positioned(
                top: 0,
                bottom: 0,
                left: peelFromRight ? foldX : (foldX - shadowWidth).clamp(0.0, w),
                width: shadowWidth,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: peelFromRight
                            ? Alignment.centerLeft
                            : Alignment.centerRight,
                        end: peelFromRight
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        colors: [
                          Colors.black.withValues(alpha: 0.36),
                          Colors.black.withValues(alpha: 0.10),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            // Curved glossy back-of-page curl roll
            if (curlStripWidth > 1)
              Positioned(
                top: 0,
                bottom: 0,
                left: peelFromRight
                    ? (foldX - curlStripWidth).clamp(0.0, w)
                    : foldX.clamp(0.0, w - curlStripWidth),
                width: curlStripWidth,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [
                          Colors.black.withValues(alpha: 0.24),
                          pageBackColor,
                          Color.lerp(pageBackColor, Colors.white, 0.38) ??
                              pageBackColor,
                          Colors.black.withValues(alpha: 0.28),
                        ],
                        stops: const [0.0, 0.28, 0.62, 1.0],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.28),
                          blurRadius: 12,
                          offset: Offset(peelFromRight ? -3 : 3, 0),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _HorizontalSplitClipper extends CustomClipper<Rect> {
  const _HorizontalSplitClipper({
    required this.splitX,
    required this.keepLeft,
  });

  final double splitX;
  final bool keepLeft;

  @override
  Rect getClip(Size size) {
    final x = splitX.clamp(0.0, size.width);
    if (keepLeft) {
      return Rect.fromLTRB(0, 0, x, size.height);
    }
    return Rect.fromLTRB(x, 0, size.width, size.height);
  }

  @override
  bool shouldReclip(covariant _HorizontalSplitClipper oldClipper) =>
      oldClipper.splitX != splitX || oldClipper.keepLeft != keepLeft;
}
