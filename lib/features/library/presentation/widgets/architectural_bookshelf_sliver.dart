import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/models/models.dart';
import 'book_cover_widget.dart';

/// Visual architecture for physical LunarLeaf bookshelves.
enum ShelfMaterialStyle {
  /// Warm Nordic oak / smoked walnut recessed gallery bookcase with a sculpted
  /// top crown cap, procedural wood grain, 2.5D perspective shelf decks,
  /// inlaid shelf-edge title plaques, architectural bookend for partial rows,
  /// and a finished base plinth.
  studioTimber,

  /// Minimalist Scandinavian floating architectural ledges with warm indirect
  /// under-shelf ambient glow, crisp contact shadows, front-edge titles, and a
  /// clean gallery end-cap.
  floatingGlow,
}

/// Original LunarLeaf architectural bookshelf sliver.
///
/// Positions books in true portrait proportions (0.67 ratio) physically resting
/// on a 2.5D perspective shelf deck with grounded contact shadows, subtle 3D
/// stacked-page edges, woven reading-progress ribbons, and inlaid title plaques
/// embedded directly on the front face of the shelf plank supporting those books
/// (never floating above the next row).
class ArchitecturalBookshelfSliver extends StatelessWidget {
  const ArchitecturalBookshelfSliver({
    super.key,
    required this.books,
    required this.materialStyle,
    required this.selectedIds,
    required this.selectionMode,
    required this.onTap,
    required this.onLongPress,
  });

  final List<Book> books;
  final ShelfMaterialStyle materialStyle;
  final Set<String> selectedIds;
  final bool selectionMode;
  final ValueChanged<Book> onTap;
  final ValueChanged<Book> onLongPress;

  static const double _timberCrownHeight = 18.0;
  static const double _timberPlinthHeight = 10.0;
  static const double _timberFasciaHeight = 30.0;
  static const double _timberDeckFrontLip = 10.0;
  static const double _timberDeckBackDepth = 13.0;

  static const double _floatingRailHeight = 26.0;
  static const double _floatingDeckFrontLip = 6.0;
  static const double _floatingDeckBackDepth = 10.0;
  static const double _floatingUnderGlowGap = 16.0;

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final columns = screenWidth >= 900
        ? 5
        : screenWidth >= 620
            ? 4
            : 3;
    final rowCount = (books.length / columns).ceil();
    final isTimber = materialStyle == ShelfMaterialStyle.studioTimber;

    final totalItems = rowCount + 2;

    return SliverPadding(
      padding: EdgeInsets.fromLTRB(
        isTimber ? 6 : 0,
        isTimber ? 8 : 6,
        isTimber ? 6 : 0,
        108,
      ),
      sliver: SliverList.builder(
        itemCount: totalItems,
        itemBuilder: (context, itemIndex) {
          if (itemIndex == 0) {
            return _BookcaseTopCap(
              key: ValueKey('shelf_top_cap_${materialStyle.name}'),
              materialStyle: materialStyle,
              bookCount: books.length,
            );
          }

          if (itemIndex == totalItems - 1) {
            return _BookcaseBottomFooter(
              key: ValueKey('shelf_bottom_footer_${materialStyle.name}'),
              materialStyle: materialStyle,
              bookCount: books.length,
            );
          }

          final rowIndex = itemIndex - 1;
          final start = rowIndex * columns;
          final rowBooks = books.skip(start).take(columns).toList();
          return _ShelfRowBay(
            key: ValueKey('shelf_row_${materialStyle.name}_$rowIndex'),
            rowIndex: rowIndex,
            isFirstRow: rowIndex == 0,
            isLastRow: rowIndex == rowCount - 1,
            columns: columns,
            rowBooks: rowBooks,
            materialStyle: materialStyle,
            selectedIds: selectedIds,
            selectionMode: selectionMode,
            onTap: onTap,
            onLongPress: onLongPress,
          );
        },
      ),
    );
  }
}

/// Sculpted top cap / crown molding marking the start of the bookcase cleanly
/// below the Continue Reading banner or filter chips.
class _BookcaseTopCap extends StatelessWidget {
  const _BookcaseTopCap({
    super.key,
    required this.materialStyle,
    required this.bookCount,
  });

