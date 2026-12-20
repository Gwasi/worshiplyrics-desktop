import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'dart:io';

import 'package:url_launcher/url_launcher.dart';

import '../../models/canvas.dart' as cm show TextAlign;
import '../../models/canvas.dart' hide Canvas, TextAlign;
import '../../services/pending_uploads.dart';
import '../../widgets/video_background.dart';
import '../../widgets/youtube_video_surface.dart';
import 'canvas_fonts.dart';
import 'svg_path.dart';
import '../../services/image_cache.dart';

/// Slide/stage rendering for the canvas system — port of
/// src/components/SlideRenderer.tsx (+ CanvasImage, ArrowShape, the
/// `fx-*` element effects and `deck-tx-*` slide transitions from index.css).
///
/// Public API (other features code against this):
///  - [CanvasSlideView] — renders one [Slide] scaled to fit its parent at
///    16:9 (the canvas is 1920×1080), with background, all element types and
///    looping element effects.
///  - [SlideTransitionView] — plays a slide's entry transition (fade /
///    slide-* / zoom / flip, 0.5s — 0.6s for flip) when it becomes visible.
///
/// YouTube note: videos cannot be embedded natively (no webview in the
/// target app), so youtube elements and youtube backgrounds render the
/// hqdefault thumbnail with a play badge; tapping a video element opens the
/// URL in the browser.

// ---------------------------------------------------------------------------
// YouTube helpers
// ---------------------------------------------------------------------------

final RegExp _ytRegex = RegExp(
  r'(?:youtube\.com/(?:watch\?v=|embed/|shorts/)|youtu\.be/)([A-Za-z0-9_-]{11})',
);

/// Extracts the 11-char video id from a YouTube URL, or null when invalid
/// (same regex as the web's ytIdFrom).
String? youtubeIdFromUrl(String? url) {
  if (url == null) return null;
  return _ytRegex.firstMatch(url)?.group(1);
}

/// Thumbnail used wherever a video would be embedded (no native player).
String youtubeThumbnailUrl(String videoId) =>
    'https://img.youtube.com/vi/$videoId/hqdefault.jpg';

Future<void> openYoutubeUrl(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return;
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    // No browser available — ignore (the thumbnail still shows).
  }
}

// ---------------------------------------------------------------------------
// CanvasSlideView — the required public slide renderer
// ---------------------------------------------------------------------------

/// Renders one [Slide] (1920×1080 design space) scaled to fit its parent at
/// 16:9. [fitWidth]/[fitHeight] optionally constrain the target box; without
/// them the incoming constraints are used.
class CanvasSlideView extends StatelessWidget {
  const CanvasSlideView({
    super.key,
    required this.slide,
    this.fitWidth,
    this.fitHeight,
    this.playVideo = false,
  });

  final Slide slide;
  final double? fitWidth;
  final double? fitHeight;

  /// True in presentation contexts: play YouTube/video-file slide
  /// backgrounds natively instead of showing a static thumbnail.
  final bool playVideo;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final boundedW =
          constraints.hasBoundedWidth ? constraints.maxWidth : double.infinity;
      final boundedH = constraints.hasBoundedHeight
          ? constraints.maxHeight
          : double.infinity;
      final targetW = fitWidth ??
          (boundedW.isFinite ? boundedW : canvasWidth.toDouble());
      final targetH = fitHeight ??
          (boundedH.isFinite ? boundedH : canvasHeight.toDouble());
      final scale = math.max(
        0.0,
        math.min(
          targetW / canvasWidth.toDouble(),
          targetH / canvasHeight.toDouble(),
        ),
      );
      if (scale <= 0) return const SizedBox.shrink();
      return SizedBox(
        width: canvasWidth.toDouble() * scale,
        height: canvasHeight.toDouble() * scale,
        // FittedBox lays the 1920×1080 child out UNBOUNDED and scales the
        // paint to fill — the CSS `transform: scale()` equivalent (a plain
        // Transform.scale would re-clamp the child to the scaled box).
        child: FittedBox(
          fit: BoxFit.fill,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(
            width: canvasWidth.toDouble(),
            height: canvasHeight.toDouble(),
            child: _SlideContent(slide: slide, playVideo: playVideo),
          ),
        ),
      );
    });
  }
}

