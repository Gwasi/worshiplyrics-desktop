import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../services/auth_service.dart';
import '../../services/platform_services.dart';
import '../../widgets/app_page.dart';
import '../news/news_feed_page.dart';

/// Port of src/App.tsx home route: authenticated users get the NewsFeed,
/// guests get the animated Index (HomeSlides) page.
class HomeGatePage extends StatelessWidget {
  const HomeGatePage({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    return auth.isAuthenticated
        ? const NewsFeedPage()
        : const HomePage();
  }
}

class _SlideData {
  const _SlideData({
    required this.kicker,
    required this.title,
    required this.lead,
    required this.image,
    this.points = const [],
    this.actions = const [],
  });
  final String kicker;
  final String title;
  final String lead;
  final String image;
  final List<String> points;
  final List<({String label, String to, IconData icon, bool outline})> actions;
}

const _defaultSlides = <_SlideData>[
  _SlideData(
    kicker: 'Worship Lyrics & Chords',
    title: 'Lead worship with confidence.',
    lead:
        'One classic, distraction-free home for your lyrics, chord sheets, scripture and slides — ready for rehearsal or Sunday morning.',
    image: 'assets/images/home-slide-1.jpg',
    actions: [
      (label: 'Explore Chord Sheets', to: '/chords', icon: Icons.search, outline: false),
      (label: 'Browse Lyrics', to: '/lyrics', icon: Icons.mic, outline: true),
    ],
  ),
  _SlideData(
    kicker: 'Chord Sheets',
    title: 'Write it once. Play it in any key.',
    lead:
        'Bar-by-bar chord editing with instant transposition, so the band never rewrites a chart again.',
    image: 'assets/images/home-slide-2.jpg',
    points: [
      'Tap-to-add chords — no typing on mobile',
      'One-click transpose to any key',
      'Adjustable font and bar sizes',
    ],
    actions: [
      (label: 'Open Chord Library', to: '/chords', icon: Icons.search, outline: false),
    ],
  ),
  _SlideData(
    kicker: 'Lyrics',
    title: 'Every language, one library.',
    lead:
        'English, Myanmar, Lisu and more — organised, searchable and shareable with your whole team.',
    image: 'assets/images/home-slide-3.jpg',
    points: [
      'Sectioned verses & choruses',
      'Search by title, artist or key',
      'Share any song with a link',
    ],
    actions: [
      (label: 'Browse Lyrics', to: '/lyrics', icon: Icons.mic, outline: false),
    ],
  ),
  _SlideData(
    kicker: 'Presentation',
    title: 'Project it in seconds.',
    lead:
        'Queue songs, verses and decks, then present full-screen with image or looping YouTube video backgrounds.',
    image: 'assets/images/home-slide-4.jpg',
    points: [
      'Slideshow queue & reordering',
      'Video or image backgrounds',
      'Keyboard-driven live control',
    ],
    actions: [
      (label: 'Slide Decks', to: '/canvases', icon: Icons.slideshow, outline: false),
    ],
  ),
  _SlideData(
    kicker: 'Community',
    title: 'Decks and a feed that gathers everyone.',
    lead: "Build multi-slide decks and share what your church is singing.",
    image: 'assets/images/home-slide-5.jpg',
    points: [
      'Multi-slide presentations',
      'Reusable public decks',
      'News feed with video posts',
    ],
    actions: [
      (label: 'Slide Decks', to: '/canvases', icon: Icons.slideshow, outline: false),
      (label: 'News Feed', to: '/', icon: Icons.newspaper, outline: true),
    ],
  ),
];

/// Port of src/components/HomeSlides.tsx — animated home hero with
/// autoplay, counter, arrows and dots; custom_content overrides supported.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  Timer? _timer;
  int _index = 0;
  bool _playing = true;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  List<_SlideData> _slides(CustomContentService custom) {
    return [
      for (var i = 0; i < _defaultSlides.length; i++)
        () {
          final n = i + 1;
          final s = _defaultSlides[i];
          final points = custom.getContentByKey('home_slide_${n}_points');
          final parsedPoints = (points?.isActive == true &&
                  (points?.content ?? '').trim().isNotEmpty)
              ? (points!.content ?? '')
                  .split('\n')
                  .map((l) => l.trim())
                  .where((l) => l.isNotEmpty)
                  .toList()
              : s.points;
          return _SlideData(
            kicker: custom.getContentByKey('home_slide_${n}_kicker')?.content ??
                s.kicker,
            title: custom.getContentByKey('home_slide_${n}_title')?.content ??
                s.title,
            lead: custom.getContentByKey('home_slide_${n}_lead')?.content ??
                s.lead,
            image: s.image,
            points: parsedPoints,
            actions: s.actions,
          );
        }(),
    ];
  }