  final ShelfMaterialStyle materialStyle;
  final int bookCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    if (materialStyle == ShelfMaterialStyle.studioTimber) {
      return SizedBox(
        height: ArchitecturalBookshelfSliver._timberCrownHeight,
        width: double.infinity,
        child: CustomPaint(
          painter: _TimberCrownPainter(isDark: isDark),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 2, 18, 4),
      child: Row(
        children: [
          Icon(
            Icons.auto_stories_outlined,
            size: 13,
            color: theme.colorScheme.primary.withValues(alpha: 0.72),
          ),
          const SizedBox(width: 6),
          Text(
            bookCount == 1 ? '1 VOLUME' : '$bookCount VOLUMES',
            style: theme.textTheme.labelSmall?.copyWith(
              letterSpacing: 1.1,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              height: 1,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    theme.colorScheme.outlineVariant.withValues(alpha: 0.55),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Finished bookcase base plinth foot + quiet end-of-shelf colophon so the
/// bottom of the library feels intentionally closed and clears the FAB.
class _BookcaseBottomFooter extends StatelessWidget {
  const _BookcaseBottomFooter({
    super.key,
    required this.materialStyle,
    required this.bookCount,
  });

  final ShelfMaterialStyle materialStyle;
  final int bookCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final label =
        bookCount == 1 ? '1 book on shelf' : '$bookCount books on shelf';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (materialStyle == ShelfMaterialStyle.studioTimber)
          SizedBox(
            height: ArchitecturalBookshelfSliver._timberPlinthHeight + 10,
            width: double.infinity,
            child: CustomPaint(
              painter: _TimberPlinthPainter(
                isDark: isDark,
                plinthHeight: ArchitecturalBookshelfSliver._timberPlinthHeight,
              ),
            ),
          ),
        Padding(
          padding: EdgeInsets.only(
            top: materialStyle == ShelfMaterialStyle.studioTimber ? 6 : 4,
            bottom: 8,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 24,
                height: 1,
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.55),
              ),
              const SizedBox(width: 10),
              Icon(
                Icons.eco_outlined,
                size: 13,
                color: theme.colorScheme.primary.withValues(alpha: 0.7),
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant
                      .withValues(alpha: 0.78),
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0.3,
                ),
              ),
              const SizedBox(width: 10),
              Container(
                width: 24,
                height: 1,
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.55),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ShelfRowBay extends StatelessWidget {
  const _ShelfRowBay({
    super.key,
    required this.rowIndex,
    required this.isFirstRow,
    required this.isLastRow,
    required this.columns,
    required this.rowBooks,
    required this.materialStyle,
    required this.selectedIds,
    required this.selectionMode,
    required this.onTap,
    required this.onLongPress,
  });

  final int rowIndex;
  final bool isFirstRow;
  final bool isLastRow;
  final int columns;
  final List<Book> rowBooks;
  final ShelfMaterialStyle materialStyle;
  final Set<String> selectedIds;
  final bool selectionMode;
  final ValueChanged<Book> onTap;
  final ValueChanged<Book> onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isTimber = materialStyle == ShelfMaterialStyle.studioTimber;

    final horizontalInset = isTimber ? 16.0 : 20.0;
    const columnGap = 14.0;
    final deckFrontLip = isTimber
        ? ArchitecturalBookshelfSliver._timberDeckFrontLip
        : ArchitecturalBookshelfSliver._floatingDeckFrontLip;
    final fasciaHeight = isTimber
        ? ArchitecturalBookshelfSliver._timberFasciaHeight
        : ArchitecturalBookshelfSliver._floatingRailHeight;
    final deckBackDepth = isTimber
        ? ArchitecturalBookshelfSliver._timberDeckBackDepth
        : ArchitecturalBookshelfSliver._floatingDeckBackDepth;
    final bottomGlowGap =
        isTimber ? 0.0 : ArchitecturalBookshelfSliver._floatingUnderGlowGap;
    final isPartialRow = rowBooks.isNotEmpty && rowBooks.length < columns;

    return Stack(
      children: [
        // Architectural shelf backdrop, lighting, 2.5D deck & front fascia
        Positioned.fill(
          child: CustomPaint(
            painter: isTimber
                ? _StudioTimberShelfPainter(
                    rowSeed: rowIndex,
                    isFirstRow: isFirstRow,
                    isLastRow: isLastRow,
                    columns: columns,
                    occupiedColumns: rowBooks.length,
                    isDark: isDark,
                    fasciaHeight: fasciaHeight,
                    deckFrontLip: deckFrontLip,
                    deckBackDepth: deckBackDepth,
                    accentColor: theme.colorScheme.primary,
                  )
                : _FloatingLedgeShelfPainter(
                    isDark: isDark,
                    underGlowGap: bottomGlowGap,
                    railHeight: fasciaHeight,
                    deckFrontLip: deckFrontLip,
                    deckBackDepth: deckBackDepth,
                    surfaceColor: theme.colorScheme.surface,
                    primaryColor: theme.colorScheme.primary,
                  ),
          ),
        ),

        // Foreground books resting physically on the shelf deck + inlaid plaques
        // directly ON the front face of this shelf plank.
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(height: isFirstRow ? 18.0 : 20.0),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: horizontalInset),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < columns; i++) ...[
                    Expanded(
                      child: i < rowBooks.length
                          ? _ShelfBookVolume(
                              book: rowBooks[i],
                              isDark: isDark,
                              selected: selectedIds.contains(rowBooks[i].id),
                              selectionMode: selectionMode,
                              onTap: () => onTap(rowBooks[i]),
                              onLongPress: () => onLongPress(rowBooks[i]),
                            )
                          : (isPartialRow && i == rowBooks.length)
                              ? _ShelfBookendAccent(
                                  key: ValueKey('shelf_bookend_$rowIndex'),
                                  isDark: isDark,
                                  accentColor: theme.colorScheme.primary,
                                )
                              : const SizedBox.shrink(),
                    ),
                    if (i < columns - 1) const SizedBox(width: columnGap),
                  ],
                ],
              ),
            ),
            // Visible front lip of the 2.5D top shelf surface
            SizedBox(height: deckFrontLip),
            // Inlaid bookstore nameplates sitting directly ON the front plank face
            SizedBox(
              height: fasciaHeight,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: horizontalInset),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    for (var i = 0; i < columns; i++) ...[
                      Expanded(
                        child: i < rowBooks.length
                            ? _ShelfPlankNameplate(
                                book: rowBooks[i],
                                isTimber: isTimber,
                                isDark: isDark,
                                onTap: () => onTap(rowBooks[i]),
                                onLongPress: () => onLongPress(rowBooks[i]),
                              )
                            : const SizedBox.shrink(),
                      ),
                      if (i < columns - 1) const SizedBox(width: columnGap),
                    ],
                  ],
                ),
              ),
            ),
            if (bottomGlowGap > 0) SizedBox(height: bottomGlowGap),
          ],
        ),
      ],
    );
  }
}

