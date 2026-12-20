import 'dart:io';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// Prefixed: the deck model's `Canvas`/`TextAlign` would otherwise collide
// with the dart:ui names re-exported through material.dart.
import '../../models/canvas.dart' as deck;
import '../../state/slideshow_controller.dart';
import '../../widgets/video_background.dart';
import '../canvases/canvas_stage.dart';
import '../../services/image_cache.dart';

/// Shared presentation surface used by both [SlideshowPresentationOverlay]
/// (in-app fullscreen) and ProjectorPage (/present).
///
/// Port of the shared render body of SlideshowPresentation.tsx /
/// Projector.tsx:
///  - lyric entries: background media layer (image with slow ken-burns zoom,
///    or a YouTube thumbnail — see tradeoff note below), a title slide and
///    one slide per section with auto-fit text;
///  - deck (canvas) entries: each deck slide rendered via CanvasSlideView
///    with the slide's entry transition.
///
/// Operator↔projector sync: on web the two windows mirror `{lyricIndex,
/// slide}` over a BroadcastChannel (src/lib/presenterChannel.ts). Natively
/// both views read the same in-process SlideshowController, so the channel
/// is unnecessary — controller state IS the sync.
class PresentationStage extends StatefulWidget {
  const PresentationStage({
    super.key,
    required this.entry,
    this.slideIndex = 0,
    this.entryIndex = 0,
    this.playVideo = true,
  });

  final PresentationEntry entry;

  /// Live media playback (false for static previews such as the presenter
  /// view's NEXT thumbnail: video elements show their poster and no player
  /// is mounted).
  final bool playVideo;

  /// Slide position inside [entry] (controller.slideIndex).
  final int slideIndex;

  /// Queue position of [entry] (controller.currentIndex) — only used to
  /// derive the slide-in direction, mirroring `position = lyricIndex * 1000
  /// + currentSlide` in the web overlay.
  final int entryIndex;

  @override
  State<PresentationStage> createState() => _PresentationStageState();
}

class _PresentationStageState extends State<PresentationStage> {
  late int _lastPosition = _position(widget.entryIndex, widget.slideIndex);
  int _direction = 1; // 1 = forward (enters from right), -1 = backwards.

  static int _position(int entryIndex, int slideIndex) =>
      entryIndex * 1000 + slideIndex;

