import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../services/display_service.dart';
import '../../state/slideshow_controller.dart';
import 'presentation_stage.dart';

/// Standalone fullscreen projector — port of src/pages/Projector.tsx,
/// mounted at route /present (already outside the app shell).
///
/// Sync mapping: the web projector is a separate window that mirrors the
/// operator's `{lyricIndex, slide}` state over a BroadcastChannel
/// (src/lib/presenterChannel.ts) and loads the same queue itself. Natively
/// this page and the in-app overlay share ONE in-process SlideshowController
/// (provided at the app root), so no channel is needed: the page simply
/// watches controller.currentIndex/slideIndex and renders via the same
/// PresentationStage. The channel's `end` message maps to
/// endProjectorPresentation()/endSlideshow() flipping the shared flags.
class ProjectorPage extends StatefulWidget {
  const ProjectorPage({super.key});

  @override
  State<ProjectorPage> createState() => _ProjectorPageState();
}

class _ProjectorPageState extends State<ProjectorPage> {
  /// Captured in initState (context lookups are unsafe during dispose).
  late final SlideshowController _slideshow;

  @override
  void initState() {
    super.initState();
    _slideshow = context.read<SlideshowController>();
    // Focus-independent keys (remotes/keyboards) for the projector page.
    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
    // Immersive on open (web: requestFullscreen); restored on dispose.
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    // Claim projector mode when the route is opened directly — the queue
    // dialog already calls startProjectorPresentation() before navigating.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_slideshow.hasQueue &&
          !_slideshow.isInSlideshow &&
          !_slideshow.isProjectorMode) {
        _slideshow.startProjectorPresentation();
      }
    });
  }

  bool _handleHardwareKey(KeyEvent event) {
    return presentationKeyEvent(
      event,
      onPrevious: _slideshow.goPrevious,
      onNext: _slideshow.goNext,
      onExit: _exit,
      onToggleBlackScreen: _slideshow.toggleBlackScreen,
    ) == KeyEventResult.handled;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    // Leaving /present is the native equivalent of the projector window
    // closing (web posts `end` + ends projector mode). Deferred a tick so
    // notifyListeners never fires while this element is being disposed.
    if (_slideshow.isProjectorMode) {
      Future.microtask(_slideshow.endProjectorPresentation);
    }
    super.dispose();
  }

  void _exit() {
    DisplayService.exitPresentation();
    final slideshow = context.read<SlideshowController>();
    slideshow.endProjectorPresentation();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    context.go('/');
  }

  @override
  Widget build(BuildContext context) {
    final slideshow = context.watch<SlideshowController>();
    final entry = slideshow.current;

    Widget body;
    if (slideshow.isLoading && !slideshow.hasQueue) {
      body = const _ProjectorMessage(title: 'Loading…');
    } else if (!slideshow.hasQueue) {
      body = _ProjectorMessage(
        title: 'Nothing in the slideshow queue',
        detail: 'Add lyrics or decks to the slideshow, then present again.',
        backLabel: 'Back',
        onBack: _exit,
      );
    } else if (entry == null) {
      // Queue exists but nothing resolved yet (or projector mode was ended
      // elsewhere) — web shows its "Waiting for presentation…" screen.
      body = _ProjectorMessage(
        title: 'Waiting for presentation…',
        detail: 'Start a slideshow from the main window.',
        backLabel: 'Back',
        onBack: _exit,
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
          // Minimal on-screen controls: exit top-right, prev/next bottom.
          Positioned(
            top: 16,
            right: 16,
            child: _PillButton(
              icon: Icons.close,
              tooltip: 'Exit (Esc)',
              onPressed: _exit,
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 24,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _PillButton(
                  icon: Icons.chevron_left,
                  tooltip: 'Previous (←)',
                  onPressed: slideshow.goPrevious,
                ),
                const SizedBox(width: 16),
                _PillButton(
                  icon: Icons.chevron_right,
                  tooltip: 'Next (→ / Space)',
                  onPressed: slideshow.goNext,
                ),
              ],
            ),
          ),
        ],
      );
    }

    return Focus(
      autofocus: true,
      child: Scaffold(backgroundColor: Colors.black, body: body),
    );
  }
}

/// Dark "Waiting / ended / empty" screens (web: text-muted-foreground on
/// bg-black).
class _ProjectorMessage extends StatelessWidget {
  const _ProjectorMessage({
    required this.title,
    this.detail,
    this.backLabel,
    this.onBack,
  });

  final String title;
  final String? detail;
  final String? backLabel;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 20,
              color: Colors.white.withOpacity(0.7),
            ),
          ),
          if (detail != null) ...[
            const SizedBox(height: 8),
            Text(
              detail!,
              style: TextStyle(
                fontSize: 14,
                color: Colors.white.withOpacity(0.4),
              ),
            ),
          ],
          if (backLabel != null && onBack != null) ...[
            const SizedBox(height: 24),
            OutlinedButton(
              onPressed: onBack,
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: BorderSide(color: Colors.white.withOpacity(0.3)),
              ),
              child: Text(backLabel!),
            ),
          ],
        ],
      ),
    );
  }
}

/// Subtle translucent round control for the projector surface.
class _PillButton extends StatelessWidget {
  const _PillButton({
    required this.icon,
    required this.onPressed,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback onPressed;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: Colors.white.withOpacity(0.12),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Icon(icon, color: Colors.white, size: 24),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}
