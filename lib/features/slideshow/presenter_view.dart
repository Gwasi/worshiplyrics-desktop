import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../services/audience_session.dart';
import '../../state/slideshow_controller.dart';
import '../../widgets/youtube_video_surface.dart';
import 'presentation_stage.dart';

/// PowerPoint-style presenter view, shown in the main window on the primary
/// display while the audience window presents fullscreen on the external
/// display (see [AudienceSession] / audience_main.dart).
///
/// Layout mirrors PowerPoint's presenter view: current slide (mini preview)
/// on the left; on the right the elapsed timer, slide counter, a preview of
/// the NEXT slide, Previous/Next controls and End Show. Keyboard shortcuts
/// match the rest of the app (←/↑/PageUp previous, →/↓/PageDown/Space next,
/// Esc ends the show).
class PresenterView extends StatefulWidget {
  const PresenterView({super.key});

  @override
  State<PresenterView> createState() => _PresenterViewState();
}

class _PresenterViewState extends State<PresenterView> {
  late final SlideshowController _slideshow;
  final Stopwatch _stopwatch = Stopwatch()..start();
  Timer? _ticker;
  bool _ended = false;

  // PowerPoint-style "type a slide number, press Enter" jump buffer.
  String _digitBuffer = '';
  Timer? _digitTimer;

  // Page-level focus node: buttons would otherwise keep focus after a
  // mouse click and swallow Space (re-triggering the button instead of
  // advancing). Every control returns focus here after firing.
  final FocusNode _pageFocus = FocusNode(debugLabel: 'presenter-page');

  /// Focus-independent key routing (remotes/keyboards) — same logic as the
  /// removed Focus.onKeyEvent, so digits + navigation work regardless of
  /// which widget holds focus.
  bool _handleHardwareKey(KeyEvent event) =>
      _onKeyEvent(event) == KeyEventResult.handled;

  @override
  void initState() {
    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
    super.initState();
    _slideshow = context.read<SlideshowController>();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    _ticker?.cancel();
    _digitTimer?.cancel();
    _pageFocus.dispose();
    _stopwatch.stop();
    if (!_ended) {
      // Route dismissed some other way — tear the audience window down and
      // release presentation flags. Deferred so no notifyListeners fires
      // mid-dispose.
      _ended = true;
      Future.microtask(() {
        AudienceSession.stop();
        _slideshow.endProjectorPresentation();
      });
    }
    super.dispose();
  }

  Future<void> _endShow() async {
    if (_ended) return;
    _ended = true;
    await AudienceSession.stop();
    _slideshow
      ..endProjectorPresentation()
      ..endSlideshow();
    if (mounted) context.go('/');
  }

  String get _timerText {
    final d = _stopwatch.elapsed;
    final mm = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final ss = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:$mm:$ss' : '$mm:$ss';
  }

  // -------------------------------------------------------------------------
  // Shortcut keys (PowerPoint presenter-view style)
  //
  //  → / ↓ / PageDown / Space / N   next slide (then next item)
  //  ← / ↑ / PageUp   / P / Bksp    previous slide (then previous item)
  //  B or .                         black screen (mirrored to audience)
  //  Home / End                     first / last slide of current item
  //  digits + Enter                 jump to slide N
  //  Esc                            end show
  // -------------------------------------------------------------------------

  static final Map<LogicalKeyboardKey, String> _digits = {
    LogicalKeyboardKey.digit0: '0',
    LogicalKeyboardKey.digit1: '1',
    LogicalKeyboardKey.digit2: '2',
    LogicalKeyboardKey.digit3: '3',
    LogicalKeyboardKey.digit4: '4',
    LogicalKeyboardKey.digit5: '5',
    LogicalKeyboardKey.digit6: '6',
    LogicalKeyboardKey.digit7: '7',
    LogicalKeyboardKey.digit8: '8',
    LogicalKeyboardKey.digit9: '9',
    LogicalKeyboardKey.numpad0: '0',
    LogicalKeyboardKey.numpad1: '1',
    LogicalKeyboardKey.numpad2: '2',
    LogicalKeyboardKey.numpad3: '3',
    LogicalKeyboardKey.numpad4: '4',
    LogicalKeyboardKey.numpad5: '5',
    LogicalKeyboardKey.numpad6: '6',
    LogicalKeyboardKey.numpad7: '7',
    LogicalKeyboardKey.numpad8: '8',
    LogicalKeyboardKey.numpad9: '9',
  };