  @override
  void didUpdateWidget(PresentationStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final count = presentationSlideCount(widget.entry);
    final slide = _clampInt(widget.slideIndex, 0, count - 1);
    final pos = _position(widget.entryIndex, slide);
    if (pos != _lastPosition) {
      _direction = pos > _lastPosition ? 1 : -1;
      _lastPosition = pos;
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final count = presentationSlideCount(entry);
    final slide = _clampInt(widget.slideIndex, 0, count - 1);
    final position = _position(widget.entryIndex, slide);

    // Warm the disk cache for the next slide's still images so advancing
    // shows them immediately instead of downloading mid-slide.
    if (slide + 1 < count) {
      AppImageCache.prefetch(_stillImageUrls(entry, slide + 1));
    }

    // Background media only applies to lyric entries; deck slides paint
    // their own backgrounds inside CanvasSlideView.
    final bgUrl = entry.isDeck ? null : _lyricBackgroundUrl(entry);
    final hasMedia = bgUrl != null;

    return Stack(
      fit: StackFit.expand,
      children: [
        if (bgUrl != null)
          ..._backgroundLayers(bgUrl)
        // No-media slides get a dedicated dark stage so the pure-white
        // lyric text reads identically in light and dark app themes
        // (and matches the audience window's black backdrop).
        else
          const ColoredBox(color: Colors.black),
        // Content with the web's directional slide-in entrance
        // (home-slide-in-right/left, 0.45s). Keyed by position so each
        // slide change remounts and replays the entrance animation; the
        // background layer above stays mounted so media never restarts.
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.all(16), // web: p-4 (sm:p-8)
            child: TweenAnimationBuilder<double>(
              key: ValueKey<int>(position),
              tween: Tween<double>(begin: 0, end: 1),
              duration: const Duration(milliseconds: 450),
              curve: const _EaseOutQuint(),
              builder: (context, t, child) {
                final clamped = clampDouble(t, 0.0, 1.0);
                return Opacity(
                  opacity: clamped,
                  child: Transform.translate(
                    offset: Offset(70 * (1 - clamped) * _direction, 0),
                    child: child,
                  ),
                );
              },
              child: _StageContent(
                entry: entry,
                slide: slide,
                hasMedia: hasMedia,
                playVideo: widget.playVideo,
              ),
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _backgroundLayers(String url) {
    final youtubeId = youtubeIdFromUrl(url);
    if (youtubeId != null) {
      return [
        // Native playback: YouTube stream extracted and played muted/looping
        // via video_player (no webview); dimmed thumbnail on failure.
        Positioned.fill(
          child: VideoBackground(
            url: url,
            fallback: _DimmedThumbnail(
              imageUrl: youtubeThumbnailUrl(youtubeId),
            ),
          ),
        ),
      ];
    }
    if (_isVideoFileUrl(url)) {
      // The web plays mp4/webm/ogg/mov backgrounds through a muted <video>;
      // native equivalent: video_player, muted + looping.
      return [Positioned.fill(child: VideoBackground(url: url))];
    }
    return [Positioned.fill(child: ClipRect(child: _KenBurnsImage(url: url)))];
  }
}

// ---------------------------------------------------------------------------
// Content: deck slides vs lyric title/section slides
// ---------------------------------------------------------------------------

class _StageContent extends StatelessWidget {
  const _StageContent({
    required this.entry,
    required this.slide,
    required this.hasMedia,
    required this.playVideo,
  });

  final PresentationEntry entry;
  final int slide;
  final bool hasMedia;
  final bool playVideo;

  @override
  Widget build(BuildContext context) {
    // Deck (canvas) payload: render deck slides directly, no title screen.
    final canvas = entry.canvas;
    if (entry.isDeck && canvas != null && canvas.slides.isNotEmpty) {
      final idx = _clampInt(slide, 0, canvas.slides.length - 1);
      final deckSlide = canvas.slides[idx];
      return _DeckSlide(
        key: ValueKey<String>('${deckSlide.id}-$idx'),
        slide: deckSlide,
        playVideo: playVideo,
      );
    }

    if (slide == 0) {
      return _TitleSlide(entry: entry, hasMedia: hasMedia);
    }

    final sections = entry.lyric.sections;
    if (slide - 1 >= sections.length) {
      // Defensive: queue shrank under us — show the title instead.
      return _TitleSlide(entry: entry, hasMedia: hasMedia);
    }
    return _SectionSlide(
      entry: entry,
      sectionIndex: slide - 1,
      hasMedia: hasMedia,
    );
  }
}

/// One deck slide rendered through the shared canvas stage. The slide's
/// entry transition (the `deck-tx-*` keyframes) is played by canvas_stage's
/// [SlideTransitionView] — the same widget the deck editors use, so the
/// presentation matches them exactly.
class _DeckSlide extends StatelessWidget {
  const _DeckSlide({super.key, required this.slide, this.playVideo = true});

  final deck.Slide slide;
  final bool playVideo;

  @override
  Widget build(BuildContext context) {
    // CanvasSlideView scales the 1920x1080 design space to *fit* the box it
    // receives (optional fitWidth/fitHeight target override — omitted here so
    // it uses the stage constraints) and sizes itself to the contained rect,
    // hence the Center for letterboxing. playToken makes the transition
    // replay explicit; the position-keyed entrance animation above already
    // remounts this subtree on every slide change.
    return SlideTransitionView(
      transition: slide.transition,
      playToken: slide.id,
      child: Center(child: CanvasSlideView(slide: slide, playVideo: playVideo)),
    );
  }
}

/// CSS `cubic-bezier(0.22, 1, 0.36, 1)` (ease-out-quint feel) approximation.
class _EaseOutQuint extends Curve {
  const _EaseOutQuint();

  @override
  double transform(double t) {
    if (t <= 0) return 0;
    if (t >= 1) return 1;
    final p = math.pow(1 - t, 5).toDouble();
    return 1 - p;
  }
}

/// Web title slide: big bold title, primary colour without media, white
/// with drop shadow over media. Font size = CSS clamp(1.5rem, 8vw, 12rem),
/// additionally shrunk when the title cannot fit.
class _TitleSlide extends StatelessWidget {
  const _TitleSlide({required this.entry, required this.hasMedia});

  final PresentationEntry entry;
  final bool hasMedia;

  @override
  Widget build(BuildContext context) {
    final title = entry.lyric.title;
    final base = TextStyle(
      fontWeight: FontWeight.w700,
      height: 1.2,
      // Slideshow lyric text is always pure white (operator request —
      // overrides the web's text-primary-when-no-media behaviour).
      color: Colors.white,
      fontFamilyFallback: const ['Lisu Makrain'],
      shadows: hasMedia ? const [_mediaShadow] : null,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxFont = clampDouble(
          constraints.maxWidth * 0.08,
          24.0,
          192.0,
        ); // 8vw clamp
        final fontSize = _fitFontSize(
          text: title,
          style: base,
          available: Size(constraints.maxWidth, constraints.maxHeight),
          maxFont: maxFont,
        );
        return FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.center,
          child: Text(
            title,
            textAlign: TextAlign.center,
            textScaler: TextScaler.noScaling,
            style: base.copyWith(fontSize: fontSize),
          ),
        );
      },
    );
  }
}

/// Web section slide: the section content (or the per-item customText
/// override, which replaces content on every section slide exactly like the
/// web) auto-fit into the stage. A small section-name heading is shown above
/// the text (the web overlay does not render section names — added per the
/// native port spec; keep subtle so it never competes with the lyrics).
class _SectionSlide extends StatelessWidget {
  const _SectionSlide({
    required this.entry,
    required this.sectionIndex,
    required this.hasMedia,
  });

  final PresentationEntry entry;
  final int sectionIndex;
  final bool hasMedia;

  @override
  Widget build(BuildContext context) {
    final section = entry.lyric.sections[sectionIndex];
    final custom = entry.customText?.trim();
    var content =
        (custom != null && custom.isNotEmpty) ? custom : section.content;
    // Bible verses / rich content store HTML on web; native has no webview,
    // so strip tags to plain text (see _stripHtml).
    if (_isHtml(content)) content = _stripHtml(content);

    final myanmarOrLisu =
        _containsMyanmar(entry.lyric.title) ||
        _containsMyanmar(content) ||
        _containsLisu(entry.lyric.title) ||
        _containsLisu(content);

    final textStyle = TextStyle(
      fontWeight: FontWeight.w900,
      height: myanmarOrLisu ? 1.6 : 1.2,
      // Pure white lyric text in every theme (operator request).
      color: Colors.white,
      fontFamilyFallback: const ['Lisu Makrain'],
      shadows: hasMedia ? const [_mediaShadow] : null,
    );

    final headingStyle = TextStyle(
      fontSize: 20,
      fontWeight: FontWeight.w600,
      letterSpacing: 1.1,
      // Section heading stays subtle but readable on the stage.
      color: Colors.white.withOpacity(0.7),
      fontFamilyFallback: const ['Lisu Makrain'],
    );

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (section.name.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              section.name.trim(),
              textScaler: TextScaler.noScaling,
              style: headingStyle,
            ),
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Port of the web auto-fit: binary-search the largest font in
              // [16, 180] that fits the stage (SlideshowPresentation.tsx).
              final fontSize = _fitFontSize(
                text: content,
                style: textStyle,
                available: Size(constraints.maxWidth, constraints.maxHeight),
                maxFont: 180,
              );
              return FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.center,
                child: Text(
                  content,
                  textAlign: TextAlign.center,
                  textScaler: TextScaler.noScaling,
                  style: textStyle.copyWith(fontSize: fontSize),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Background media
// ---------------------------------------------------------------------------

/// Slow 12s zoom (slideshow-kenburns: scale 1 → 1.06, ease-out) over a
/// cover-fit image. Like the web (whose background div is not keyed per
/// entry), the zoom state persists while the layer stays mounted.
class _KenBurnsImage extends StatefulWidget {
  const _KenBurnsImage({required this.url});

  final String url;

  @override
  State<_KenBurnsImage> createState() => _KenBurnsImageState();
}

class _KenBurnsImageState extends State<_KenBurnsImage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  )..forward();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = Curves.easeOut.transform(_controller.value);
        return Transform.scale(scale: 1 + 0.06 * t, child: child);
      },
      child: _networkOrFileImage(widget.url),
    );
  }
}

/// Dimmed (brightness 0.5, like the web's brightness-50) YouTube thumbnail
/// standing in for the embedded player.
class _DimmedThumbnail extends StatelessWidget {
  const _DimmedThumbnail({required this.imageUrl});

