import 'package:flutter/material.dart';

import '../../models/reader_settings.dart';

/// Moon+ Reader-style customizable mini status bar showing chapter title,
/// page X/Y, book %, estimated time left, clock, and subtle progress hairline.
class ReaderMiniStatusBar extends StatelessWidget {
  const ReaderMiniStatusBar({
    super.key,
    required this.settings,
    required this.textColor,
    required this.accentColor,
    required this.chapterTitle,
    required this.currentPage,
    required this.totalPages,
    required this.bookProgress,
    required this.estimatedMinutesLeft,
    this.isTop = false,
  });

  final ReaderSettings settings;
  final Color textColor;
  final Color accentColor;
  final String chapterTitle;
  final int currentPage;
  final int totalPages;
  final double bookProgress;
  final int estimatedMinutesLeft;
  final bool isTop;

  @override
  Widget build(BuildContext context) {
    if (settings.miniBarPosition == MiniBarPosition.hidden) {
      return const SizedBox.shrink();
    }

    final isDarkText =
        ThemeData.estimateBrightnessForColor(textColor) == Brightness.light;
    final mutedColor = textColor.withValues(alpha: isDarkText ? 0.52 : 0.62);
    final style = TextStyle(
      fontSize: 11,
      color: mutedColor,
      fontWeight: FontWeight.w500,
    );

    final now = TimeOfDay.now();
    final clockStr =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final pctValue = bookProgress.clamp(0.0, 1.0) * 100.0;
    final percentStr = pctValue < 10.0 && pctValue > 0.0
        ? '${pctValue.toStringAsFixed(1)}%'
        : '${pctValue.round()}%';

    final rightItems = <String>[
      if (settings.showTimeLeft && estimatedMinutesLeft > 0)
        _formatTimeLeft(estimatedMinutesLeft),
      if (settings.showPageCount && totalPages > 0) '$currentPage/$totalPages',
      if (settings.showBookPercent) percentStr,
      if (settings.showClock) clockStr,
    ];

    final hairline = settings.showProgressBar
        ? SizedBox(
            height: 2,
            child: LinearProgressIndicator(
              value: bookProgress.clamp(0.0, 1.0),
              color: accentColor.withValues(alpha: isDarkText ? 0.56 : 0.72),
              backgroundColor: textColor.withValues(alpha: 0.10),
            ),
          )
        : const SizedBox.shrink();

    return Column(
      key: const ValueKey('reader_mini_status_bar'),
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!isTop) hairline,
        Padding(
          padding: EdgeInsets.fromLTRB(
            settings.marginLeft.clamp(12.0, 32.0),
            5,
            settings.marginRight.clamp(12.0, 32.0),
            6,
          ),
          child: Row(
            children: [
              if (settings.showChapterTitle)
                Expanded(
                  child: Text(
                    chapterTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
                )
              else
                const Spacer(),
              if (rightItems.isNotEmpty) ...[
                const SizedBox(width: 12),
                Text(
                  rightItems.join('  ·  '),
                  style: style.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
        ),
        if (isTop) hairline,
      ],
    );
  }

  static String _formatTimeLeft(int minutes) {
    if (minutes < 60) return '${minutes}m left';
    final hrs = minutes ~/ 60;
    final mins = minutes % 60;
    return mins == 0 ? '${hrs}h left' : '${hrs}h ${mins}m';
  }
}
