import 'package:flutter/material.dart';

import '../constants/app_brand.dart';

/// Displays the original LunarLeaf emblem and smoothly cross-fades between its
/// Light Mode and Dark Mode variants whenever the active theme brightness changes.
class LunarLeafLogo extends StatelessWidget {
  const LunarLeafLogo({
    super.key,
    required this.size,
    this.borderRadius,
  });

  final double size;
  final double? borderRadius;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final radius = borderRadius ?? size * 0.24;

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: AnimatedCrossFade(
        duration: const Duration(milliseconds: 240),
        crossFadeState:
            isDark ? CrossFadeState.showFirst : CrossFadeState.showSecond,
        firstChild: Image.asset(
          AppBrand.logoDarkAsset,
          key: const ValueKey('lunarleaf_logo_dark'),
          width: size,
          height: size,
          fit: BoxFit.cover,
        ),
        secondChild: Image.asset(
          AppBrand.logoLightAsset,
          key: const ValueKey('lunarleaf_logo_light'),
          width: size,
          height: size,
          fit: BoxFit.cover,
        ),
      ),
    );
  }
}
