import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Opens a full-screen black lightbox image viewer with pinch-to-zoom (up to
/// 6×), double-tap zoom, 90° rotation, optional night-invert toggle, and share.
Future<void> showReaderImageViewer(
  BuildContext context, {
  required Uint8List imageBytes,
  String? caption,
  String? title,
}) {
  return Navigator.of(context).push<void>(
    PageRouteBuilder<void>(
      opaque: true,
      barrierColor: Colors.black,
      transitionDuration: const Duration(milliseconds: 200),
      reverseTransitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (_, _, _) => ReaderImageViewerScreen(
        imageBytes: imageBytes,
        caption: caption,
        title: title,
      ),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
}

class ReaderImageViewerScreen extends StatefulWidget {
  const ReaderImageViewerScreen({
    super.key,
    required this.imageBytes,
    this.caption,
    this.title,
  });

  final Uint8List imageBytes;
  final String? caption;
  final String? title;

  @override
  State<ReaderImageViewerScreen> createState() =>
      _ReaderImageViewerScreenState();
}

class _ReaderImageViewerScreenState extends State<ReaderImageViewerScreen>
    with SingleTickerProviderStateMixin {
  final TransformationController _transformController =
      TransformationController();
  late final AnimationController _zoomAnimController;
  Animation<Matrix4>? _zoomAnimation;

  Offset _doubleTapLocalPos = Offset.zero;
  double _currentScale = 1.0;
  int _quarterTurns = 0;
  bool _invertColors = false;
  bool _showOverlay = true;

  static const ColorFilter _softInvertFilter = ColorFilter.matrix(<double>[
    -0.88, 0, 0, 0, 232,
    0, -0.88, 0, 0, 228,
    0, 0, -0.88, 0, 220,
    0, 0, 0, 1, 0,
  ]);

  @override
  void initState() {
    super.initState();
    _zoomAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(() {
        final anim = _zoomAnimation;
        if (anim != null) {
          _transformController.value = anim.value;
          _syncScale();
        }
      });
    _transformController.addListener(_syncScale);
  }

  @override
  void dispose() {
    _transformController.removeListener(_syncScale);
    _transformController.dispose();
    _zoomAnimController.dispose();
    super.dispose();
  }

  void _syncScale() {
    final next = _transformController.value.getMaxScaleOnAxis();
    if ((next - _currentScale).abs() > 0.01 && mounted) {
      setState(() => _currentScale = next);
    }
  }

  void _animateToMatrix(Matrix4 target) {
    _zoomAnimation = Matrix4Tween(
      begin: _transformController.value,
      end: target,
    ).animate(
      CurvedAnimation(
        parent: _zoomAnimController,
        curve: Curves.easeOutCubic,
      ),
    );
    _zoomAnimController.forward(from: 0);
  }

  void _handleDoubleTap() {
    if (_currentScale > 1.15) {
      _animateToMatrix(Matrix4.identity());
    } else {
      const targetScale = 2.5;
      final x = -_doubleTapLocalPos.dx * (targetScale - 1);
      final y = -_doubleTapLocalPos.dy * (targetScale - 1);
      final zoomed = Matrix4.identity()
        ..translateByDouble(x, y, 0, 1)
        ..scaleByDouble(targetScale, targetScale, 1, 1);
      _animateToMatrix(zoomed);
    }
  }

  void _resetZoom() {
    _animateToMatrix(Matrix4.identity());
  }

  Future<void> _shareImage() async {
    try {
      final tempDir = await getTemporaryDirectory();
      final file = File(
        p.join(
          tempDir.path,
          'lunarleaf_image_${DateTime.now().millisecondsSinceEpoch}.png',
        ),
      );
      await file.writeAsBytes(widget.imageBytes, flush: true);
      await Share.shareXFiles(
        [XFile(file.path)],
        text: widget.caption ?? widget.title,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not share image: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scalePct = (_currentScale * 100).round();

    Widget imageWidget = Image.memory(
      widget.imageBytes,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
    );
    if (_invertColors) {
      imageWidget = ColorFiltered(
        colorFilter: _softInvertFilter,
        child: imageWidget,
      );
    }
    if (_quarterTurns != 0) {
      imageWidget = RotatedBox(
        quarterTurns: _quarterTurns,
        child: imageWidget,
      );
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        key: const ValueKey('reader_image_viewer_screen'),
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // Fullscreen pinch-to-zoom & double-tap zoom canvas
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _showOverlay = !_showOverlay),
              onDoubleTapDown: (d) => _doubleTapLocalPos = d.localPosition,
              onDoubleTap: _handleDoubleTap,
              child: InteractiveViewer(
                key: const ValueKey('reader_image_interactive_viewer'),
                transformationController: _transformController,
                minScale: 0.85,
                maxScale: 6.0,
                panEnabled: true,
                scaleEnabled: true,
                boundaryMargin: const EdgeInsets.all(64),
                child: Center(child: imageWidget),
              ),
            ),

            // Top-right close button (matching Moon+ Reader lightbox)
            if (_showOverlay)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                    child: Row(
                      children: [
                        if (widget.title != null && widget.title!.isNotEmpty)
                          Expanded(
                            child: Text(
                              widget.title!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          )
                        else
                          const Spacer(),
                        IconButton(
                          key: const ValueKey('reader_image_viewer_close'),
                          tooltip: 'Close image viewer',
                          style: IconButton.styleFrom(
                            backgroundColor:
                                Colors.black.withValues(alpha: 0.55),
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.close_rounded, size: 22),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // Bottom caption + compact zoom/rotate/invert/share control pill
            if (_showOverlay)
              Positioned(
                left: 16,
                right: 16,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.caption != null &&
                            widget.caption!.trim().isNotEmpty)
                          Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              widget.caption!,
                              textAlign: TextAlign.center,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12.5,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                          ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xCC1A1917),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.14),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TextButton(
                                key: const ValueKey('image_viewer_zoom_reset'),
                                onPressed: _resetZoom,
                                style: TextButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                ),
                                child: Text(
                                  '$scalePct%',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              IconButton(
                                key: const ValueKey('image_viewer_rotate'),
                                tooltip: 'Rotate 90°',
                                visualDensity: VisualDensity.compact,
                                color: Colors.white,
                                onPressed: () => setState(
                                  () => _quarterTurns = (_quarterTurns + 1) % 4,
                                ),
                                icon: const Icon(
                                  Icons.rotate_right_rounded,
                                  size: 20,
                                ),
                              ),
                              IconButton(
                                key: const ValueKey('image_viewer_invert'),
                                tooltip: _invertColors
                                    ? 'Original colors'
                                    : 'Night invert image',
                                visualDensity: VisualDensity.compact,
                                color: _invertColors
                                    ? const Color(0xFFFBBF24)
                                    : Colors.white,
                                onPressed: () => setState(
                                  () => _invertColors = !_invertColors,
                                ),
                                icon: const Icon(
                                  Icons.invert_colors_rounded,
                                  size: 20,
                                ),
                              ),
                              IconButton(
                                key: const ValueKey('image_viewer_share'),
                                tooltip: 'Share / Save image',
                                visualDensity: VisualDensity.compact,
                                color: Colors.white,
                                onPressed: _shareImage,
                                icon: const Icon(Icons.share_outlined, size: 19),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