/// Minimalist architectural L-bookend resting flush on the shelf deck right
/// beside the final book when a row is partially filled (1 or 2 books).
class _ShelfBookendAccent extends StatelessWidget {
  const _ShelfBookendAccent({
    super.key,
    required this.isDark,
    required this.accentColor,
  });

  final bool isDark;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.bottomLeft,
      child: Transform.translate(
        offset: const Offset(-6, 0),
        child: SizedBox(
          width: 42,
          height: 62,
          child: CustomPaint(
            painter: _ArchitecturalBookendPainter(
              isDark: isDark,
              accentColor: accentColor,
            ),
          ),
        ),
      ),
    );
  }
}

class _ArchitecturalBookendPainter extends CustomPainter {
  const _ArchitecturalBookendPainter({
    required this.isDark,
    required this.accentColor,
  });

  final bool isDark;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final shadowRect = Rect.fromLTRB(0, h - 4, w * 0.88, h + 2);
    canvas.drawOval(
      shadowRect,
      Paint()
        ..color = Colors.black.withValues(alpha: isDark ? 0.55 : 0.24)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );

    final metalLight = isDark
        ? Color.lerp(accentColor, const Color(0xFFD6C7A9), 0.45)!
        : Color.lerp(accentColor, const Color(0xFF4A5D4E), 0.35)!;
    final metalDark = isDark
        ? Color.lerp(metalLight, Colors.black, 0.38)!
        : Color.lerp(metalLight, Colors.black, 0.28)!;

    final profile = Path()
      ..moveTo(0, 6)
      ..quadraticBezierTo(0, 0, 5.5, 0)
      ..lineTo(8.5, 0)
      ..lineTo(10.5, h - 10)
      ..quadraticBezierTo(11.5, h - 5.5, 17, h - 5.5)
      ..lineTo(w * 0.78, h - 5.5)
      ..quadraticBezierTo(w * 0.84, h - 5.5, w * 0.84, h - 2.5)
      ..lineTo(w * 0.84, h)
      ..lineTo(2.5, h)
      ..quadraticBezierTo(0, h, 0, h - 3)
      ..close();

    canvas.drawPath(
      profile,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [metalLight, metalDark],
        ).createShader(Offset.zero & size),
    );

    canvas.drawLine(
      const Offset(2.2, 5),
      Offset(2.2, h - 4),
      Paint()
        ..color = Colors.white.withValues(alpha: isDark ? 0.22 : 0.35)
        ..strokeWidth = 1.0,
    );

    canvas.drawCircle(
      const Offset(5.0, 14.0),
      1.7,
      Paint()..color = const Color(0xFFF5C16C).withValues(alpha: 0.85),
    );
  }

  @override
  bool shouldRepaint(covariant _ArchitecturalBookendPainter oldDelegate) =>
      oldDelegate.isDark != isDark || oldDelegate.accentColor != accentColor;
}

/// Physical 2:3 portrait book resting directly on the shelf deck with ambient
/// occlusion contact shadow, stacked-paper right edge, and optional reading
/// progress bookmark ribbon.
class _ShelfBookVolume extends StatelessWidget {
  const _ShelfBookVolume({
    required this.book,
    required this.isDark,
    required this.selected,
    required this.selectionMode,
    required this.onTap,
    required this.onLongPress,
  });

