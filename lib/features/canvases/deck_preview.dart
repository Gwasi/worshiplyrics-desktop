import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../models/canvas.dart';
import 'canvas_stage.dart';
import '../../services/image_cache.dart';

/// Inline deck player — port of src/components/DeckPreview.tsx. Plays the
/// deck inside its own container (card thumbnail, DeckView stage): auto
/// advance every [interval], prev / play-pause / next controls, slide
/// counter and an optional close button. Never touches the slideshow queue.
///
/// YouTube backgrounds render as thumbnails — the web embeds an iframe
/// here, but the native app has no webview (see canvas_stage.dart notes).
class DeckPreviewOverlay extends StatefulWidget {
  const DeckPreviewOverlay({
    super.key,
    required this.slides,
    this.interval = const Duration(milliseconds: 4000),
    this.onClose,
  });

  final List<Slide> slides;
  final Duration interval;
  final VoidCallback? onClose;

  @override
  State<DeckPreviewOverlay> createState() => _DeckPreviewOverlayState();
}

class _DeckPreviewOverlayState extends State<DeckPreviewOverlay> {
  int _index = 0;
  bool _playing = true;
  Timer? _timer;

  int get _total => widget.slides.length;

  @override
  void initState() {
    super.initState();
    _restartTimer();
  }

  @override
  void didUpdateWidget(DeckPreviewOverlay old) {
    super.didUpdateWidget(old);
    if (old.slides.length != widget.slides.length ||
        old.interval != widget.interval) {
      _index = _index.clamp(0, _total > 0 ? _total - 1 : 0);
      _restartTimer();
    }
  }

  void _restartTimer() {
    _timer?.cancel();
    _timer = null;
    if (!_playing || _total <= 1) return;
    _timer = Timer.periodic(widget.interval, (_) {
      if (!mounted) return;
      setState(() => _index = (_index + 1) % _total);
    });
  }

  void _togglePlaying() {
    setState(() => _playing = !_playing);
    _restartTimer();
  }

  void _prev() {
    setState(() {
      _playing = false;
      _index = (_index - 1 + _total) % _total;
    });
    _restartTimer();
  }

  void _next() {
    setState(() {
      _playing = false;
      _index = (_index + 1) % _total;
    });
    _restartTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_total == 0) return const SizedBox.shrink();
    final slide = widget.slides[_index.clamp(0, _total - 1)];

    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // YouTube background fallback (thumbnail instead of the web's
          // embedded iframe — no native webview).
          if (youtubeIdFromUrl(slide.background.youtubeUrl) != null)
            Positioned.fill(
              child: IgnorePointer(
                child: Opacity(
                  opacity: 0.85,
                  child: CachedNetworkImage(
                                        cacheManager: AppImageCache.instance,
                                        imageUrl: youtubeThumbnailUrl(
                        youtubeIdFromUrl(slide.background.youtubeUrl)!),
                    fit: BoxFit.cover,
                    errorWidget: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          // Slide with its entry transition replayed on every change.
          Positioned.fill(
            child: SlideTransitionView(
              transition: slide.transition,
              playToken: '${slide.id}:$_index',
              child: Center(
                child: CanvasSlideView(slide: slide, playVideo: true),
              ),
            ),
          ),
          if (widget.onClose != null)
            Positioned(
              top: 4,
              right: 4,
              child: _PillButton(
                tooltip: 'Stop preview',
                onTap: widget.onClose!,
                child: const Icon(Icons.close, size: 16, color: Colors.white),
              ),
            ),
          Positioned(
            bottom: 4,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xC7000000),
                  borderRadius: BorderRadius.circular(999),
                ),
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _PillButton(
                      tooltip: 'Previous slide',
                      onTap: _prev,
                      child: const Icon(Icons.chevron_left,
                          size: 16, color: Colors.white),
                    ),
                    _PillButton(
                      tooltip: _playing ? 'Pause' : 'Play',
                      onTap: _togglePlaying,
                      child: Icon(
                        _playing ? Icons.pause : Icons.play_arrow,
                        size: 16,
                        color: Colors.white,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        '${_index + 1}/$_total',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                        ),
                      ),
                    ),
                    _PillButton(
                      tooltip: 'Next slide',
                      onTap: _next,
                      child: const Icon(Icons.chevron_right,
                          size: 16, color: Colors.white),
                    ),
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

class _PillButton extends StatelessWidget {
  const _PillButton({required this.tooltip, required this.onTap, required this.child});
  final String tooltip;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(padding: const EdgeInsets.all(4), child: child),
      ),
    );
  }
}
