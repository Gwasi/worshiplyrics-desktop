import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../features/slideshow/presentation_stage.dart';
import '../services/audience_session.dart';
import '../state/slideshow_controller.dart';
import 'youtube_video_surface.dart';

/// Fullscreen in-app presentation overlay — native port of
/// src/components/SlideshowPresentation.tsx.
///
/// Mount this inside the app shell (e.g. as the last child of a fullscreen
/// Stack, or via Overlay). The widget self-gates:
///  - `isInSlideshow` → the fullscreen presentation with operator controls;
///  - `isProjectorMode && !isInSlideshow` → the compact floating operator
///    bar the web shows while the /present window does the displaying;
///  - otherwise → nothing.
///
/// Operator↔projector sync: the web broadcasts `{lyricIndex, slide}` over a
/// BroadcastChannel (src/lib/presenterChannel.ts). Natively both views read
/// the same in-process SlideshowController, so the channel is replaced by
/// plain ChangeNotifier state (currentIndex/slideIndex/blackScreen).
class SlideshowPresentationOverlay extends StatelessWidget {
  const SlideshowPresentationOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    final slideshow = context.watch<SlideshowController>();

    if (!slideshow.isInSlideshow && !slideshow.isProjectorMode) {
      return const SizedBox.shrink();
    }
    if (slideshow.isProjectorMode && !slideshow.isInSlideshow) {
      return const _ProjectorControlBar();
    }
    return const _SlideshowPresentationView();
  }
}

// ---------------------------------------------------------------------------
// Fullscreen presentation (isInSlideshow)
// ---------------------------------------------------------------------------

class _SlideshowPresentationView extends StatefulWidget {
  const _SlideshowPresentationView();

  @override
  State<_SlideshowPresentationView> createState() =>
      _SlideshowPresentationViewState();
}