  final Book book;
  final bool isDark;
  final bool selected;
  final bool selectionMode;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasProgress = book.progress > 0;

    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Grounded contact shadow resting directly on the shelf top surface
          Positioned(
            left: 2,
            right: -3,
            bottom: -3,
            height: 8,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.65 : 0.42),
                    blurRadius: 6,
                    spreadRadius: 0.5,
                    offset: const Offset(1, 2),
                  ),
                ],
              ),
            ),
          ),

          // Main portrait book volume (2:3 ratio so covers never crop square)
          AspectRatio(
            aspectRatio: 0.67,
            child: Stack(
              fit: StackFit.expand,
              clipBehavior: Clip.none,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(3),
                      bottomLeft: Radius.circular(3),
                      topRight: Radius.circular(7),
                      bottomRight: Radius.circular(7),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black
                            .withValues(alpha: isDark ? 0.50 : 0.24),
                        blurRadius: 10,
                        offset: const Offset(4, 5),
                      ),
                    ],
                  ),
                ),

                BookCoverWidget(
                  book: book,
                  borderRadius: 6,
                  showFormatBadge: true,
                  showProgressBar: true,
                  showPageEdges: true,
                  elevationShadow: false,
                ),

                if (hasProgress && !selectionMode)
                  Positioned(
                    top: -4,
                    left: 14,
                    child: CustomPaint(
                      size: const Size(11, 18),
                      painter: _BookmarkRibbonPainter(
                        color: book.progress >= 0.99
                            ? const Color(0xFF16A34A)
                            : theme.colorScheme.primary,
                      ),
                    ),
                  ),

                if (selectionMode)
                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        color: selected
                            ? theme.colorScheme.primary.withValues(alpha: 0.28)
                            : Colors.black.withValues(alpha: 0.14),
                        border: selected
                            ? Border.all(
                                color: theme.colorScheme.primary,
                                width: 2.5,
                              )
                            : null,
                      ),
                      alignment: Alignment.bottomRight,
                      padding: const EdgeInsets.all(6),
                      child: Icon(
                        selected
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                        color:
                            selected ? theme.colorScheme.primary : Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Recessed bookstore nameplate inlaid directly ON the front face of the shelf
/// plank directly beneath its book — making book-to-title ownership 100% clear
/// and keeping the alcove below completely uncluttered.
class _ShelfPlankNameplate extends StatelessWidget {
  const _ShelfPlankNameplate({
    required this.book,
    required this.isTimber,
    required this.isDark,
    required this.onTap,
    required this.onLongPress,
  });

  final Book book;
  final bool isTimber;
  final bool isDark;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final percent = (book.progress * 100).round();

    if (!isTimber) {
      // Clean minimalist typography directly on the Floating Ledge front beam
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  book.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.88),
                    fontWeight: FontWeight.w600,
                    fontSize: 10,
                    height: 1.1,
                  ),
                ),
              ),
              if (percent > 0) ...[
                const SizedBox(width: 4),
                Text(
                  '$percent%',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w700,
                    fontSize: 9.5,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    // Recessed ivory/espresso library index plaque inlaid into the wooden fascia
    final plateBg = isDark
        ? const Color(0xFF1D1611).withValues(alpha: 0.88)
        : const Color(0xFFF8F3EA).withValues(alpha: 0.90);
    final plateBorder = isDark
        ? const Color(0xFF6B533F).withValues(alpha: 0.45)
        : const Color(0xFF8A6541).withValues(alpha: 0.35);
    final titleColor =
        isDark ? const Color(0xFFEDE3D5) : const Color(0xFF3A2A1D);
    final pctColor = isDark
        ? const Color(0xFF9CD4AD)
        : Color.lerp(theme.colorScheme.primary, const Color(0xFF1B4332), 0.35)!;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        height: 20,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: plateBg,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: plateBorder, width: 0.8),
          boxShadow: [
            BoxShadow(
              color: Colors.white.withValues(alpha: isDark ? 0.05 : 0.28),
              offset: const Offset(0, 0.8),
            ),
          ],
        ),
        alignment: Alignment.centerLeft,
        child: Row(
          children: [
            Expanded(
              child: Text(
                book.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: titleColor,
                  fontWeight: FontWeight.w600,
                  fontSize: 10,
                  height: 1.05,
                ),
              ),
            ),
            if (percent > 0) ...[
              const SizedBox(width: 4),
              Text(
                '$percent%',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: pctColor,
                  fontWeight: FontWeight.w700,
                  fontSize: 9,
                  height: 1.05,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Paints a small folded fabric bookmark ribbon at the top edge of an active book.
class _BookmarkRibbonPainter extends CustomPainter {
  const _BookmarkRibbonPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(size.width * 0.5, size.height - 4.5)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawShadow(path, Colors.black.withValues(alpha: 0.45), 2.5, false);
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(color, Colors.white, 0.14)!,
            color,
            Color.lerp(color, Colors.black, 0.18)!,
          ],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(covariant _BookmarkRibbonPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Shared procedural organic wood-grain fiber helper.
void _paintProceduralWoodGrain(
  Canvas canvas,
  Rect rect, {
  required int seed,
  required Color grainColor,
  required int lineCount,
}) {
  final paint = Paint()
    ..color = grainColor
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.85;

  for (var i = 0; i < lineCount; i++) {
    final t = (i + 0.5) / lineCount;
    final baseY = rect.top + rect.height * t;
    final freq1 = 0.014 + ((seed + i * 7) % 5) * 0.003;
    final freq2 = 0.031 + ((seed + i * 3) % 4) * 0.004;
    final phase = (seed * 1.7 + i * 2.3);
    final amp = 0.9 + ((seed + i) % 3) * 0.45;

    final path = Path();
    const step = 18.0;
    for (double x = rect.left; x <= rect.right + step; x += step) {
      final dy = math.sin(x * freq1 + phase) * amp +
          math.cos(x * freq2 - phase * 0.6) * (amp * 0.45);
      if (x == rect.left) {
        path.moveTo(x, baseY + dy);
      } else {
        path.lineTo(x, baseY + dy);
      }
    }
    canvas.drawPath(path, paint);
  }
}

/// Paints the sculpted top timber crown molding so the top of the bookcase is
/// immediately recognizable beneath the Continue Reading card.
class _TimberCrownPainter extends CustomPainter {
  const _TimberCrownPainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final outerRRect = RRect.fromRectAndCorners(
      Rect.fromLTRB(0, 0, w, h),
      topLeft: const Radius.circular(13),
      topRight: const Radius.circular(13),
    );

    final topColor =
        isDark ? const Color(0xFF5D4635) : const Color(0xFFDDC09D);
    final midColor =
        isDark ? const Color(0xFF453326) : const Color(0xFFC19B74);
    final lowColor =
        isDark ? const Color(0xFF2D2118) : const Color(0xFF9C7651);

    canvas.drawRRect(
      outerRRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.55, 1.0],
          colors: [topColor, midColor, lowColor],
        ).createShader(outerRRect.outerRect),
    );

    canvas.save();
    canvas.clipRRect(outerRRect);
    _paintProceduralWoodGrain(
      canvas,
      outerRRect.outerRect,
      seed: 101,
      grainColor: isDark
          ? const Color(0xFF1A120C).withValues(alpha: 0.40)
          : const Color(0xFF724F2E).withValues(alpha: 0.20),
      lineCount: 6,
    );

    canvas.drawLine(
      const Offset(10, 1.2),
      Offset(w - 10, 1.2),
      Paint()
        ..color = (isDark ? const Color(0xFFEBD0B0) : Colors.white)
            .withValues(alpha: isDark ? 0.24 : 0.58)
        ..strokeWidth = 1.2,
    );

    canvas.drawLine(
      Offset(0, h - 4.5),
      Offset(w, h - 4.5),
      Paint()
        ..color = Colors.black.withValues(alpha: isDark ? 0.36 : 0.16)
        ..strokeWidth = 1.0,
    );
    canvas.drawLine(
      Offset(0, h - 3.3),
      Offset(w, h - 3.3),
      Paint()
        ..color = (isDark ? const Color(0xFFE7C7A3) : Colors.white)
            .withValues(alpha: isDark ? 0.14 : 0.32)
        ..strokeWidth = 0.9,
    );

    canvas.drawLine(
      Offset(0, h - 0.5),
      Offset(w, h - 0.5),
      Paint()
        ..color = Colors.black.withValues(alpha: isDark ? 0.58 : 0.30)
        ..strokeWidth = 1.0,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TimberCrownPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}

/// Paints the sleek stepped bottom timber plinth foot that caps the final
/// shelf fascia cleanly with rounded bottom corners and a soft floor shadow.
class _TimberPlinthPainter extends CustomPainter {
  const _TimberPlinthPainter({
    required this.isDark,
    required this.plinthHeight,
  });

  final bool isDark;
  final double plinthHeight;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final ph = plinthHeight;

    // Soft floor shadow resting beneath the finished bookcase plinth
    final shadowRRect = RRect.fromRectAndRadius(
      Rect.fromLTRB(10, ph - 3, w - 10, ph + 7),
      const Radius.circular(10),
    );
    canvas.drawRRect(
      shadowRRect,
      Paint()
        ..color = Colors.black.withValues(alpha: isDark ? 0.52 : 0.22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );

    final plinthRRect = RRect.fromRectAndCorners(
      Rect.fromLTRB(4, 0, w - 4, ph),
      bottomLeft: const Radius.circular(11),
      bottomRight: const Radius.circular(11),
    );

    final topColor =
        isDark ? const Color(0xFF33251C) : const Color(0xFFA07852);
    final lowColor =
        isDark ? const Color(0xFF211711) : const Color(0xFF7D5A39);

    canvas.drawRRect(
      plinthRRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [topColor, lowColor],
        ).createShader(plinthRRect.outerRect),
    );

    canvas.save();
    canvas.clipRRect(plinthRRect);
    _paintProceduralWoodGrain(
      canvas,
      plinthRRect.outerRect,
      seed: 207,
      grainColor: isDark
          ? const Color(0xFF140D08).withValues(alpha: 0.44)
          : const Color(0xFF5D3E21).withValues(alpha: 0.22),
      lineCount: 4,
    );

    // Recessed toe-kick shadow immediately under the final shelf plank
    canvas.drawLine(
      const Offset(4, 0.8),
      Offset(w - 4, 0.8),
      Paint()
        ..color = Colors.black.withValues(alpha: isDark ? 0.55 : 0.28)
        ..strokeWidth = 1.6,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TimberPlinthPainter oldDelegate) =>
      oldDelegate.isDark != isDark || oldDelegate.plinthHeight != plinthHeight;
}

/// Paints LunarLeaf's original **Studio Shelf** (Nordic Oak in Light mode,
/// Smoked Walnut in Dark mode): a recessed gallery plaster alcove with subtle
/// overhead spotlights, slim vertical timber frames, a 2.5D perspective top
/// shelf deck, and a richly grained beveled front timber fascia holding inlaid
/// title plaques directly beneath each book.
class _StudioTimberShelfPainter extends CustomPainter {
  const _StudioTimberShelfPainter({
    required this.rowSeed,
    required this.isFirstRow,
    required this.isLastRow,
    required this.columns,
    required this.occupiedColumns,
    required this.isDark,
    required this.fasciaHeight,
    required this.deckFrontLip,
    required this.deckBackDepth,
    required this.accentColor,
  });

  final int rowSeed;
  final bool isFirstRow;
  final bool isLastRow;
  final int columns;
  final int occupiedColumns;
  final bool isDark;
  final double fasciaHeight;
  final double deckFrontLip;
  final double deckBackDepth;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    const frameW = 7.0;

    final fasciaBottom = h;
    final fasciaTop = fasciaBottom - fasciaHeight;
    final deckBackY = fasciaTop - (deckFrontLip + deckBackDepth);

    // 1. Recessed gallery wall backdrop
    final wallTop = isDark ? const Color(0xFF181C22) : const Color(0xFFF3EFE8);
    final wallMid = isDark ? const Color(0xFF1D222A) : const Color(0xFFECE6DC);
    final wallLow = isDark ? const Color(0xFF15191F) : const Color(0xFFE3DBD0);

    final alcoveRect = Rect.fromLTRB(0, 0, w, fasciaTop);
    canvas.drawRect(
      alcoveRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.45, 1.0],
          colors: [wallLow, wallTop, wallMid],
        ).createShader(alcoveRect),
    );

    // 2. Soft gallery overhead spotlight cones over occupied book bays
    final bayWidth = (w - frameW * 2) / columns;
    final spotCount = occupiedColumns.clamp(1, columns);
    for (var i = 0; i < spotCount; i++) {
      final cx = frameW + bayWidth * (i + 0.5);
      final spotRect = Rect.fromCenter(
        center: Offset(cx, deckBackY * 0.45),
        width: bayWidth * 1.15,
        height: deckBackY * 1.1,
      );
      canvas.drawOval(
        spotRect,
        Paint()
          ..shader = RadialGradient(
            colors: [
              (isDark ? const Color(0xFFFFE4B5) : Colors.white)
                  .withValues(alpha: isDark ? 0.055 : 0.42),
              Colors.transparent,
            ],
          ).createShader(spotRect),
      );
    }

    // 3. Soft ambient shadow cast downward from the crown or previous shelf plank
    final topShadowHeight = isFirstRow ? 18.0 : 22.0;
    final topShadowRect = Rect.fromLTRB(frameW, 0, w - frameW, topShadowHeight);
    canvas.drawRect(
      topShadowRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: isDark ? 0.52 : 0.22),
            Colors.black.withValues(alpha: isDark ? 0.16 : 0.05),
            Colors.transparent,
          ],
        ).createShader(topShadowRect),
    );

    // 4. Slim architectural vertical side stiles framing the bookcase
    final stileLight =
        isDark ? const Color(0xFF47372B) : const Color(0xFFCBB192);
    final stileDark =
        isDark ? const Color(0xFF2B2018) : const Color(0xFF9F815F);

    canvas.drawRect(
      Rect.fromLTRB(0, 0, frameW, fasciaTop),
      Paint()
        ..shader = LinearGradient(
          colors: [stileDark, stileLight, stileDark.withValues(alpha: 0.9)],
        ).createShader(Rect.fromLTRB(0, 0, frameW, fasciaTop)),
    );
    canvas.drawRect(
      Rect.fromLTRB(w - frameW, 0, w, fasciaTop),
      Paint()
        ..shader = LinearGradient(
          colors: [stileDark.withValues(alpha: 0.9), stileLight, stileDark],
        ).createShader(Rect.fromLTRB(w - frameW, 0, w, fasciaTop)),
    );
    // Subtle inner vertical shadow next to each side stile
    canvas.drawRect(
      Rect.fromLTRB(frameW, 0, frameW + 8, fasciaTop),
      Paint()
        ..shader = LinearGradient(
          colors: [
            Colors.black.withValues(alpha: isDark ? 0.34 : 0.11),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTRB(frameW, 0, frameW + 8, fasciaTop)),
    );
    canvas.drawRect(
      Rect.fromLTRB(w - frameW - 8, 0, w - frameW, fasciaTop),
      Paint()
        ..shader = LinearGradient(
          colors: [
            Colors.transparent,
            Colors.black.withValues(alpha: isDark ? 0.34 : 0.11),
          ],
        ).createShader(Rect.fromLTRB(w - frameW - 8, 0, w - frameW, fasciaTop)),
    );

    // 5. 2.5D Perspective Top Shelf Deck (Nordic Oak / Smoked Walnut)
    final deckPath = Path()
      ..moveTo(frameW, deckBackY)
      ..lineTo(w - frameW, deckBackY)
      ..lineTo(w, fasciaTop)
      ..lineTo(0, fasciaTop)
      ..close();

    final deckBackColor =
        isDark ? const Color(0xFF31251D) : const Color(0xFFB59674);
    final deckMidColor =
        isDark ? const Color(0xFF4C3A2C) : const Color(0xFFD5BC9D);
    final deckFrontColor =
        isDark ? const Color(0xFF5D4736) : const Color(0xFFE2CCA9);

    canvas.drawPath(
      deckPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.55, 1.0],
          colors: [deckBackColor, deckMidColor, deckFrontColor],
        ).createShader(Rect.fromLTRB(0, deckBackY, w, fasciaTop)),
    );

    canvas.drawLine(
      Offset(frameW, deckBackY),
      Offset(w - frameW, deckBackY),
      Paint()
        ..color = Colors.black.withValues(alpha: isDark ? 0.45 : 0.16)
        ..strokeWidth = 1.0,
    );

    canvas.save();
    canvas.clipPath(deckPath);
    _paintProceduralWoodGrain(
      canvas,
      Rect.fromLTRB(0, deckBackY, w, fasciaTop),
      seed: rowSeed * 17 + 3,
      grainColor: isDark
          ? const Color(0xFF211711).withValues(alpha: 0.36)
          : const Color(0xFF8C6A47).withValues(alpha: 0.16),
      lineCount: 7,
    );
    canvas.restore();

    // 6. Sturdy Beveled Timber Front Fascia (houses the inlaid title plaques)
    final fasciaRect = Rect.fromLTRB(0, fasciaTop, w, fasciaBottom);
    final fasciaShape = isLastRow
        ? RRect.fromRectAndCorners(
            fasciaRect,
            bottomLeft: const Radius.circular(6),
            bottomRight: const Radius.circular(6),
          )
        : RRect.fromRectAndRadius(fasciaRect, Radius.zero);

    final fasciaTopColor =
        isDark ? const Color(0xFF543F30) : const Color(0xFFCDA882);
    final fasciaMidColor =
        isDark ? const Color(0xFF3E2E22) : const Color(0xFFB38B63);
    final fasciaLowColor =
        isDark ? const Color(0xFF291E16) : const Color(0xFF8E6945);

    canvas.drawRRect(
      fasciaShape,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.50, 1.0],
          colors: [fasciaTopColor, fasciaMidColor, fasciaLowColor],
        ).createShader(fasciaRect),
    );

    canvas.save();
    canvas.clipRRect(fasciaShape);
    _paintProceduralWoodGrain(
      canvas,
      fasciaRect,
      seed: rowSeed * 29 + 11,
      grainColor: isDark
          ? const Color(0xFF1A120C).withValues(alpha: 0.42)
          : const Color(0xFF6E4B2B).withValues(alpha: 0.20),
      lineCount: 9,
    );
    canvas.restore();

    // Crisp specular top bevel highlight along the shelf front lip
    canvas.drawLine(
      Offset(0, fasciaTop + 0.6),
      Offset(w, fasciaTop + 0.6),
      Paint()
        ..color = (isDark ? const Color(0xFFE7C7A3) : Colors.white)
            .withValues(alpha: isDark ? 0.22 : 0.50)
        ..strokeWidth = 1.1,
    );

    // Crisp dark bottom edge lip cleanly separating this shelf from the bay below
    canvas.drawLine(
      Offset(isLastRow ? 4 : 0, fasciaBottom - 0.5),
      Offset(w - (isLastRow ? 4 : 0), fasciaBottom - 0.5),
      Paint()
        ..color = Colors.black.withValues(alpha: isDark ? 0.55 : 0.28)
        ..strokeWidth = 1.0,
    );
  }

  @override
  bool shouldRepaint(covariant _StudioTimberShelfPainter oldDelegate) =>
      oldDelegate.rowSeed != rowSeed ||
      oldDelegate.isFirstRow != isFirstRow ||
      oldDelegate.isLastRow != isLastRow ||
      oldDelegate.columns != columns ||
      oldDelegate.occupiedColumns != occupiedColumns ||
      oldDelegate.isDark != isDark ||
      oldDelegate.accentColor != accentColor;
}

