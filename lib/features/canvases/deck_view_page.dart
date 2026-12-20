import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/utils.dart';
import '../../models/canvas.dart';
import '../../services/auth_service.dart';
import '../../services/content_services.dart';
import '../../services/platform_services.dart';
import '../../widgets/app_page.dart';
import 'canvas_stage.dart';
import 'deck_preview.dart';

/// Public deck view — port of src/pages/DeckView.tsx (/decks/:id).
///
/// Shows the deck's first slide in a 16:9 stage with an inline player
/// ([DeckPreviewOverlay]) for playback, a thumbnail grid, and the web's
/// action row: Edit/Delete (owner/admin via [canManageCanvas]), Present,
/// Play, Duplicate (clone preserves kind) and Share (site URL on the
/// clipboard — the native app has no navigator.share).
///
/// "Present" enters immersive system-UI mode (the web requests browser
/// fullscreen; OS-level window fullscreen would need a window-manager
/// plugin that is not in the allowed package list).
class DeckViewPage extends StatefulWidget {
  const DeckViewPage({super.key, required this.deckId});

  final String deckId;

  @override
  State<DeckViewPage> createState() => _DeckViewPageState();
}

class _DeckViewPageState extends State<DeckViewPage> {
  final _service = CanvasesService();

  Canvas? _deck;
  bool _isLoading = true;
  bool _playing = false;
  bool _presenting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(DeckViewPage old) {
    super.didUpdateWidget(old);
    if (old.deckId != widget.deckId) _load();
  }

  Future<void> _load() async {
    setState(() => _isLoading = true);
    try {
      final deck = await _service.byId(widget.deckId);
      if (mounted) setState(() => _deck = deck);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  bool get _isHymn => _deck?.kind == CanvasKind.hymn;
  String get _listRoute => _isHymn ? '/hymns' : '/decks';
  String get _manageRoute => _isHymn ? '/hymns' : '/canvases';

  Future<void> _share() async {
    final deck = _deck;
    if (deck == null) return;
    final siteUrl = context
        .read<SettingsService>()
        .getSetting('site_url', 'https://worshiplyrics.me');
    final url = '$siteUrl/decks/${deck.id}';
    await Clipboard.setData(ClipboardData(text: url));
  }

  void _present() {
    setState(() {
      _playing = true;
      _presenting = true;
    });
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  void _stopPlaying() {
    setState(() => _playing = false);
    if (_presenting) {
      setState(() => _presenting = false);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  Future<void> _duplicate() async {
    final deck = _deck;
    if (deck == null) return;
    final auth = context.read<AuthService>();
    if (!auth.isAuthenticated) {
      context.go('/auth');
      return;
    }
    try {
      // Duplication preserves kind (project rule).
      await _service.duplicate(deck, auth.userId);
    } catch (e) {
    }
  }

  Future<void> _delete() async {
    final deck = _deck;
    if (deck == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: Text(_isHymn ? 'Delete this hymn?' : 'Delete this deck?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _service.delete(deck.id);
      if (mounted) context.go(_listRoute);
    } catch (e) {
    }
  }

  @override
  void dispose() {
    if (_presenting) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (_isLoading) {
      return AppPage(
        child: Text(
          'Loading…',
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      );
    }

    final deck = _deck;
    if (deck == null) {
      return AppPage(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              children: [
                Text(
                  'This deck is not available or is private.',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => context.go('/decks'),
                  child: const Text('Browse decks'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final slides = deck.slides;
    final auth = context.watch<AuthService>();
    final canManage =
        canManageCanvas(auth.userId, deck.userId, auth.isAdmin);

    return AppPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Action row.
          Row(
            children: [
              TextButton.icon(
                onPressed: () => context.go(_listRoute),
                icon: const Icon(Icons.arrow_back, size: 16),
                label: Text('All ${_isHymn ? 'hymns' : 'decks'}'),
              ),
              const Spacer(),
              if (canManage) ...[
                FilledButton.tonalIcon(
                  onPressed: () =>
                      context.go('$_manageRoute?edit=${deck.id}'),
                  icon: const Icon(Icons.edit, size: 16),
                  label: const Text('Edit'),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: _isHymn ? 'Delete hymn' : 'Delete deck',
                  icon: Icon(Icons.delete_outline,
                      color: theme.colorScheme.error),
                  onPressed: _delete,
                ),
                const SizedBox(width: 8),
              ],
              FilledButton.icon(
                onPressed: _present,
                icon: const Icon(Icons.fullscreen, size: 16),
                label: const Text('Present'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () => setState(() => _playing = true),
                icon: const Icon(Icons.play_arrow, size: 16),
                label: const Text('Play'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _duplicate,
                icon: const Icon(Icons.copy_all, size: 16),
                label: const Text('Duplicate'),
              ),
              const SizedBox(width: 8),
              TextButton.icon(
                onPressed: _share,
                icon: const Icon(Icons.share, size: 16),
                label: const Text('Share'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            deck.title,
            style: theme.textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          // Stage with inline player.
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: ColoredBox(
                color: Colors.black,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (slides.isNotEmpty)
                      Center(child: CanvasSlideView(slide: slides.first, playVideo: true)),
                    if (_playing && slides.isNotEmpty)
                      DeckPreviewOverlay(
                        slides: slides,
                        onClose: _stopPlaying,
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Thumbnail grid (web: grid-cols-2 sm:grid-cols-4).
          LayoutBuilder(builder: (context, constraints) {
            final columns = constraints.maxWidth > 640 ? 4 : 2;
            final thumbWidth =
                (constraints.maxWidth - (columns - 1) * 8) / columns;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < slides.length; i++)
                  SizedBox(
                    width: thumbWidth,
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: ColoredBox(
                          color: Colors.black,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              // Thumbnails stay static (one player per
                              // slide would be wasteful); the stage above
                              // plays the current slide's media.
                              Center(child: CanvasSlideView(slide: slides[i])),
                              Positioned(
                                bottom: 4,
                                right: 4,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: Colors.black54,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                  child: Text(
                                    '${i + 1}',
                                    style: const TextStyle(
                                        color: Colors.white, fontSize: 10),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          }),
        ],
      ),
    );
  }
}
