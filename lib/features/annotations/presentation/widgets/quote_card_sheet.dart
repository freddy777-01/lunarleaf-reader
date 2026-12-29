import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/constants/app_brand.dart';
import '../../../../core/widgets/lunarleaf_logo.dart';

class _QuoteCardStyle {
  const _QuoteCardStyle({
    required this.name,
    required this.gradient,
    required this.textColor,
    required this.accentColor,
  });

  final String name;
  final List<Color> gradient;
  final Color textColor;
  final Color accentColor;
}

/// Moon+ Reader-style Quote Card Image Generator with 5 curated visual card
/// themes and PNG export via [RepaintBoundary] + OS share sheet.
class QuoteCardSheet extends StatefulWidget {
  const QuoteCardSheet({
    super.key,
    required this.quoteText,
    required this.bookTitle,
    this.author = '',
    this.note,
  });

  final String quoteText;
  final String bookTitle;
  final String author;
  final String? note;

  static Future<void> show(
    BuildContext context, {
    required String quoteText,
    required String bookTitle,
    String author = '',
    String? note,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => QuoteCardSheet(
        quoteText: quoteText,
        bookTitle: bookTitle,
        author: author,
        note: note,
      ),
    );
  }

  @override
  State<QuoteCardSheet> createState() => _QuoteCardSheetState();
}

class _QuoteCardSheetState extends State<QuoteCardSheet> {
  final GlobalKey _cardBoundaryKey = GlobalKey();
  int _selectedStyle = 0;
  bool _exporting = false;

  static const _styles = [
    _QuoteCardStyle(
      name: 'Midnight Moon',
      gradient: [Color(0xFF0B1120), Color(0xFF1E1B4B)],
      textColor: Color(0xFFFFFBEB),
      accentColor: Color(0xFFFBBF24),
    ),
    _QuoteCardStyle(
      name: 'Warm Parchment',
      gradient: [Color(0xFFFAF3E0), Color(0xFFEEE2C6)],
      textColor: Color(0xFF3A2D1F),
      accentColor: Color(0xFFB45309),
    ),
    _QuoteCardStyle(
      name: 'Emerald Forest',
      gradient: [Color(0xFF064E3B), Color(0xFF022C22)],
      textColor: Color(0xFFECFDF5),
      accentColor: Color(0xFF34D399),
    ),
    _QuoteCardStyle(
      name: 'Crimson Dusk',
      gradient: [Color(0xFF4C0519), Color(0xFF1F1226)],
      textColor: Color(0xFFFFF1F2),
      accentColor: Color(0xFFFB7185),
    ),
    _QuoteCardStyle(
      name: 'Minimal Ivory',
      gradient: [Color(0xFFFFFFFF), Color(0xFFF1F5F9)],
      textColor: Color(0xFF0F172A),
      accentColor: Color(0xFFD97706),
    ),
  ];

  Future<void> _shareAsImage() async {
    setState(() => _exporting = true);
    try {
      final boundary = _cardBoundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return;

      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;

      final tempDir = await getTemporaryDirectory();
      final outFile = File(
        p.join(
          tempDir.path,
          'lunarleaf_quote_${DateTime.now().millisecondsSinceEpoch}.png',
        ),
      );
      await outFile.writeAsBytes(byteData.buffer.asUint8List(), flush: true);

      await Share.shareXFiles(
        [XFile(outFile.path)],
        text: '"${widget.quoteText}" — ${widget.bookTitle}',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not export quote image: $e')),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = _styles[_selectedStyle];

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Share Quote Card',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 14),

            // Renderable quote card
            RepaintBoundary(
              key: _cardBoundaryKey,
              child: Container(
                key: const ValueKey('quote_card_preview'),
                width: double.infinity,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: style.gradient,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.2),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '“',
                      style: TextStyle(
                        color: style.accentColor,
                        fontSize: 44,
                        height: 0.7,
                        fontFamily: 'serif',
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      widget.quoteText,
                      style: TextStyle(
                        color: style.textColor,
                        fontSize: 17,
                        height: 1.55,
                        fontFamily: 'serif',
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (widget.note != null && widget.note!.trim().isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: style.textColor.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          widget.note!.trim(),
                          style: TextStyle(
                            color: style.textColor.withValues(alpha: 0.85),
                            fontSize: 12.5,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    Divider(color: style.accentColor.withValues(alpha: 0.35)),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.bookTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: style.textColor,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                ),
                              ),
                              if (widget.author.isNotEmpty)
                                Text(
                                  widget.author,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: style.textColor.withValues(alpha: 0.72),
                                    fontSize: 12,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const LunarLeafLogo(size: 22, borderRadius: 6),
                            const SizedBox(width: 6),
                            Text(
                              AppBrand.shortName,
                              style: TextStyle(
                                color: style.accentColor,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),

            // Card style picker
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < _styles.length; i++)
                  ChoiceChip(
                    label: Text(_styles[i].name),
                    avatar: CircleAvatar(
                      backgroundColor: _styles[i].gradient.first,
                      radius: 8,
                    ),
                    selected: _selectedStyle == i,
                    onSelected: (_) => setState(() => _selectedStyle = i),
                  ),
              ],
            ),

            const SizedBox(height: 18),

            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _exporting ? null : _shareAsImage,
                icon: _exporting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.share_rounded),
                label: Text(_exporting ? 'Rendering PNG...' : 'Share Quote Image'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