  final String imageUrl;

  static const List<double> _halfBrightness = <double>[
    0.5,
    0,
    0,
    0,
    0,
    0,
    0.5,
    0,
    0,
    0,
    0,
    0,
    0.5,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ];

  @override
  Widget build(BuildContext context) {
    return ColorFiltered(
      colorFilter: const ColorFilter.matrix(_halfBrightness),
      child: _networkOrFileImage(imageUrl),
    );
  }
}

Widget _networkOrFileImage(String url) {
  if (url.startsWith('http://') || url.startsWith('https://')) {
    return CachedNetworkImage(
      cacheManager: AppImageCache.instance,
      imageUrl: url,
      memCacheWidth: 2560,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      errorWidget: (_, _, _) => const ColoredBox(color: Colors.black),
    );
  }
  // Local file (picked via file_picker / stored path).
  return Image.file(
    File(url),
    fit: BoxFit.cover,
    width: double.infinity,
    height: double.infinity,
    errorBuilder: (_, _, _) => const ColoredBox(color: Colors.black),
  );
}

// ---------------------------------------------------------------------------
// Helpers (ported from SlideshowPresentation.tsx / Projector.tsx)
// ---------------------------------------------------------------------------

final RegExp _videoFileRe = RegExp(
  r'\.(mp4|webm|ogg|mov)(\?|$)',
  caseSensitive: false,
);
final RegExp _htmlTagRe = RegExp(r'<[a-zA-Z][^>]*>');

bool _isVideoFileUrl(String url) => _videoFileRe.hasMatch(url);

bool _containsMyanmar(String s) => RegExp(r'[\u1000-\u109F]').hasMatch(s);

/// Lisu script range U+A4D0–U+A4FF (same helper as the web overlay).
bool _containsLisu(String s) => RegExp(r'[\uA4D0-\uA4FF]').hasMatch(s);

bool _isHtml(String s) =>
    RegExp(r'<[a-z][\s\S]*>', caseSensitive: false).hasMatch(s);

/// Minimal HTML → plain-text fallback for rich content (bible verses).
/// Block-level closers and <br> become newlines; remaining tags are
/// stripped. TODO: real rich-text rendering if web parity is required.
String _stripHtml(String html) {
  var s = html.replaceAll(RegExp(r'<\s*br\s*/?>', caseSensitive: false), '\n');
  s = s.replaceAll(
    RegExp(r'</\s*(p|div|h[1-6]|li|tr)\s*>', caseSensitive: false),
    '\n',
  );
  s = s.replaceAll(_htmlTagRe, '');
  s = s
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'");
  return s.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}

/// Resolved lyric background URL — web: `background_url ||
/// queueItem.backgroundImage`. The controller already folds the queue row's
/// backgroundImage into entry.backgroundImage (custom data wins).
/// Remote still images shown on a slide (background + image elements, not
/// videos/YouTube) — used to warm the image cache for the next slide.
Iterable<String> _stillImageUrls(PresentationEntry entry, int slide) sync* {
  bool isStill(String? u) =>
      u != null &&
      (u.startsWith('http://') || u.startsWith('https://')) &&
      youtubeIdFromUrl(u) == null &&
      !_isVideoFileUrl(u);

  if (entry.isDeck) {
    final canvas = entry.canvas;
    if (canvas == null || canvas.slides.isEmpty) return;
    final idx = _clampInt(slide, 0, canvas.slides.length - 1);
    final s = canvas.slides[idx];
    final bg = s.background.imageUrl;
    if (isStill(bg)) yield bg!;
    for (final el in s.elements) {
      if (el is deck.CanvasImageElement && isStill(el.url)) yield el.url;
    }
  } else {
    final bg = _lyricBackgroundUrl(entry);
    if (isStill(bg)) yield bg!;
  }
}

String? _lyricBackgroundUrl(PresentationEntry entry) {
  final fromLyric = entry.lyric.backgroundUrl?.trim();
  if (fromLyric != null && fromLyric.isNotEmpty) return fromLyric;
  final fromItem = entry.backgroundImage?.trim();
  if (fromItem != null && fromItem.isNotEmpty) return fromItem;
  return null;
}

/// Binary-searched largest font size (16..maxFont) whose laid-out text fits
/// [available] WITHOUT wrapping any source line onto a second display line —
/// port of the web overlay's resizeText(), hardened so lyric lines never
/// spill onto another line in the slideshow.
double _fitFontSize({
  required String text,
  required TextStyle style,
  required Size available,
  required double maxFont,
}) {
  const minFont = 16.0;
  if (text.isEmpty) return maxFont;
  final width = available.width.isFinite ? available.width : 0.0;
  final height = available.height.isFinite ? available.height : 0.0;
  if (width <= 0 || height <= 0) return minFont;

  final sourceLines = text.split('\n').length;
  final painter = TextPainter(
    textDirection: TextDirection.ltr,
    textScaler: TextScaler.noScaling,
  );
  bool fits(double font) {
    painter
      ..text = TextSpan(text: text, style: style.copyWith(fontSize: font))
      ..layout(maxWidth: width);
    if (painter.size.height > height) return false;
    // No wrapping: the rendered line count must equal the source line count.
    return painter.computeLineMetrics().length <= sourceLines;
  }

  var lo = minFont;
  var hi = maxFont;
  var best = minFont;
  for (var i = 0; i < 12 && lo <= hi; i++) {
    final mid = ((lo + hi) / 2).floorToDouble();
    if (fits(mid)) {
      best = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  if (!fits(best)) {
    // Extreme line: even the minimum font would wrap. Shrink by the width
    // ratio of the widest line so every line still fits on one display line.
    final widest = _widestLineWidth(text, style, minFont);
    if (widest > width) {
      final scaled = (minFont * width / widest).floorToDouble();
      best = scaled < 8 ? 8 : (scaled > minFont ? minFont : scaled);
    }
  }
  painter.dispose();
  return best;
}

/// Intrinsic width of the widest single line of [text] at [font]
/// (unbounded, non-wrapping measurement).
double _widestLineWidth(String text, TextStyle style, double font) {
  final p = TextPainter(textDirection: TextDirection.ltr);
  var widest = 0.0;
  for (final line in text.split('\n')) {
    p
      ..text = TextSpan(text: line, style: style.copyWith(fontSize: font))
      ..layout(maxWidth: 1e6);
    if (p.width > widest) widest = p.width;
  }
  p.dispose();
  return widest;
}

/// `text-shadow: 0 2px 12px rgba(0,0,0,0.7)` from the web overlay.
const Shadow _mediaShadow = Shadow(
  color: Color(0xB3000000), // 0.7 alpha black
  blurRadius: 12,
  offset: Offset(0, 2),
);

/// Typed int clamp (`num.clamp` returns `num`, which is unusable for int
/// parameters without this).
int _clampInt(int value, int min, int max) =>
    value < min ? min : (value > max ? max : value);

// ---------------------------------------------------------------------------
// Keyboard
// ---------------------------------------------------------------------------

/// Shared key handling for the overlay, the projector page and the
/// presenter view — port of the window keydown listener in
/// SlideshowPresentation.tsx plus presenter-remote keys:
/// PageUp/ArrowLeft/ArrowUp = previous (slide, then entry),
/// PageDown/ArrowRight/ArrowDown = next (slide, then entry),
/// Space = next, B or . = black screen (remote blank key),
/// Escape = exit.
KeyEventResult presentationKeyEvent(
  KeyEvent event, {
  required VoidCallback onPrevious,
  required VoidCallback onNext,
  required VoidCallback onExit,
  VoidCallback? onToggleBlackScreen,
}) {
  if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
    return KeyEventResult.ignored;
  }
  final key = event.logicalKey;
  if (key == LogicalKeyboardKey.arrowLeft ||
      key == LogicalKeyboardKey.arrowUp ||
      key == LogicalKeyboardKey.pageUp) {
    onPrevious();
    return KeyEventResult.handled;
  }
  if (key == LogicalKeyboardKey.arrowRight ||
      key == LogicalKeyboardKey.arrowDown ||
      key == LogicalKeyboardKey.pageDown) {
    onNext();
    return KeyEventResult.handled;
  }
  if (key == LogicalKeyboardKey.space) {
    onNext();
    return KeyEventResult.handled;
  }
  if (key == LogicalKeyboardKey.keyB || key == LogicalKeyboardKey.period) {
    onToggleBlackScreen?.call();
    return KeyEventResult.handled;
  }
  if (key == LogicalKeyboardKey.escape) {
    onExit();
    return KeyEventResult.handled;
  }
  return KeyEventResult.ignored;
}
