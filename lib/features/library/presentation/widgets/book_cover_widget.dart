import 'dart:io';

import 'package:flutter/material.dart';

import '../../../../core/models/book.dart';

/// Displays an extracted/custom book cover image or a styled typography fallback
/// cover with book-spine lighting and format badge.
class BookCoverWidget extends StatelessWidget {
  const BookCoverWidget({
    super.key,
    required this.book,
    this.width,
    this.height,
    this.borderRadius = 10,
    this.showFormatBadge = true,
    this.showProgressBar = false,
    this.showPageEdges = false,
    this.elevationShadow = true,
  });

  final Book book;
  final double? width;
  final double? height;
  final double borderRadius;
  final bool showFormatBadge;
  final bool showProgressBar;
  final bool showPageEdges;
  final bool elevationShadow;

  static const _coverPalettes = <(Color, Color)>[
    (Color(0xFF1E3A5F), Color(0xFF0F172A)),
    (Color(0xFF3F2E56), Color(0xFF1E1B4B)),
    (Color(0xFF14532D), Color(0xFF052E16)),
    (Color(0xFF7C2D12), Color(0xFF431407)),
    (Color(0xFF155E75), Color(0xFF083344)),
    (Color(0xFF881337), Color(0xFF4C0519)),
    (Color(0xFF78350F), Color(0xFF451A03)),
    (Color(0xFF334155), Color(0xFF0F172A)),
  ];

  @override
  Widget build(BuildContext context) {
    final coverPath = book.coverPath;
    final hasFileCover = coverPath != null &&
        coverPath.isNotEmpty &&
        File(coverPath).existsSync();

    final radius = BorderRadius.circular(borderRadius);
    final child = ClipRRect(
      borderRadius: radius,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (hasFileCover)
            Image.file(
              File(coverPath),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _TypographyFallbackCover(book: book),
            )
          else
            _TypographyFallbackCover(book: book),

          // Subtle spine crease lighting on the left edge
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 8,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.black.withValues(alpha: 0.28),
                    Colors.white.withValues(alpha: 0.10),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),

          if (showFormatBadge)
            Positioned(
              top: 6,
              right: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.62),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  book.fileFormat.name.toUpperCase(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            ),

          if (book.isFavorite)
            Positioned(
              top: 6,
              left: 6,
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.52),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.favorite,
                  size: 11,
                  color: Color(0xFFF43F5E),
                ),
              ),
            ),

          // Subtle 3D stacked paper page edge on the right side for shelf volumes
          if (showPageEdges)
            Positioned(
              right: 0,
              top: 2,
              bottom: 2,
              width: 3.5,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.black.withValues(alpha: 0.24),
                      const Color(0xFFF5F0E6).withValues(alpha: 0.88),
                      const Color(0xFFD6CEC0).withValues(alpha: 0.85),
                    ],
                  ),
                ),
              ),
            ),

          if (showProgressBar && book.progress > 0)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                height: 4,
                color: Colors.black.withValues(alpha: 0.35),
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: book.progress.clamp(0.0, 1.0),
                  child: Container(
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: elevationShadow
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.22),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ]
            : null,
      ),
      child: child,
    );
  }
}

class _TypographyFallbackCover extends StatelessWidget {
  const _TypographyFallbackCover({required this.book});

  final Book book;

  @override
  Widget build(BuildContext context) {
    final hash = book.title.codeUnits.fold<int>(0, (acc, c) => acc + c * 31);
    final (topColor, bottomColor) = BookCoverWidget
        ._coverPalettes[hash.abs() % BookCoverWidget._coverPalettes.length];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact =
            constraints.maxHeight < 72 || constraints.maxWidth < 56;
        final initial = book.title.trim().isNotEmpty
            ? book.title.trim()[0].toUpperCase()
            : 'L';

        if (isCompact) {
          return Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [topColor, bottomColor],
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              initial,
              style: const TextStyle(
                color: Color(0xFFFFFBEB),
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
          );
        }

        return Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [topColor, bottomColor],
            ),
          ),
          padding: const EdgeInsets.fromLTRB(12, 22, 10, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 24,
                height: 2,
                decoration: BoxDecoration(
                  color: const Color(0xFFFBBF24).withValues(alpha: 0.8),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: Text(
                  book.title,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFFFFBEB),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
              ),
              if (book.author.trim().isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  book.author,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.72),
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