  KeyEventResult _onKeyEvent(KeyEvent event) {
    final slideshow = _slideshow;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;

    // Slide-number jump buffer.
    final digit = _digits[key];
    if (digit != null) {
      setState(() {
        _digitBuffer += digit;
        _digitTimer?.cancel();
        _digitTimer = Timer(const Duration(milliseconds: 1200), () {
          if (mounted) setState(() => _digitBuffer = '');
        });
      });
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (_digitBuffer.isEmpty) return KeyEventResult.ignored;
      final n = int.tryParse(_digitBuffer);
      _clearDigits();
      if (n != null && n > 0) slideshow.setSlideIndex(n - 1);
      return KeyEventResult.handled;
    }

    // Video transport for a YouTube element on the current slide:
    // K play/pause · J/L ±10 s · M mute. Ignored when there is no native
    // player attached (the keys then fall through to navigation).
    final video = YouTubeVideoSurface.status.value;
    if (video.hasVideo && video.controllable) {
      if (key == LogicalKeyboardKey.keyK) {
        YouTubeVideoSurface.toggleActivePlay();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyJ) {
        YouTubeVideoSurface.activeSeekBy(const Duration(seconds: -10));
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyL) {
        YouTubeVideoSurface.activeSeekBy(const Duration(seconds: 10));
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyM) {
        YouTubeVideoSurface.toggleActiveMute();
        return KeyEventResult.handled;
      }
    }

    if (key == LogicalKeyboardKey.space || key == LogicalKeyboardKey.keyN) {
      slideshow.goNext();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyP || key == LogicalKeyboardKey.backspace) {
      slideshow.goPrevious();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyB || key == LogicalKeyboardKey.period) {
      slideshow.toggleBlackScreen();
      return KeyEventResult.handled;
    }

    final entry = slideshow.current;
    if (entry != null) {
      if (key == LogicalKeyboardKey.home) {
        slideshow.setSlideIndex(0);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.end) {
        slideshow.setSlideIndex(presentationSlideCount(entry) - 1);
        return KeyEventResult.handled;
      }
    }

    // Web-parity core: arrows / PageUp / PageDown / Escape.
    return presentationKeyEvent(
      event,
      onPrevious: slideshow.goPrevious,
      onNext: slideshow.goNext,
      onExit: _endShow,
      onToggleBlackScreen: slideshow.toggleBlackScreen,
    );
  }