/// The unscaled 1920×1080 slide: background + all elements (with effects).
class _SlideContent extends StatelessWidget {
  const _SlideContent({required this.slide, this.playVideo = false});
  final Slide slide;
  final bool playVideo;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        SlideBackgroundView(background: slide.background, playVideo: playVideo),
        for (final el in slide.elements)
          Positioned(
            left: el.x,
            top: el.y,
            width: el.width,
            height: el.height,
            // Effects wrap the rotation (CSS applies the individual
            // translate/scale/rotate animation properties around the
            // element's own rotate transform).
            child: ElementEffectWrapper(
              effect: el.effect,
              effectSpeed: el.effectSpeed,
              child: Transform.rotate(
                angle: (el.rotation ?? 0) * math.pi / 180,
                child: CanvasElementView(
                    element: el, youtubePlayable: playVideo),
              ),
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Backgrounds
// ---------------------------------------------------------------------------

/// Slide background: color, image (cover) and/or YouTube thumbnail fallback.
class SlideBackgroundView extends StatelessWidget {
  const SlideBackgroundView({
    super.key,
    required this.background,
    this.youtubeLabel = false,
    this.playVideo = false,
  });

  /// Play video backgrounds natively (slideshow) instead of thumbnail.
  final bool playVideo;

  final CanvasBackground background;

  /// Editor stage shows a "YouTube background" notice instead of pretending
  /// the video plays (web parity: the editor labels it, the slideshow shows
  /// it).
  final bool youtubeLabel;

  @override
  Widget build(BuildContext context) {
    final color = parseCanvasColor(background.color) ?? Colors.black;
    final image = background.imageUrl;
    final ytId = youtubeIdFromUrl(background.youtubeUrl);
    Widget? media;
    final imageIsVideo = image != null &&
        RegExp(r'\.(mp4|webm|mov|m4v)(\?.*)?$', caseSensitive: false)
            .hasMatch(image);
    if (image != null && image.isNotEmpty && playVideo && imageIsVideo) {
      media = VideoBackground(url: image);
    } else if (image != null && image.isNotEmpty) {
      media = CachedNetworkImage(
        cacheManager: AppImageCache.instance,
        imageUrl: image,
        // Full-slide background: decode at display resolution instead of the
        // original upload's pixel size.
        memCacheWidth: 2560,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        errorWidget: (_, _, _) => const SizedBox.shrink(),
      );
    } else if (ytId != null && playVideo) {
      // Native playback: extract the YouTube stream, muted + looping.
      media = VideoBackground(
        url: background.youtubeUrl ?? '',
        fallback: CachedNetworkImage(
                    cacheManager: AppImageCache.instance,
                    imageUrl: youtubeThumbnailUrl(ytId),
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
          errorWidget: (_, _, _) => const SizedBox.shrink(),
        ),
      );
    } else if (ytId != null) {
      // YouTube background: thumbnail fallback (no native webview embed).
      media = CachedNetworkImage(
                cacheManager: AppImageCache.instance,
                imageUrl: youtubeThumbnailUrl(ytId),
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        errorWidget: (_, _, _) => const SizedBox.shrink(),
      );
    }
    if (media == null && !youtubeLabel) return ColoredBox(color: color);
    return ColoredBox(
      color: color,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (media != null) media,
          if (youtubeLabel && ytId != null)
            const ColoredBox(
              color: Color(0x66000000),
              child: Center(
                child: Text(
                  '▶ YouTube background (visible in slideshow)',
                  style: TextStyle(color: Colors.white70, fontSize: 40),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Element rendering
// ---------------------------------------------------------------------------

/// Renders the visuals of a single [CanvasElement] (no gestures, no
/// selection chrome) — shared by [CanvasSlideView], the editor stage,
/// thumbnails and the deck player.
///
/// [youtubeInteractive] enables tap-to-open-browser on youtube elements;
/// the editor disables it so taps select the element instead.
class CanvasElementView extends StatelessWidget {
  const CanvasElementView({
    super.key,
    required this.element,
    this.youtubeInteractive = true,
    this.youtubePlayable = false,
  });

  final CanvasElement element;
  final bool youtubeInteractive;

  /// Play YouTube elements natively (with controls) instead of showing the
  /// poster thumbnail. True in the editor, slideshow and deck player; false
  /// in thumbnails and navigator previews so they stay cheap.
  final bool youtubePlayable;

  @override
  Widget build(BuildContext context) {
    final el = element;
    if (el is CanvasTextElement) return _TextElementView(el: el);
    if (el is CanvasImageElement) return _ImageElementView(el: el);
    if (el is CanvasYoutubeElement) {
      return _YoutubeElementView(
        el: el,
        interactive: youtubeInteractive,
        playable: youtubePlayable,
      );
    }
    if (el is CanvasShapeElement) {
      final isConnector =
          el.shape == ShapeKind.line || el.shape == ShapeKind.arrow;
      return Opacity(
        opacity: el.opacity.clamp(0.0, 1.0),
        child: CustomPaint(
          painter: isConnector
              ? ArrowShapePainter(el)
              : CanvasShapePainter(el),
          size: Size.infinite,
        ),
      );
    }
    if (el is CanvasPathElement) {
      return Opacity(
        opacity: el.opacity.clamp(0.0, 1.0),
        child: CustomPaint(painter: CanvasPathPainter(el), size: Size.infinite),
      );
    }
    return const SizedBox.shrink();
  }
}

/// Text element — honors fontSize, color, fontWeight, align, lineHeight
/// (default 1.15) and the CSS font-family stack via [canvasTextStyle]
/// (Lisu Fraser glyphs fall through to the bundled 'Lisu Makrain' family).
class _TextElementView extends StatelessWidget {
  const _TextElementView({required this.el});
  final CanvasTextElement el;

  @override
  Widget build(BuildContext context) {
    final alignment = switch (el.align) {
      cm.TextAlign.center => Alignment.center,
      cm.TextAlign.right => Alignment.centerRight,
      cm.TextAlign.left => Alignment.centerLeft,
    };
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Align(
        alignment: alignment,
        child: Text(
          el.text,
          textAlign: canvasTextAlignToUi(el.align),
          softWrap: true,
          overflow: TextOverflow.clip,
          style: canvasTextStyle(
            el.fontFamily,
            fontSize: el.fontSize,
            color: parseCanvasColor(el.color) ?? Colors.white,
            fontWeight: el.fontWeight,
          ),
        ),
      ),
    );
  }
}

/// Image element — port of src/components/CanvasImage.tsx: non-destructive
/// filters (ColorFiltered matrices + ImageFiltered blur, CSS order) and the
/// crop rectangle (fractions of the source image) rendered via ClipRect +
/// Positioned overflow, exactly like the web's percentage positioning.
class _ImageElementView extends StatelessWidget {
  const _ImageElementView({required this.el});
  final CanvasImageElement el;

  @override
  Widget build(BuildContext context) {
    final crop = el.crop;
    final hasCrop = crop != null &&
        !(crop['x'] == 0 && crop['y'] == 0 && (crop['w'] ?? 1) == 1 &&
            (crop['h'] ?? 1) == 1);

    Widget image = PendingUploadsService.isLocalImage(el.url)
        ? // Parked offline upload: render from disk until the reconnect
          // job swaps the path for the public URL.
          Image.file(
            File(el.url),
            fit: hasCrop ? BoxFit.fill : BoxFit.contain,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => const ColoredBox(
              color: Color(0x33FFFFFF),
              child: Center(
                child: Icon(Icons.image_outlined, color: Colors.white54),
              ),
            ),
          )
        : LayoutBuilder(builder: (context, constraints) {
            // Decode at ~2x the element's design width (never the original
            // upload's full size — uploads can be tens of MB), so huge
            // photos paint fast and don't blow up memory. A cropped image is
            // laid out larger than its box by 1/crop, so decode for that.
            final cropW = math.max(0.05, crop?['w'] ?? 1);
            final boxW =
                constraints.hasBoundedWidth ? constraints.maxWidth : 960.0;
            final decodeW = (boxW * 2 / cropW).round().clamp(64, 3840);
            return CachedNetworkImage(
              cacheManager: AppImageCache.instance,
              imageUrl: el.url,
              memCacheWidth: decodeW,
              fit: hasCrop ? BoxFit.fill : BoxFit.contain,
              filterQuality: FilterQuality.medium,
              errorWidget: (_, _, _) => const ColoredBox(
                color: Color(0x33FFFFFF),
                child: Center(
                  child: Icon(Icons.image_outlined, color: Colors.white54),
                ),
              ),
            );
          });
    image = applyImageFilters(image, el.filters);

    if (!hasCrop) return SizedBox.expand(child: image);

    final w = math.max(0.01, crop!['w'] ?? 1);
    final h = math.max(0.01, crop['h'] ?? 1);
    final x = crop['x'] ?? 0;
    final y = crop['y'] ?? 0;
    return LayoutBuilder(builder: (context, constraints) {
      final bw = constraints.maxWidth;
      final bh = constraints.maxHeight;
      // Image laid out at (box / crop) size, shifted so the crop region
      // fills the box (web: width 100/w %, left -x/w %).
      final iw = bw / w;
      final ih = bh / h;
      return ClipRect(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: -(x / w) * iw,
              top: -(y / h) * ih,
              width: iw,
              height: ih,
              child: image,
            ),
          ],
        ),
      );
    });
  }
}

/// Wraps [child] in the CSS filter chain for [filters] (brightness →
/// contrast → saturate → grayscale → sepia → invert → blur; blur last =
/// outermost widget). No-op when everything is default.
Widget applyImageFilters(Widget child, ImageFilters? filters) {
  final f = filters;
  if (f == null || f.isDefault) return child;

  double m(double v, double lo, double hi) => (v.clamp(lo, hi)).toDouble();

  Widget result = child;

  // blur (outermost — applied last)
  final blur = f.blur ?? 0.0;
  if (blur > 0) {
    result = ImageFiltered(
      imageFilter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
      child: result,
    );
  }
  // invert
  final invert = f.invert ?? 0;
  if (invert > 0) {
    final p = m(invert, 0, 100) / 100;
    final s = 1 - 2 * p;
    result = ColorFiltered(
      colorFilter: ColorFilter.matrix(<double>[
        s, 0, 0, 0, p,
        0, s, 0, 0, p,
        0, 0, s, 0, p,
        0, 0, 0, 1, 0,
      ]),
      child: result,
    );
  }
  // sepia
  final sepia = f.sepia ?? 0;
  if (sepia > 0) {
    final p = m(sepia, 0, 100) / 100;
    result = ColorFiltered(
      colorFilter: ColorFilter.matrix(_lerpMatrix(
        [
          1, 0, 0, 0, 0,
          0, 1, 0, 0, 0,
          0, 0, 1, 0, 0,
          0, 0, 0, 1, 0,
        ],
        [
          0.393, 0.769, 0.189, 0, 0,
          0.349, 0.686, 0.168, 0, 0,
          0.272, 0.534, 0.131, 0, 0,
          0, 0, 0, 1, 0,
        ],
        p,
      )),
      child: result,
    );
  }
  // grayscale
  final grayscale = f.grayscale ?? 0;
  if (grayscale > 0) {
    final p = m(grayscale, 0, 100) / 100;
    result = ColorFiltered(
      colorFilter: ColorFilter.matrix(_lerpMatrix(
        [
          1, 0, 0, 0, 0,
          0, 1, 0, 0, 0,
          0, 0, 1, 0, 0,
          0, 0, 0, 1, 0,
        ],
        [
          0.2126, 0.7152, 0.0722, 0, 0,
          0.2126, 0.7152, 0.0722, 0, 0,
          0.2126, 0.7152, 0.0722, 0, 0,
          0, 0, 0, 1, 0,
        ],
        p,
      )),
      child: result,
    );
  }
  // saturate
  final saturate = f.saturate;
  if (saturate != null && saturate != 100) {
    final p = m(saturate, 0, 200) / 100;
    result = ColorFiltered(
      colorFilter: ColorFilter.matrix(<double>[
        0.213 + 0.787 * p, 0.715 - 0.715 * p, 0.072 - 0.072 * p, 0, 0,
        0.213 - 0.213 * p, 0.715 + 0.285 * p, 0.072 - 0.072 * p, 0, 0,
        0.213 - 0.213 * p, 0.715 - 0.715 * p, 0.072 + 0.928 * p, 0, 0,
        0, 0, 0, 1, 0,
      ]),
      child: result,
    );
  }
  // contrast
  final contrast = f.contrast;
  if (contrast != null && contrast != 100) {
    final s = m(contrast, 0, 200) / 100;
    final o = 0.5 * (1 - s);
    result = ColorFiltered(
      colorFilter: ColorFilter.matrix(<double>[
        s, 0, 0, 0, o,
        0, s, 0, 0, o,
        0, 0, s, 0, o,
        0, 0, 0, 1, 0,
      ]),
      child: result,
    );
  }
  // brightness (innermost — applied first)
  final brightness = f.brightness;
  if (brightness != null && brightness != 100) {
    final s = m(brightness, 0, 200) / 100;
    result = ColorFiltered(
      colorFilter: ColorFilter.matrix(<double>[
        s, 0, 0, 0, 0,
        0, s, 0, 0, 0,
        0, 0, s, 0, 0,
        0, 0, 0, 1, 0,
      ]),
      child: result,
    );
  }
  return result;
}

List<double> _lerpMatrix(List<double> a, List<double> b, double t) => [
      for (var i = 0; i < a.length; i++) a[i] * (1 - t) + b[i] * t,
    ];

/// YouTube element — thumbnail + play badge (no native embed; tap opens the
/// browser), matching the web's static placeholder rendering.
class _YoutubeElementView extends StatelessWidget {
  const _YoutubeElementView({
    required this.el,
    this.interactive = true,
    this.playable = false,
  });
  final CanvasYoutubeElement el;
  final bool interactive;
  final bool playable;

  @override
  Widget build(BuildContext context) {
    final id = youtubeIdFromUrl(el.url);
    // Presentation/editing: the element is a real, controllable video.
    if (playable && id != null) {
      return YouTubeVideoSurface(
        videoId: id,
        thumbnailUrl: youtubeThumbnailUrl(id),
        tapToToggle: interactive,
      );
    }
    return GestureDetector(
      // YouTube cannot be embedded natively (no webview): show the
      // thumbnail and open the video in the browser on tap.
      onTap: interactive ? () => openYoutubeUrl(el.url) : null,
      child: ColoredBox(
        color: Colors.black,
        child: id == null
            ? const Center(
                child: Text(
                  '▶ YouTube',
                  style: TextStyle(color: Colors.white70, fontSize: 24),
                ),
              )
            : Stack(
                fit: StackFit.expand,
                alignment: Alignment.center,
                children: [
                  CachedNetworkImage(
                                        cacheManager: AppImageCache.instance,
                                        imageUrl: youtubeThumbnailUrl(id),
                    fit: BoxFit.cover,
                    filterQuality: FilterQuality.medium,
                    errorWidget: (_, _, _) => const SizedBox.shrink(),
                  ),
                  const Text(
                    '▶',
                    style: TextStyle(
                      fontSize: 48,
                      color: Colors.white,
                      shadows: [
                        Shadow(
                          color: Color(0xCC000000),
                          blurRadius: 8,
                          offset: Offset(0, 2),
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

// ---------------------------------------------------------------------------
// Shape painters
// ---------------------------------------------------------------------------

/// rectangle / rounded-rectangle / circle — port of the web's CSS
/// background+border rendering (border inset so the stroke stays inside the
/// element box like CSS borders do).
class CanvasShapePainter extends CustomPainter {
  CanvasShapePainter(this.el);
  final CanvasShapeElement el;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final sw = el.strokeWidth;
    final fill = parseCanvasColor(el.fill);
    final stroke = parseCanvasColor(el.stroke);
    final inset = sw > 0 ? sw / 2 : 0.0;
    final rect = Rect.fromLTRB(inset, inset, w - inset, h - inset);

    if (fill != null && fill.a > 0) {
      final paint = Paint()..color = fill..style = PaintingStyle.fill;
      switch (el.shape) {
        case ShapeKind.rectangle:
          canvas.drawRect(rect, paint);
        case ShapeKind.roundedRectangle:
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              rect,
              Radius.circular(el.radius ?? 24),
            ),
            paint,
          );
        case ShapeKind.circle:
          canvas.drawOval(rect, paint);
        case ShapeKind.line:
        case ShapeKind.arrow:
          break; // handled by ArrowShapePainter
      }
    }
    if (sw > 0 && stroke != null && stroke.a > 0) {
      final paint = Paint()
        ..color = stroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = sw;
      switch (el.shape) {
        case ShapeKind.rectangle:
          canvas.drawRect(rect, paint);
        case ShapeKind.roundedRectangle:
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              rect,
              Radius.circular(el.radius ?? 24),
            ),
            paint,
          );
        case ShapeKind.circle:
          canvas.drawOval(rect, paint);
        case ShapeKind.line:
        case ShapeKind.arrow:
          break;
      }
    }
  }

  @override
  bool shouldRepaint(CanvasShapePainter old) =>
      old.el.fill != el.fill ||
      old.el.stroke != el.stroke ||
      old.el.strokeWidth != el.strokeWidth ||
      old.el.shape != el.shape ||
      old.el.radius != el.radius ||
      old.el.width != el.width ||
      old.el.height != el.height;
}

/// Bendable connector (line/arrow) — port of src/components/shapes/ArrowShape.tsx:
/// quadratic curve from left-center to right-center, `curve` (-100..100) is
/// the bend as a percentage of half the width, optional rotated arrow head,
/// whole connector rotated by `arrowAngle` around the center.
class ArrowShapePainter extends CustomPainter {
  ArrowShapePainter(this.el);
  final CanvasShapeElement el;

  @override
  void paint(Canvas canvas, Size size) {
    final w = math.max(size.width, 1.0);
    final h = math.max(size.height, 1.0);
    final sw = math.max(el.strokeWidth == 0 ? 8.0 : el.strokeWidth, 1.0);
    final withHead = el.shape != ShapeKind.line;
    final head = withHead ? math.max(sw * 3, 16.0) : 0.0;
    final cy = h / 2;
    final bend = ((el.curve ?? 0) / 100) * (w / 2);
    final ctrlX = w / 2;
    final ctrlY = cy - bend;

    // Tangent at the end point of the quadratic curve (P2 - P1).
    final tx = w - ctrlX;
    final ty = cy - ctrlY;
    final lenRaw = math.sqrt(tx * tx + ty * ty);
    final len = lenRaw == 0 ? 1.0 : lenRaw;
    final ux = tx / len;
    final uy = ty / len;

    // Pull the curve end back so the stroke does not poke through the head.
    final ex = w - ux * head * 0.9;
    final ey = cy - uy * head * 0.9;
    final headAngle = math.atan2(uy, ux);

    final strokeColor = parseCanvasColor(el.stroke) ?? Colors.white;

    canvas.save();
    // g transform: rotate(arrowAngle, w/2, cy)
    final angle = (el.arrowAngle ?? 0) * math.pi / 180;
    if (angle != 0) {
      canvas.translate(w / 2, cy);
      canvas.rotate(angle);
      canvas.translate(-w / 2, -cy);
    }

    final path = Path()
      ..moveTo(0, cy)
      ..quadraticBezierTo(
        ctrlX,
        ctrlY,
        withHead ? ex : w,
        withHead ? ey : cy,
      );
    canvas.drawPath(
      path,
      Paint()
        ..color = strokeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = sw
        ..strokeCap = StrokeCap.round,
    );

    if (withHead) {
      final headPath = Path()
        ..moveTo(0, 0)
        ..lineTo(-head, -head * 0.6)
        ..lineTo(-head, head * 0.6)
        ..close();
      canvas.save();
      canvas.translate(w, cy);
      canvas.rotate(headAngle);
      canvas.drawPath(
        headPath,
        Paint()
          ..color = strokeColor
          ..style = PaintingStyle.fill,
      );
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(ArrowShapePainter old) =>
      old.el.stroke != el.stroke ||
      old.el.strokeWidth != el.strokeWidth ||
      old.el.shape != el.shape ||
      old.el.curve != el.curve ||
      old.el.arrowAngle != el.arrowAngle ||
      old.el.width != el.width ||
      old.el.height != el.height;
}

/// `path` element — SVG path data (local 0..width × 0..height) parsed by the
/// minimal parser in svg_path.dart, even-odd fill like the web's
/// `fillRule="evenodd"`.
class CanvasPathPainter extends CustomPainter {
  CanvasPathPainter(this.el) : _path = parseSvgPath(el.d);
  final CanvasPathElement el;
  final Path _path;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = parseCanvasColor(el.fill);
    final stroke = parseCanvasColor(el.stroke);
    if (fill != null && fill.a > 0) {
      canvas.drawPath(_path, Paint()..color = fill..style = PaintingStyle.fill);
    }
    if (el.strokeWidth > 0 && stroke != null && stroke.a > 0) {
      canvas.drawPath(
        _path,
        Paint()
          ..color = stroke
          ..style = PaintingStyle.stroke
          ..strokeWidth = el.strokeWidth,
      );
    }
  }

  @override
  bool shouldRepaint(CanvasPathPainter old) =>
      old.el.d != el.d ||
      old.el.fill != el.fill ||
      old.el.stroke != el.stroke ||
      old.el.strokeWidth != el.strokeWidth;
}

// ---------------------------------------------------------------------------
// Element effects (fx-* CSS keyframes → Flutter animations)
// ---------------------------------------------------------------------------

/// Looping element effect — port of the `fx-*` CSS animations from index.css:
///  - heartbeat: scale 1 → 1.12 pulse (1.2s × mult)
///  - spin: continuous 360° rotation (8s × mult, linear)
///  - sway: translateX ±40px (2.4s × mult, ease-in-out)
///  - bounce: translateY 0 → -50px (1s × mult)
///  - blink: opacity 1 → 0.1 → 1 (1.4s × mult, ease-in-out)
/// Multipliers come from [effectSpeedMultiplier] (normal 1, slow 1.8,
/// very-slow 3.2, fast 0.55).
class ElementEffectWrapper extends StatefulWidget {
  const ElementEffectWrapper({
    super.key,
    required this.effect,
    this.effectSpeed,
    required this.child,
  });

  final String? effect;
  final String? effectSpeed;
  final Widget child;

  @override
  State<ElementEffectWrapper> createState() => _ElementEffectWrapperState();
}

class _ElementEffectWrapperState extends State<ElementEffectWrapper>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  static const _durations = {
    'heartbeat': 1.2,
    'spin': 8.0,
    'sway': 2.4,
    'bounce': 1.0,
    'blink': 1.4,
  };

  @override
  void initState() {
    super.initState();
    _setup();
  }

  @override
  void didUpdateWidget(ElementEffectWrapper old) {
    super.didUpdateWidget(old);
    if (old.effect != widget.effect || old.effectSpeed != widget.effectSpeed) {
      _controller?.dispose();
      _controller = null;
      _setup();
    }
  }

  void _setup() {
    final effect = widget.effect;
    if (effect == null || !_durations.containsKey(effect)) return;
    final mult = effectSpeedMultiplier(widget.effectSpeed);
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: (_durations[effect]! * mult * 1000).round()),
    )..repeat();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final effect = widget.effect;
    if (controller == null || effect == null) return widget.child;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, child) {
        Widget out = child ?? widget.child;
        switch (effect) {
          case 'heartbeat':
            out = Transform.scale(scale: _heartbeat(controller.value), child: out);
          case 'spin':
            out = Transform.rotate(
                angle: controller.value * 2 * math.pi, child: out);
          case 'sway':
            out = Transform.translate(
                offset: Offset(_sway(controller.value), 0), child: out);
          case 'bounce':
            out = Transform.translate(
                offset: Offset(0, _bounce(controller.value)), child: out);
          case 'blink':
            out = Opacity(opacity: _blink(controller.value), child: out);
        }
        return out;
      },
      child: widget.child,
    );
  }

  /// fx-heartbeat keyframes: 0%,40%,100% → 1; 10%,30% → 1.12; 20% → 1.02.
  static double _heartbeat(double t) {
    const stops = [
      (0.0, 1.0),
      (0.1, 1.12),
      (0.2, 1.02),
      (0.3, 1.12),
      (0.4, 1.0),
      (1.0, 1.0),
    ];
    return _keyframe(t, stops);
  }

  /// fx-sway: -40px → 40px → -40px (ease-in-out each half).
  static double _sway(double t) {
    if (t < 0.5) {
      return -40 + 80 * Curves.easeInOut.transform(t * 2);
    }
    return 40 - 80 * Curves.easeInOut.transform((t - 0.5) * 2);
  }

  /// fx-bounce: 0 → -50px (ease-in up) → 0 (ease-out down).
  static double _bounce(double t) {
    if (t < 0.5) {
      return -50 * Curves.easeIn.transform(t * 2);
    }
    return -50 * (1 - Curves.easeOut.transform((t - 0.5) * 2));
  }

  /// fx-blink: opacity 1 → 0.1 → 1 (ease-in-out).
  static double _blink(double t) {
    if (t < 0.5) {
      return 1 - 0.9 * Curves.easeInOut.transform(t * 2);
    }
    return 0.1 + 0.9 * Curves.easeInOut.transform((t - 0.5) * 2);
  }

  static double _keyframe(double t, List<(double, double)> stops) {
    for (var i = 0; i < stops.length - 1; i++) {
      final (t0, v0) = stops[i];
      final (t1, v1) = stops[i + 1];
      if (t >= t0 && t <= t1) {
        final f = t1 == t0 ? 0.0 : (t - t0) / (t1 - t0);
        return v0 + (v1 - v0) * f;
      }
    }
    return stops.last.$2;
  }
}

// ---------------------------------------------------------------------------
// Slide transitions (deck-tx-* CSS animations)
// ---------------------------------------------------------------------------

/// Plays a slide's entry transition when the slide becomes visible — port of
/// the `deck-tx-*` CSS animations (0.5s; flip 0.6s; curve
/// cubic-bezier(0.22, 1, 0.36, 1) ≈ [easeOutExpo]-like deceleration).
///
/// Pass a [playToken] (e.g. the slide id or index) so the transition replays
/// whenever the visible slide changes; without one it plays on first build
/// and when [transition] changes.
class SlideTransitionView extends StatefulWidget {
  const SlideTransitionView({
    super.key,
    required this.transition,
    required this.child,
    this.playToken,
  });

  final String? transition;
  final Widget child;
  final Object? playToken;

  @override
  State<SlideTransitionView> createState() => _SlideTransitionViewState();
}

class _SlideTransitionViewState extends State<SlideTransitionView>
    with SingleTickerProviderStateMixin {
  static const _curve = Cubic(0.22, 1, 0.36, 1);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );

  bool get _playable =>
      widget.transition != null &&
      widget.transition != 'none' &&
      _durations.containsKey(widget.transition);

  static const _durations = {
    'fade': 500,
    'slide-left': 500,
    'slide-right': 500,
    'slide-up': 500,
    'slide-down': 500,
    'zoom': 500,
    'flip': 600,
  };

  @override
  void initState() {
    super.initState();
    _controller.duration =
        Duration(milliseconds: _durations[widget.transition] ?? 500);
    if (_playable) _controller.forward(from: 0);
  }

  @override
  void didUpdateWidget(SlideTransitionView old) {
    super.didUpdateWidget(old);
    final changed = old.transition != widget.transition ||
        old.playToken != widget.playToken;
    if (changed) {
      _controller.duration =
          Duration(milliseconds: _durations[widget.transition] ?? 500);
      if (_playable) {
        _controller.forward(from: 0);
      } else {
        _controller.value = 1;
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_playable) return widget.child;
    final transition = widget.transition!;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = transition == 'fade'
            ? Curves.easeOut.transform(_controller.value)
            : _curve.transform(_controller.value);
        Widget out = child ?? widget.child;
        // Percent-based translate (CSS translateX(8%) of the element width).
        return LayoutBuilder(builder: (context, constraints) {
          final w = constraints.maxWidth.isFinite ? constraints.maxWidth : 0.0;
          final h = constraints.maxHeight.isFinite ? constraints.maxHeight : 0.0;
          Widget content = out;
          switch (transition) {
            case 'fade':
              content = Opacity(opacity: t, child: content);
            case 'slide-left': // from translateX(8%) → 0
              content = Opacity(
                opacity: t,
                child: Transform.translate(
                    offset: Offset(0.08 * w * (1 - t), 0), child: content),
              );
            case 'slide-right': // from translateX(-8%) → 0
              content = Opacity(
                opacity: t,
                child: Transform.translate(
                    offset: Offset(-0.08 * w * (1 - t), 0), child: content),
              );
            case 'slide-up': // from translateY(8%) → 0
              content = Opacity(
                opacity: t,
                child: Transform.translate(
                    offset: Offset(0, 0.08 * h * (1 - t)), child: content),
              );
            case 'slide-down': // from translateY(-8%) → 0
              content = Opacity(
                opacity: t,
                child: Transform.translate(
                    offset: Offset(0, -0.08 * h * (1 - t)), child: content),
              );
            case 'zoom': // from scale(0.92) → 1
              content = Opacity(
                opacity: t,
                child: Transform.scale(scale: 0.92 + 0.08 * t, child: content),
              );
            case 'flip': // perspective(1200px) rotateY(35deg) → 0
              content = Opacity(
                opacity: t,
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.001)
                    ..rotateY((35 * (1 - t)) * math.pi / 180),
                  child: content,
                ),
              );
          }
          return content;
        });
      },
      child: widget.child,
    );
  }
}