class _SlideshowPresentationViewState
    extends State<_SlideshowPresentationView> {
  SlideshowController? _slideshow;

  bool _handleHardwareKey(KeyEvent event) {
    final slideshow = _slideshow;
    if (slideshow == null) return false;
    // Video transport for a YouTube element on the current slide:
    // K play/pause · J/L ±10 s · M mute (only when a native player is up,
    // otherwise the keys keep their navigation meaning).
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      final key = event.logicalKey;
      final video = YouTubeVideoSurface.status.value;
      if (video.hasVideo && video.controllable) {
        if (key == LogicalKeyboardKey.keyK) {
          YouTubeVideoSurface.toggleActivePlay();
          return true;
        }
        if (key == LogicalKeyboardKey.keyJ) {
          YouTubeVideoSurface.activeSeekBy(const Duration(seconds: -10));
          return true;
        }
        if (key == LogicalKeyboardKey.keyL) {
          YouTubeVideoSurface.activeSeekBy(const Duration(seconds: 10));
          return true;
        }
        if (key == LogicalKeyboardKey.keyM) {
          YouTubeVideoSurface.toggleActiveMute();
          return true;
        }
      }
    }
    return presentationKeyEvent(
      event,
      onPrevious: slideshow.goPrevious,
      onNext: slideshow.goNext,
      onExit: () => _exit(slideshow),
      onToggleBlackScreen: slideshow.toggleBlackScreen,
    ) == KeyEventResult.handled;
  }
  @override
  void initState() {
    super.initState();
    _slideshow = context.read<SlideshowController>();
    // Focus-independent key routing: presentation remotes and keyboards
    // must work no matter which widget holds focus (the Focus-based
    // handler proved unreliable on the live stage).
    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
    // Immersive while presenting (the queue dialog also sets this on
    // Start); restored when the overlay leaves the tree.
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _exit(SlideshowController slideshow) {
    slideshow.endSlideshow();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  @override
  Widget build(BuildContext context) {
    final slideshow = context.watch<SlideshowController>();
    final theme = Theme.of(context);
    final entry = slideshow.current;

    Widget body;
    if (slideshow.blackScreen) {
      body = _BlackScreen(onToggle: slideshow.toggleBlackScreen);
    } else if (slideshow.isLoading || entry == null) {
      body =
          slideshow.hasQueue
              ? const _CenteredMessage(title: 'Loading Slideshow...')
              : _CenteredMessage(
                title: 'Slideshow queue is empty',
                actionLabel: 'Exit',
                onAction: () => _exit(slideshow),
              );
    } else {
      body = Stack(
        fit: StackFit.expand,
        children: [
          PresentationStage(
            entry: entry,
            slideIndex: slideshow.slideIndex,
            entryIndex: slideshow.currentIndex,
          ),
          _OperatorBar(slideshow: slideshow),
        ],
      );
    }

    return Focus(
      autofocus: true,
      child: ColoredBox(
        color: theme.scaffoldBackgroundColor,
        child: SizedBox.expand(child: body),
      ),
    );
  }
}

/// Pure-black "go dark" surface; tap (or B) brings the stage back.
class _BlackScreen extends StatelessWidget {
  const _BlackScreen({required this.onToggle});

  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black,
      child: InkWell(
        onTap: onToggle,
        child: SizedBox.expand(
          child: Center(
            child: Text(
              'Press B or tap to exit black screen',
              style: TextStyle(
                color: Colors.white.withOpacity(0.18),
                fontSize: 13,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bottom operator bar: jump-to-entry, prev/next (slide then entry), slide
/// dots + counters, black-screen toggle. The web overlay hides its nav bar
/// during the slideshow (it exists commented-out in SlideshowPresentation
/// .tsx); the port keeps it visible for touch/kiosk operation.
class _OperatorBar extends StatelessWidget {
  const _OperatorBar({required this.slideshow});

  final SlideshowController slideshow;

  @override
  Widget build(BuildContext context) {
    final queue = slideshow.queue;
    final entry = slideshow.current;
    if (entry == null) return const SizedBox.shrink();
    final count = presentationSlideCount(entry);
    final slide = math.min(math.max(slideshow.slideIndex, 0), count - 1);

    const white70 = Color(0xB3FFFFFF);
    const white40 = Color(0x66FFFFFF);

    return Positioned(
      top: 16,
      right: 16,
      child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.55),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withOpacity(0.12)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Previous slide (←)',
                icon: const Icon(Icons.chevron_left, color: white70),
                onPressed:
                    slide > 0 ? () => slideshow.setSlideIndex(slide - 1) : null,
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${slide + 1}/$count   ·   ${slideshow.currentIndex + 1}/${queue.length} — ${entry.lyric.title}',
                    style: const TextStyle(
                      color: white70,
                      fontSize: 12,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 5),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (var i = 0; i < count; i++)
                          GestureDetector(
                            onTap: () => slideshow.setSlideIndex(i),
                            child: Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color:
                                    i == slide
                                        ? Theme.of(context).colorScheme.primary
                                        : white40,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              IconButton(
                tooltip: 'Next slide (→)',
                icon: const Icon(Icons.chevron_right, color: white70),
                onPressed: slide < count - 1
                    ? () => slideshow.setSlideIndex(slide + 1)
                    : null,
              ),
              IconButton(
                tooltip: 'Next song',
                icon: const Icon(Icons.skip_next, color: white70, size: 20),
                onPressed: slideshow.currentIndex < queue.length - 1
                    ? slideshow.nextLyric
                    : null,
              ),
              IconButton(
                tooltip: 'Present On External Display',
                icon: const Icon(Icons.monitor, color: white70, size: 20),
                onPressed: () async {
                  // PowerPoint-style: hand the slides to the audience
                  // window (fullscreen on the external display) and switch
                  // this window to the presenter view.
                  final themeName =
                      Theme.of(context).brightness == Brightness.dark
                          ? 'dark'
                          : 'light';
                  final router = GoRouter.of(context);
                  final controller = context.read<SlideshowController>();
                  final ok = await AudienceSession.start(
                    controller,
                    themeModeOf: () => themeName,
                  );
                  if (ok) {
                    router.go('/presenter');
                  } else {
                    // No second-window support here: in-app fullscreen.
                    controller.startSlideshow();
                  }
                },
              ),
              IconButton(
                tooltip: 'Exit slideshow (Esc)',
                icon: const Icon(Icons.close, color: white70, size: 20),
                onPressed: () {
                  slideshow.endSlideshow();
                  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
                },
              ),
            ],
          ),
        ),
    );
  }
}

// ---------------------------------------------------------------------------
// Compact projector-mode bar (isProjectorMode && !isInSlideshow)
// ---------------------------------------------------------------------------

/// Port of the web overlay's floating "Projector" bar (SlideshowPresentation
/// .tsx lines ~249-272): shown on the operator side while /present does the
/// displaying. In the native app both are the same process, so this bar and
/// ProjectorPage share state through SlideshowController.
class _ProjectorControlBar extends StatelessWidget {
  const _ProjectorControlBar();

  @override
  Widget build(BuildContext context) {
    final slideshow = context.watch<SlideshowController>();
    final entry = slideshow.current;
    if (slideshow.isLoading || entry == null) return const SizedBox.shrink();

    final count = presentationSlideCount(entry);
    final slide = math.min(math.max(slideshow.slideIndex, 0), count - 1);
    const white70 = Color(0xB3FFFFFF);

    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.85),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withOpacity(0.12)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.monitor, color: white70, size: 16),
              const SizedBox(width: 8),
              const Text(
                'Projector',
                style: TextStyle(color: white70, fontSize: 12),
              ),
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: Text(
                  '${slideshow.currentIndex + 1}/${slideshow.queue.length}: ${entry.lyric.title}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Previous slide',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.chevron_left, color: white70, size: 20),
                onPressed: slideshow.goPrevious,
              ),
              Text(
                '${slide + 1}/$count',
                style: const TextStyle(color: white70, fontSize: 12),
              ),
              IconButton(
                tooltip: 'Next slide',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.chevron_right, color: white70, size: 20),
                onPressed: slideshow.goNext,
              ),
              const SizedBox(width: 4),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  minimumSize: const Size(0, 32),
                  shape: const StadiumBorder(),
                ),
                onPressed: slideshow.endProjectorPresentation,
                child: const Text('End', style: TextStyle(fontSize: 12)),
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Small shared bits
// ---------------------------------------------------------------------------

class _CenteredMessage extends StatelessWidget {
  const _CenteredMessage({this.title = '', this.actionLabel, this.onAction});

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    required this.icon,
    required this.onPressed,
    this.size = 40,
    this.iconSize = 20,
    this.background,
    this.borderColor,
    this.foreground,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback onPressed;
  final double size;
  final double iconSize;
  final Color? background;
  final Color? borderColor;
  final Color? foreground;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: background ?? Colors.black.withOpacity(0.55),
      shape: CircleBorder(
        side:
            borderColor == null
                ? BorderSide.none
                : BorderSide(color: borderColor!, width: 2),
      ),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(icon, size: iconSize, color: foreground ?? Colors.white),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}