  void _clearDigits() {
    _digitTimer?.cancel();
    if (_digitBuffer.isNotEmpty && mounted) {
      setState(() => _digitBuffer = '');
    }
    _digitBuffer = '';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final slideshow = context.watch<SlideshowController>();
    final queue = slideshow.queue;
    final entry = slideshow.current;

    Widget body;
    if (!slideshow.hasQueue) {
      body = _Message(
        icon: Icons.playlist_remove,
        title: 'Nothing in the slideshow queue',
        detail: 'Add lyrics or decks to the slideshow, then present again.',
        onBack: () => context.go('/'),
      );
    } else if (entry == null) {
      body = _Message(
        icon: Icons.hourglass_empty,
        title: 'Waiting for presentation…',
        detail:
            'The audience display is open — start the queue from the '
            'main window.',
        onBack: () => context.go('/'),
      );
    } else {
      final count = presentationSlideCount(entry);

      // Next slide (for the preview): next slide of this entry, else the
      // first slide of the next queue entry, else null (end of show).
      (PresentationEntry, int)? next;
      if (slideshow.slideIndex < count - 1) {
        next = (entry, slideshow.slideIndex + 1);
      } else if (slideshow.currentIndex < queue.length - 1) {
        next = (queue[slideshow.currentIndex + 1], 0);
      }

      body = Row(
        children: [
          // ---------------------------------------------------------- left:
          // current slide preview (what the audience sees).
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Text(
                    'CURRENT SLIDE',
                    style: theme.textTheme.labelMedium?.copyWith(
                      letterSpacing: 1.2,
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Expanded(
                  child: Container(
                    margin: const EdgeInsets.only(
                      left: 16,
                      right: 8,
                      top: 0,
                      bottom: 16,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // Interactive on purpose: a YouTube element on
                        // the slide has its own play/pause/seek/mute
                        // controls and must be usable right here, in the
                        // window the presenter is looking at.
                        PresentationStage(
                          entry: entry,
                          slideIndex: slideshow.slideIndex,
                          entryIndex: slideshow.currentIndex,
                        ),
                        // Black screen (B key) mirrors the audience view.
                        if (slideshow.blackScreen)
                          const ColoredBox(color: Colors.black),
                        // "Go to slide: __" indicator while typing digits.
                        if (_digitBuffer.isNotEmpty)
                          Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black87,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                'Go to slide: $_digitBuffer',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // --------------------------------------------------------- right:
          // presenter controls panel.
          SizedBox(
            width: 360,
            child: Container(
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                border: Border(
                  left: BorderSide(color: theme.colorScheme.outline),
                ),
              ),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.present_to_all,
                        size: 20,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Presenter View',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          _timerText,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontFamily: 'monospace',
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 20),
                        tooltip: 'End show (Esc)',
                        onPressed: _endShow,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Slide ${slideshow.slideIndex + 1} of $count'
                    '  ·  Item ${slideshow.currentIndex + 1} of ${queue.length}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const _VideoTransportPanel(),
                  const SizedBox(height: 12),
                  Text(
                    'NEXT',
                    style: theme.textTheme.labelMedium?.copyWith(
                      letterSpacing: 1.2,
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    height: 170,
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child:
                        next == null
                            ? Center(
                              child: Text(
                                'End of show',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: Colors.white54,
                                ),
                              ),
                            )
                            : IgnorePointer(
                              child: PresentationStage(
                                entry: next.$1,
                                slideIndex: next.$2,
                                entryIndex:
                                    next.$1 == entry
                                        ? slideshow.currentIndex
                                        : slideshow.currentIndex + 1,
                                // Static preview: never mount a player (or
                                // steal the active-player handle) for NEXT.
                                playVideo: false,
                              ),
                            ),
                  ),
                  const Spacer(),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed:
                              slideshow.currentIndex == 0 &&
                                      slideshow.slideIndex == 0
                                  ? null
                                  : () {
                                    slideshow.goPrevious();
                                    _pageFocus.requestFocus();
                                  },
                          icon: const Icon(Icons.chevron_left),
                          label: const Text('Previous'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () {
                            slideshow.goNext();
                            _pageFocus.requestFocus();
                          },
                          icon: const Icon(Icons.chevron_right),
                          label: const Text('Next'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  FilledButton.tonalIcon(
                    onPressed: _endShow,
                    icon: const Icon(Icons.stop_circle_outlined, size: 18),
                    label: const Text('End Show'),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '←/→ or Space: navigate · B: black screen · '
                    'digits + Enter: jump · Esc: end show',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    return Focus(
      autofocus: true,
      focusNode: _pageFocus,
      child: Scaffold(
        backgroundColor: theme.scaffoldBackgroundColor,
        body: body,
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.detail,
    required this.onBack,
  });

  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(height: 16),
          Text(title, style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Text(
              detail,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 24),
          OutlinedButton(onPressed: onBack, child: const Text('Back')),
        ],
      ),
    );
  }
}

/// Live transport controls for a YouTube element on the current slide.
/// The mini preview above is interactive too, but it is scaled down; this
/// panel gives the presenter comfortably sized play/pause, ±10 s, seek and
/// mute controls plus keyboard hints. Hidden when the slide has no video.
class _VideoTransportPanel extends StatefulWidget {
  const _VideoTransportPanel();

  @override
  State<_VideoTransportPanel> createState() => _VideoTransportPanelState();
}

class _VideoTransportPanelState extends State<_VideoTransportPanel> {
  double? _drag;

  static String _fmt(Duration d) {
    final total = d.isNegative ? 0 : d.inSeconds;
    final m = total ~/ 60;
    final s = total % 60;
    if (m >= 60) {
      return '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')}:'
          '${s.toString().padLeft(2, '0')}';
    }
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ValueListenableBuilder<YouTubeVideoStatus>(
      valueListenable: YouTubeVideoSurface.status,
      builder: (context, v, _) {
        if (!v.hasVideo) return const SizedBox.shrink();
        if (!v.controllable) {
          return Container(
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.smart_display_outlined,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Video is loading — controls will appear here.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          );
        }
        final ms = v.duration.inMilliseconds;
        final frac =
            ms <= 0
                ? 0.0
                : (_drag ?? v.position.inMilliseconds / ms).clamp(0.0, 1.0);
        return Container(
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.smart_display_outlined,
                    size: 16,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'VIDEO',
                    style: theme.textTheme.labelSmall?.copyWith(
                      letterSpacing: 1.1,
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    'K play · J/L ±10s · M mute',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  IconButton(
                    tooltip: 'Rewind 10 s (J)',
                    icon: const Icon(Icons.replay_10_rounded),
                    onPressed:
                        () => YouTubeVideoSurface.activeSeekBy(
                          const Duration(seconds: -10),
                        ),
                  ),
                  FilledButton(
                    onPressed: YouTubeVideoSurface.toggleActivePlay,
                    style: FilledButton.styleFrom(
                      shape: const CircleBorder(),
                      padding: const EdgeInsets.all(12),
                    ),
                    child: Icon(
                      v.playing
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: 26,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Forward 10 s (L)',
                    icon: const Icon(Icons.forward_10_rounded),
                    onPressed:
                        () => YouTubeVideoSurface.activeSeekBy(
                          const Duration(seconds: 10),
                        ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: v.muted ? 'Unmute (M)' : 'Mute (M)',
                    icon: Icon(
                      v.muted
                          ? Icons.volume_off_rounded
                          : Icons.volume_up_rounded,
                    ),
                    onPressed: YouTubeVideoSurface.toggleActiveMute,
                  ),
                ],
              ),
              Row(
                children: [
                  Text(
                    _fmt(v.position),
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Expanded(
                    child: Slider(
                      value: frac,
                      onChanged:
                          ms <= 0 ? null : (x) => setState(() => _drag = x),
                      onChangeEnd: (x) {
                        final target = Duration(milliseconds: (ms * x).round());
                        setState(() => _drag = null);
                        YouTubeVideoSurface.activeSeekTo(target);
                      },
                    ),
                  ),
                  Text(
                    _fmt(v.duration),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
