import 'package:flutter/material.dart';

import '../../../core/constants/app_brand.dart';
import '../../../core/widgets/lunarleaf_logo.dart';

/// Interactive multi-step onboarding tour for LunarLeaf Reader.
///
/// Shown automatically on first launch (with an always-available **Skip**
/// button on every step) and replayable anytime from **Settings → App Tour**.
class AppTourScreen extends StatefulWidget {
  const AppTourScreen({
    super.key,
    this.isReplay = false,
    this.onCompleted,
  });

  final bool isReplay;
  final VoidCallback? onCompleted;

  static Future<void> show(
    BuildContext context, {
    bool isReplay = false,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => AppTourScreen(isReplay: isReplay),
      ),
    );
  }

  @override
  State<AppTourScreen> createState() => _AppTourScreenState();
}

class _AppTourScreenState extends State<AppTourScreen> {
  final PageController _pageController = PageController();
  int _pageIndex = 0;

  static const List<_TourSlide> _slides = [
    _TourSlide(
      useBrandLogo: true,
      icon: Icons.auto_stories_rounded,
      eyebrow: 'WELCOME TO ${AppBrand.fullName}',
      title: 'All Your Books, One Calm Shelf',
      description:
          'Organize your library on our handcrafted Studio Shelf, Floating Ledge, Editorial Cards, or Detailed List—with custom shelves, tags, and a bundled starter book ready right away.',
      highlights: [
        'EPUB & PDF',
        'TXT & FB2',
        'CBZ / CBR Comics',
        'MOBI / AZW3',
        'DOCX & Markdown',
      ],
    ),
    _TourSlide(
      icon: Icons.menu_book_rounded,
      eyebrow: 'READING EXPERIENCE',
      title: 'Paginated Curl or Smooth Scroll',
      description:
          'Read with realistic 3D Page Curl, Slide, Flip, or Continuous Vertical Scroll with elastic chapter transitions. Long-press any book illustration, diagram, or comic page to zoom up to 6×.',
      highlights: [
        '3D Page Curl',
        'Continuous Scroll',
        'Dual-Page Landscape',
        'Long-Press 6× Image Zoom',
      ],
    ),
    _TourSlide(
      icon: Icons.edit_note_rounded,
      eyebrow: 'ANNOTATIONS & LOOKUP',
      title: 'Highlight, Note & Look Up Words',
      description:
          'Long-press text to highlight in six curated colors with smooth selection handles, fold dog-ear bookmarks onto favorite pages, export Quote Cards, or query offline & installed dictionary apps.',
      highlights: [
        '6 Highlight Colors',
        'Dog-Ear Bookmarks',
        'Installed Dictionaries',
        'Quote Cards',
      ],
    ),
    _TourSlide(
      icon: Icons.wb_twilight_rounded,
      eyebrow: 'COMFORT, AUDIO & EYE-CARE',
      title: 'Read Aloud, Auto-Scroll & Dimmer',
      description:
          'Slide along either screen edge to adjust brightness with the Lunar Lumina dock, switch Day / Warm Night / AMOLED themes in one tap, or listen hands-free with Read Aloud (TTS) and 5-mode Auto-Scroll.',
      highlights: [
        'Lunar Lumina Edge Dimmer',
        'Read Aloud (TTS)',
        '5-Mode Auto-Scroll',
        'Blue-Light & Eye Rest',
      ],
    ),
    _TourSlide(
      icon: Icons.cloud_sync_rounded,
      eyebrow: 'SYNC, OPDS & PRIVACY',
      title: 'Your Library, Everywhere & Private',
      description:
          'Browse free OPDS catalogs, sync progress to your own Google Drive, Dropbox, or WebDAV, transfer books over Wi-Fi, track daily reading streaks, and protect private books in a locked vault.',
      highlights: [
        'Google Drive & Dropbox',
        'OPDS Net Library',
        'Wi-Fi Transfer',
        'App Lock & Private Shelf',
      ],
    ),
  ];

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _finish() {
    widget.onCompleted?.call();
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  void _next() {
    if (_pageIndex < _slides.length - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    } else {
      _finish();
    }
  }

  void _previous() {
    if (_pageIndex > 0) {
      _pageController.previousPage(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isLast = _pageIndex == _slides.length - 1;

    return Scaffold(
      key: const ValueKey('app_tour_screen'),
      body: SafeArea(
        child: Column(
          children: [
            // Top bar with step counter + always-available Skip button
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 12, 4),
              child: Row(
                children: [
                  Text(
                    '${_pageIndex + 1} / ${_slides.length}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    key: const ValueKey('app_tour_skip_button'),
                    onPressed: _finish,
                    child: Text(widget.isReplay ? 'Close' : 'Skip'),
                  ),
                ],
              ),
            ),

            // Swipeable feature slides
            Expanded(
              child: PageView.builder(
                key: const ValueKey('app_tour_pageview'),
                controller: _pageController,
                itemCount: _slides.length,
                onPageChanged: (idx) => setState(() => _pageIndex = idx),
                itemBuilder: (context, index) {
                  final slide = _slides[index];
                  return _TourSlideView(slide: slide);
                },
              ),
            ),

            // Progress dots + Back / Next / Start Reading controls
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < _slides.length; i++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          width: i == _pageIndex ? 24 : 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: i == _pageIndex
                                ? scheme.primary
                                : scheme.outlineVariant.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      if (_pageIndex > 0)
                        OutlinedButton(
                          key: const ValueKey('app_tour_back_button'),
                          onPressed: _previous,
                          child: const Text('Back'),
                        )
                      else
                        const SizedBox(width: 72),
                      const Spacer(),
                      FilledButton.icon(
                        key: const ValueKey('app_tour_next_button'),
                        onPressed: _next,
                        icon: Icon(
                          isLast
                              ? Icons.check_rounded
                              : Icons.arrow_forward_rounded,
                          size: 18,
                        ),
                        label: Text(
                          isLast
                              ? (widget.isReplay ? 'Done' : 'Start Reading')
                              : 'Next',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TourSlide {
  const _TourSlide({
    required this.icon,
    required this.eyebrow,
    required this.title,
    required this.description,
    required this.highlights,
    this.useBrandLogo = false,
  });

  final IconData icon;
  final String eyebrow;
  final String title;
  final String description;
  final List<String> highlights;
  final bool useBrandLogo;
}

class _TourSlideView extends StatelessWidget {
  const _TourSlideView({required this.slide});

  final _TourSlide slide;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 16),
      child: Column(
        children: [
          const SizedBox(height: 12),
          Container(
            width: 112,
            height: 112,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  scheme.primary.withValues(alpha: 0.22),
                  scheme.secondary.withValues(alpha: 0.12),
                ],
              ),
              border: Border.all(
                color: scheme.primary.withValues(alpha: 0.30),
                width: 1.5,
              ),
            ),
            child: Center(
              child: slide.useBrandLogo
                  ? const LunarLeafLogo(size: 68, borderRadius: 18)
                  : Icon(slide.icon, size: 52, color: scheme.primary),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            slide.eyebrow,
            textAlign: TextAlign.center,
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.primary,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.1,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            slide.title,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            slide.description,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 22),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final chip in slide.highlights)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: scheme.primary.withValues(alpha: 0.24),
                    ),
                  ),
                  child: Text(
                    chip,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