  void _scheduleAutoplay(List<_SlideData> slides,
      CustomContentService custom) {
    _timer?.cancel();
    final autoplaySetting = custom.getContentByKey('home_slides_autoplay');
    final autoplayEnabled = autoplaySetting == null
        ? true
        : autoplaySetting.isActive &&
            ((autoplaySetting.content ?? 'true').trim().toLowerCase() !=
                'false');
    if (!autoplayEnabled) return;
    final intervalSec =
        double.tryParse(
            custom.getContentByKey('home_slides_interval')?.content ?? '7') ??
        7;
    final intervalMs =
        (intervalSec < 2 ? 2 : intervalSec) * 1000; // Math.max(2, ...)
    _timer = Timer.periodic(Duration(milliseconds: intervalMs.toInt()), (_) {
      if (!mounted || !_playing) return;
      setState(() => _index = (_index + 1) % slides.length);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final custom = context.read<CustomContentService>();
    final slides = _slides(custom);
    _scheduleAutoplay(slides, custom);
    if (_index >= slides.length) _index = 0;
    final slide = slides[_index];

    return AppPage(
      showFooter: true,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Home stage
          Container(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                colors: [
                  theme.colorScheme.primary.withOpacity(0.10),
                  Colors.transparent,
                ],
                stops: const [0.6, 1.0],
              ),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 520),
              child: Stack(
                children: [
                  // Image side panel
                  Positioned.fill(
                    child: Row(
                      children: [
                        Expanded(
                          flex: 5,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(
                                48, 48, 24, 48),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  slide.kicker.toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 11,
                                    letterSpacing: 3.5,
                                    fontWeight: FontWeight.w700,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  slide.title,
                                  style: TextStyle(
                                    fontSize: 44,
                                    height: 1.05,
                                    fontWeight: FontWeight.w700,
                                    fontFamily: 'Georgia',
                                    letterSpacing: -0.5,
                                  ),
                                ),
                                const SizedBox(height: 24),
                                Container(
                                  width: 88,
                                  height: 3,
                                  color: theme.colorScheme.primary,
                                ),
                                const SizedBox(height: 24),
                                ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 560),
                                  child: Text(
                                    slide.lead,
                                    style: TextStyle(
                                      fontSize: 16,
                                      height: 1.6,
                                      color:
                                          theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                if (slide.points.isNotEmpty) ...[
                                  const SizedBox(height: 24),
                                  for (final p in slide.points)
                                    Padding(
                                      padding:
                                          const EdgeInsets.only(bottom: 10),
                                      child: Row(
                                        children: [
                                          Transform.rotate(
                                            angle: 0.785,
                                            child: Container(
                                              width: 7,
                                              height: 7,
                                              color:
                                                  theme.colorScheme.tertiary,
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Flexible(
                                            child: Text(p,
                                                style: const TextStyle(
                                                    fontSize: 14)),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                                const SizedBox(height: 32),
                                Wrap(
                                  spacing: 12,
                                  children: [
                                    for (final action in slide.actions)
                                      action.outline
                                          ? OutlinedButton.icon(
                                              onPressed: () =>
                                                  context.go(action.to),
                                              icon: Icon(action.icon,
                                                  size: 16),
                                              label: Text(action.label),
                                            )
                                          : FilledButton.icon(
                                              onPressed: () =>
                                                  context.go(action.to),
                                              icon: Icon(action.icon,
                                                  size: 16),
                                              label: Text(action.label),
                                            ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 4,
                          child: Padding(
                            padding: const EdgeInsets.all(48),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.asset(
                                slide.image,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => Container(
                                  color:
                                      theme.colorScheme.onSurface.withOpacity(
                                          0.05),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Counter
                  Positioned(
                    top: 24,
                    right: 48,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text('${_index + 1}',
                            style: const TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w700,
                                fontFamily: 'Georgia')),
                        Text('/ ${slides.length}',
                            style: TextStyle(
                                fontSize: 13,
                                color: theme.colorScheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  // Dots
                  Positioned(
                    bottom: 28,
                    left: 48,
                    child: Row(
                      children: [
                        for (var i = 0; i < slides.length; i++)
                          GestureDetector(
                            onTap: () => setState(() => _index = i),
                            child: Container(
                              width: 8,
                              height: 8,
                              margin: const EdgeInsets.only(right: 9),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: i == _index
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.outline,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  // Arrows
                  Positioned(
                    bottom: 20,
                    right: 48,
                    child: Row(
                      children: [
                        _HomeArrow(
                          icon: Icons.chevron_left,
                          onTap: () => setState(() => _index =
                              (_index - 1 + slides.length) % slides.length),
                        ),
                        const SizedBox(width: 8),
                        _HomeArrow(
                          icon: Icons.chevron_right,
                          onTap: () =>
                              setState(() => _index = (_index + 1) % slides.length),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HomeArrow extends StatelessWidget {
  const _HomeArrow({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          border: Border.all(color: theme.colorScheme.outline),
          color: theme.colorScheme.surface.withOpacity(0.7),
        ),
        child: Icon(icon, size: 20),
      ),
    );
  }
}
