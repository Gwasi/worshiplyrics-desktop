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

/// Public decks browsing page — port of src/pages/PublicDecks.tsx (/decks).
///
/// StatelessWidget per the router contract; the async body lives in
/// [_PublicDecksBody]. Lists public canvases (is_public) filtered by kind —
/// decks by default like the web (`usePublicCanvases()` defaults to
/// kind='deck'), with a Decks/Hymns switch so both public formats can be
/// browsed here. Cards support the inline [DeckPreviewOverlay] player,
/// owner/admin Edit & Delete ([canManageCanvas]), Duplicate (clone preserves
/// kind) and Share (site URL to clipboard).
class PublicDecksPage extends StatelessWidget {
  const PublicDecksPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const _PublicDecksBody();
  }
}

class _PublicDecksBody extends StatefulWidget {
  const _PublicDecksBody();

  @override
  State<_PublicDecksBody> createState() => _PublicDecksBodyState();
}

class _PublicDecksBodyState extends State<_PublicDecksBody> {
  final _service = CanvasesService();

  CanvasKind _kind = CanvasKind.deck;
  List<Canvas> _decks = [];
  bool _isLoading = true;
  String? _previewingId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _isLoading = true);
    try {
      final list = await _service.fetchPublic(_kind);
      if (mounted) setState(() => _decks = list);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _share(String id, String title) async {
    final siteUrl = context
        .read<SettingsService>()
        .getSetting('site_url', 'https://worshiplyrics.me');
    final url = '$siteUrl/decks/$id';
    await Clipboard.setData(ClipboardData(text: url));
  }

  Future<void> _confirmDelete(Canvas c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: Text(c.kind == CanvasKind.hymn
            ? 'Delete this hymn?'
            : 'Delete this deck?'),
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
      await _service.delete(c.id);
    } catch (e) {
    }
  }

  Future<void> _duplicate(Canvas c) async {
    final auth = context.read<AuthService>();
    if (!auth.isAuthenticated) {
      context.go('/auth');
      return;
    }
    try {
      // Duplication preserves kind (project rule).
      await _service.duplicate(c, auth.userId);
    } catch (e) {
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = context.watch<AuthService>();

    return AppPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.slideshow_outlined,
                  size: 24, color: theme.colorScheme.onSurface),
              const SizedBox(width: 8),
              Text(
                'Slide Decks',
                style: theme.textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              // Decks / Hymns switch (web defaults to decks).
              SegmentedButton<CanvasKind>(
                segments: const [
                  ButtonSegment(
                      value: CanvasKind.deck, label: Text('Decks')),
                  ButtonSegment(
                      value: CanvasKind.hymn, label: Text('Hymns')),
                ],
                selected: {_kind},
                showSelectedIcon: false,
                onSelectionChanged: (s) {
                  setState(() {
                    _kind = s.first;
                    _previewingId = null;
                  });
                  _load();
                },
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: () => context.go('/canvases'),
                child: const Text('My Decks'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_isLoading)
            Text(
              'Loading…',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            )
          else if (_decks.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Center(
                  child: Text(
                    _kind == CanvasKind.hymn
                        ? 'No public hymns yet. Publish one from Drafts.'
                        : 'No public decks yet. Publish one from My Decks.',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
              ),
            )
          else
            LayoutBuilder(builder: (context, constraints) {
              final columns = (constraints.maxWidth / 380).floor().clamp(1, 3);
              final cardWidth =
                  (constraints.maxWidth - (columns - 1) * 16) / columns;
              return Wrap(
                spacing: 16,
                runSpacing: 16,
                children: [
                  for (final d in _decks)
                    SizedBox(
                      width: cardWidth,
                      child: _PublicDeckCard(
                        canvas: d,
                        previewing: _previewingId == d.id,
                        canManage: canManageCanvas(
                            auth.userId, d.userId, auth.isAdmin),
                        onPreview: () => setState(
                            () => _previewingId =
                                _previewingId == d.id ? null : d.id),
                        onClosePreview: () =>
                            setState(() => _previewingId = null),
                        onOpen: () => context.push('/decks/${d.id}'),
                        onEdit: () => context.go('/canvases?edit=${d.id}'),
                        onDelete: () => _confirmDelete(d),
                        onDuplicate: () => _duplicate(d),
                        onShare: () => _share(d.id, d.title),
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

class _PublicDeckCard extends StatelessWidget {
  const _PublicDeckCard({
    required this.canvas,
    required this.previewing,
    required this.canManage,
    required this.onPreview,
    required this.onClosePreview,
    required this.onOpen,
    required this.onEdit,
    required this.onDelete,
    required this.onDuplicate,
    required this.onShare,
  });

  final Canvas canvas;
  final bool previewing;
  final bool canManage;
  final VoidCallback onPreview;
  final VoidCallback onClosePreview;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onDuplicate;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final slides = canvas.slides;
    final count = slides.length;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ColoredBox(
              color: Colors.black,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (slides.isNotEmpty)
                    Center(child: CanvasSlideView(slide: slides.first)),
                  if (previewing && slides.isNotEmpty)
                    DeckPreviewOverlay(slides: slides, onClose: onClosePreview),
                  Positioned(
                    bottom: 4,
                    right: 4,
                    child: Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        '$count slide${count == 1 ? '' : 's'}',
                        style:
                            const TextStyle(color: Colors.white, fontSize: 11),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  onTap: onOpen,
                  child: Text(
                    canvas.title,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w500),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (canManage) ...[
                      FilledButton.tonalIcon(
                        onPressed: onEdit,
                        icon: const Icon(Icons.edit, size: 14),
                        label: const Text('Edit'),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                        ),
                      ),
                      TextButton(
                        onPressed: onDelete,
                        style: TextButton.styleFrom(
                          foregroundColor: theme.colorScheme.error,
                          visualDensity: VisualDensity.compact,
                        ),
                        child: const Icon(Icons.delete_outline, size: 16),
                      ),
                    ],
                    OutlinedButton.icon(
                      onPressed: onPreview,
                      icon: const Icon(Icons.play_arrow, size: 14),
                      label: const Text('Play'),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: onDuplicate,
                      icon: const Icon(Icons.copy_all, size: 14),
                      label: const Text('Duplicate'),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: onShare,
                      icon: Icon(Icons.share,
                          size: 14,
                          color: theme.colorScheme.onSurfaceVariant),
                      label: Text('Share',
                          style: TextStyle(
                              color: theme.colorScheme.onSurfaceVariant)),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