/// Paints LunarLeaf's minimalist **Floating Ledge** shelf:
/// a sleek floating matte-stone architectural beam carrying book titles
/// directly on its front edge, with warm indirect LED under-shelf glow.
class _FloatingLedgeShelfPainter extends CustomPainter {
  const _FloatingLedgeShelfPainter({
    required this.isDark,
    required this.underGlowGap,
    required this.railHeight,
    required this.deckFrontLip,
    required this.deckBackDepth,
    required this.surfaceColor,
    required this.primaryColor,
  });

  final bool isDark;
  final double underGlowGap;
  final double railHeight;
  final double deckFrontLip;
  final double deckBackDepth;
  final Color surfaceColor;
  final Color primaryColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    const marginX = 12.0;

    final railBottom = h - underGlowGap;
    final railTop = railBottom - railHeight;
    final deckBackY = railTop - (deckFrontLip + deckBackDepth);

    // 1. Soft indirect warm LED glow underneath the floating shelf
    final glowRect = Rect.fromLTRB(
      marginX + 12,
      railBottom - 2,
      w - marginX - 12,
      railBottom + underGlowGap + 8,
    );
    final glowColor = isDark
        ? Color.lerp(primaryColor, const Color(0xFFF59E0B), 0.45)!
        : primaryColor;
    canvas.drawOval(
      glowRect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -0.7),
          radius: 0.85,
          colors: [
            glowColor.withValues(alpha: isDark ? 0.24 : 0.14),
            Colors.transparent,
          ],
        ).createShader(glowRect),
    );

    // 2. Soft architectural drop shadow under the floating beam
    final shadowRRect = RRect.fromRectAndRadius(
      Rect.fromLTRB(
        marginX + 4,
        railBottom - 1,
        w - marginX - 4,
        railBottom + 6,
      ),
      const Radius.circular(6),
    );
    canvas.drawRRect(
      shadowRRect,
      Paint()
        ..color = Colors.black.withValues(alpha: isDark ? 0.55 : 0.16)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );

    // 3. Subtle perspective top surface of the floating stone/matte shelf
    final deckPath = Path()
      ..moveTo(marginX + 8, deckBackY)
      ..lineTo(w - marginX - 8, deckBackY)
      ..lineTo(w - marginX, railTop)
      ..lineTo(marginX, railTop)
      ..close();

    final deckTopColor = isDark
        ? const Color(0xFF262D36)
        : Color.lerp(surfaceColor, const Color(0xFFDDE5DC), 0.65)!;
    final deckFrontColor = isDark
        ? const Color(0xFF343E4B)
        : Color.lerp(surfaceColor, Colors.white, 0.85)!;

    canvas.drawPath(
      deckPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [deckTopColor, deckFrontColor],
        ).createShader(Rect.fromLTRB(marginX, deckBackY, w - marginX, railTop)),
    );

    // 4. Sleek floating front beam (houses the title + progress cleanly)
    final railRect = RRect.fromRectAndCorners(
      Rect.fromLTRB(marginX, railTop, w - marginX, railBottom),
      bottomLeft: const Radius.circular(8),
      bottomRight: const Radius.circular(8),
      topLeft: const Radius.circular(2),
      topRight: const Radius.circular(2),
    );

    final railTopColor =
        isDark ? const Color(0xFF3B4553) : const Color(0xFFEAF0EA);
    final railBottomColor =
        isDark ? const Color(0xFF242B35) : const Color(0xFFD2DDD3);

    canvas.drawRRect(
      railRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [railTopColor, railBottomColor],
        ).createShader(railRect.outerRect),
    );

    // Crisp specular edge line along the top front of the floating ledge
    canvas.drawLine(
      Offset(marginX + 2, railTop + 0.6),
      Offset(w - marginX - 2, railTop + 0.6),
      Paint()
        ..color = Colors.white.withValues(alpha: isDark ? 0.16 : 0.85)
        ..strokeWidth = 1.0,
    );

    // Subtle accent LED strip hairline along the underside of the floating beam
    canvas.drawLine(
      Offset(marginX + 24, railBottom - 0.5),
      Offset(w - marginX - 24, railBottom - 0.5),
      Paint()
        ..color = glowColor.withValues(alpha: isDark ? 0.45 : 0.28)
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(covariant _FloatingLedgeShelfPainter oldDelegate) =>
      oldDelegate.isDark != isDark ||
      oldDelegate.surfaceColor != surfaceColor ||
      oldDelegate.primaryColor != primaryColor;
}
