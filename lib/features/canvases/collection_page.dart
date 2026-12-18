import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/utils.dart';
import '../../models/canvas.dart';
import '../../models/content_models.dart';
import '../../services/auth_service.dart';
import '../../services/content_services.dart';
import '../../services/platform_services.dart';
import '../../state/slideshow_controller.dart';
import '../../widgets/app_page.dart';
import 'canvas_editor_page.dart';
import 'canvas_stage.dart';

/// Shared collection page for BOTH deck and hymn lists — port of the
/// `Canvases({kind})` list component in src/pages/Canvases.tsx (src/pages/
/// Hymns.tsx is just `<Canvases kind="hymn" />`).
///
/// Project rules honored here:
///  - one shared collection separated by `canvases.kind`; queries filter by
///    kind ([CanvasesService.fetchMine]/[CanvasesService.fetchPublic]);
///  - duplication preserves kind;
///  - [canManageCanvas] gates owner/admin Edit & Delete controls;
///  - hymn publication lists derive from `is_public` (Drafts/Public tabs);
///  - the SAME editor ([CanvasEditorPage]) is reused for both kinds.
class CollectionPage extends StatefulWidget {
  const CollectionPage({super.key, required this.kind, this.editId});

  final CanvasKind kind;

  /// Canvas id to open in the editor on load (?edit= query parameter).
  final String? editId;

  @override
  State<CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends State<CollectionPage> {
  final _service = CanvasesService();

  List<Canvas> _mine = [];
  List<Canvas> _public = [];
  bool _isLoadingMine = true;
  bool _isLoadingPublic = true;

  String _tab = 'public'; // 'public' | 'mine'
  Canvas? _editing;
  bool _creating = false;

  String _searchQuery = '';
  String _languageFilter = '';
  HymnSort _hymnSort = HymnSort.number;

  bool get _isHymn => widget.kind == CanvasKind.hymn;
  String get _baseRoute => _isHymn ? '/hymns' : '/canvases';

  @override
  void initState() {
    super.initState();
    _load();
    final editId = widget.editId;
    if (editId != null) _openRequestedEdit(editId);
  }

  @override
  void didUpdateWidget(CollectionPage old) {
    super.didUpdateWidget(old);
    if (old.editId != widget.editId &&
        widget.editId != null &&
        _editing == null &&
        !_creating) {
      _openRequestedEdit(widget.editId!);
    }
  }

  Future<void> _load() async {
    _loadMine();
    _loadPublic();
  }

  Future<void> _loadMine() async {
    final userId = context.read<AuthService>().userId;
    if (userId.isEmpty) {
      if (mounted) setState(() {
        _mine = [];
        _isLoadingMine = false;
      });
      return;
    }
    if (mounted) setState(() => _isLoadingMine = true);
    try {
      final list = await _service.fetchMine(widget.kind, userId);
      if (mounted) setState(() => _mine = list);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoadingMine = false);
    }
  }

  Future<void> _loadPublic() async {
    if (mounted) setState(() => _isLoadingPublic = true);
    try {
      final list = await _service.fetchPublic(widget.kind);
      if (mounted) setState(() => _public = list);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoadingPublic = false);
    }
  }

  /// ?edit=<id> deep link (web: usePublicCanvas + canManageCanvas check).
  Future<void> _openRequestedEdit(String id) async {
    try {
      final canvas = await _service.byId(id);
      if (!mounted || canvas == null) return;
      final auth = context.read<AuthService>();
      if (canvas.kind == widget.kind &&
          canManageCanvas(auth.userId, canvas.userId, auth.isAdmin)) {
        setState(() => _editing = canvas);
      }
    } catch (_) {
      // Non-fatal: stay on the list.
    }
  }

  void _closeEditor() {
    setState(() {
      _editing = null;
      _creating = false;
    });
    _load();
    // Clear the ?edit= query parameter (web: setSearchParams({}, replace)).
    final routeEdit =
        GoRouterState.of(context).uri.queryParameters['edit'];
    if (routeEdit != null) context.go(_baseRoute);
  }

  // -------------------------------------------------------------------------
  // Card actions
  // -------------------------------------------------------------------------

  void _edit(Canvas c) => setState(() => _editing = c);

  Future<void> _queue(Canvas c) async {
    final auth = context.read<AuthService>();
    if (!auth.isAuthenticated) {
      context.go('/auth');
      return;
    }
    await context.read<SlideshowController>().addCanvasToSlideshow(c);
  }

  /// "Play now" — mirrors playCanvasNow/canvasToLyric: each slide becomes a
  /// `__CANVAS_SLIDE__` section so the presentation renders slides visually.
  /// (SlideshowController keeps its own copy private; this builds the same
  /// PresentationEntry locally.)
  void _playNow(Canvas c) {
    final slides = c.slides;
    final lyric = Lyric(
      id: c.id,
      title: c.title.isEmpty
          ? (_isHymn ? 'Untitled Hymn' : 'Untitled Deck')
          : c.title,
      artist: 'Deck',
      sections: [
        for (var i = 0; i < slides.length; i++)
          LyricSection(
              id: slides[i].id, name: 'Slide ${i + 1}', content: '__CANVAS_SLIDE__'),
      ],
      isPublic: false,
      userId: c.userId,
      language: 'English',
      createdAt: c.createdAt,
      updatedAt: c.updatedAt,
    );
    context.read<SlideshowController>().playNow([
      PresentationEntry(queueItemId: c.id, lyric: lyric, canvas: c),
    ]);
  }

  Future<void> _share(Canvas c) async {
    final siteUrl = context
        .read<SettingsService>()
        .getSetting('site_url', 'https://worshiplyrics.me');
    final url = '$siteUrl/decks/${c.id}';
    await Clipboard.setData(ClipboardData(text: url));
  }

  Future<void> _confirmDelete(Canvas c) async {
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
      await _service.delete(c.id);
      _load();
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
      await _service.duplicate(c, auth.userId);
    } catch (e) {
    }
  }

  // -------------------------------------------------------------------------
  // Hymn filtering (shared helpers from core/utils.dart)
  // -------------------------------------------------------------------------

  List<_HymnCanvasEntry> _hymnEntries(List<Canvas> items) =>
      [for (final c in items) _HymnCanvasEntry(c)];

  List<Canvas> _filteredMine() {
    if (!_isHymn) return _mine;
    return sortHymns(
      filterHymns<_HymnCanvasEntry>(
        _hymnEntries(_mine),
        state: 'draft',
        query: _searchQuery,
        language: _languageFilter.isEmpty ? null : _languageFilter,
      ),
      _hymnSort,
    ).map((e) => e.canvas).toList();
  }

  List<Canvas> _filteredPublic() {
    if (!_isHymn) return _public;
    return sortHymns(
      filterHymns<_HymnCanvasEntry>(
        _hymnEntries(_public),
        state: 'public',
        query: _searchQuery,
        language: _languageFilter.isEmpty ? null : _languageFilter,
      ),
      _hymnSort,
    ).map((e) => e.canvas).toList();
  }

  // -------------------------------------------------------------------------
  // Build
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();

    // The editor replaces the list while open (web parity) and sets
    // EditorChromeController.editorOpen itself.
    if (_editing != null || _creating) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: CanvasEditorPage(
          kind: widget.kind,
          initial: _editing,
          onClose: _closeEditor,
        ),
      );
    }

    // Decks require sign-in (web: sign-in card); hymns are browsable.
    if (!auth.isAuthenticated && !_isHymn) {
      final theme = Theme.of(context);
      return AppPage(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              children: [
                Text(
                  'Please sign in to create decks.',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => context.go('/auth'),
                  child: const Text('Sign in'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return AppPage(child: _buildListContent(auth));
  }

  Widget _buildListContent(AuthService auth) {
    final theme = Theme.of(context);
    final showMineTab = !_isHymn || auth.isAuthenticated;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header: tabs + actions.
        Row(
          children: [
            _TabButton(
              label: 'Public ${_isHymn ? 'Hymns' : 'Decks'}',
              active: _tab == 'public',
              onTap: () => setState(() => _tab = 'public'),
            ),
            if (showMineTab) ...[
              const SizedBox(width: 8),
              _TabButton(
                label: _isHymn ? 'Drafts' : 'My Decks',
                active: _tab == 'mine',
                onTap: () => setState(() => _tab = 'mine'),
              ),
            ],
            const Spacer(),
            if (!_isHymn) ...[
              OutlinedButton(
                onPressed: () => context.go('/decks'),
                child: const Text('Browse all'),
              ),
              const SizedBox(width: 8),
            ],
            FilledButton.icon(
              onPressed: () {
                if (auth.isAuthenticated) {
                  setState(() => _creating = true);
                } else {
                  context.go('/auth');
                }
              },
              icon: const Icon(Icons.add, size: 16),
              label: Text('New ${_isHymn ? 'Hymn' : 'Deck'}'),
            ),
          ],
        ),
        if (_isHymn) ...[
          const SizedBox(height: 12),
          TextField(
            decoration: const InputDecoration(
              hintText: 'Search hymns by number or title…',
              prefixIcon: Icon(Icons.search, size: 20),
            ),
            onChanged: (v) => setState(() => _searchQuery = v),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _FilterChip(
                label: 'All',
                active: _languageFilter.isEmpty,
                onTap: () => setState(() => _languageFilter = ''),
              ),
              for (final lang in lyricsLanguages)
                _FilterChip(
                  label: lang,
                  active: _languageFilter == lang,
                  onTap: () => setState(
                      () => _languageFilter = _languageFilter == lang ? '' : lang),
                ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Sort',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      border: Border.all(color: theme.colorScheme.outline),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<HymnSort>(
                        isDense: true,
                        value: _hymnSort,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.onSurface),
                        items: [
                          for (final s in hymnSorts)
                            DropdownMenuItem(value: s.value, child: Text(s.label)),
                        ],
                        onChanged: (v) =>
                            setState(() => _hymnSort = v ?? HymnSort.number),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        if (_tab == 'mine' && showMineTab)
          _buildGrid(
            items: _filteredMine(),
            isLoading: _isLoadingMine,
            emptyText: _isHymn
                ? (_searchQuery.trim().isNotEmpty
                    ? 'No matching drafts.'
                    : 'No draft hymns yet.')
                : 'No decks yet.',
            isPublicTab: false,
          )
        else
          _buildGrid(
            items: _filteredPublic(),
            isLoading: _isLoadingPublic,
            emptyText: _isHymn && _searchQuery.trim().isNotEmpty
                ? 'No matching hymns.'
                : 'No public ${_isHymn ? 'hymns' : 'decks'} yet.',
            isPublicTab: true,
          ),
      ],
    );
  }

  /// Responsive card grid (web: grid-cols-1 sm:2 lg:3).
  Widget _buildGrid({
    required List<Canvas> items,
    required bool isLoading,
    required String emptyText,
    required bool isPublicTab,
  }) {
    final auth = context.watch<AuthService>();
    if (isLoading) {
      return Text(
        'Loading…',
        style: Theme.of(context)
            .textTheme
            .bodyMedium
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      );
    }
    if (items.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Center(
            child: Text(
              emptyText,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
        ),
      );
    }
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      final columns = (width / 380).floor().clamp(1, 3);
      final cardWidth = (width - (columns - 1) * 16) / columns;
      return Wrap(
        spacing: 16,
        runSpacing: 16,
        children: [
          for (final c in items)
            SizedBox(
              width: cardWidth,
              child: _CollectionCard(
                canvas: c,
                isHymn: _isHymn,
                isPublicTab: isPublicTab,
                canManage: canManageCanvas(
                    auth.userId, c.userId, auth.isAdmin),
                onEdit: () => _edit(c),
                onQueue: () => _queue(c),
                onPlay: () => _playNow(c),
                onShare: () => _share(c),
                onDelete: () => _confirmDelete(c),
                onDuplicate: () => _duplicate(c),
                onOpen: () => context.push('/decks/${c.id}'),
              ),
            ),
        ],
      );
    });
  }
}

/// HymnEntry adapter so [Canvas] rows can use the shared hymn helpers
/// (filterHymns/sortHymns/formatHymnTitle/nextHymnNumber).
class _HymnCanvasEntry extends HymnEntry {
  _HymnCanvasEntry(this.canvas)
      : super(
          title: canvas.title,
          hymnNumber: canvas.hymnNumber,
          isPublic: canvas.isPublic,
          language: canvas.language,
          updatedAt: canvas.updatedAt?.toIso8601String(),
        );

  final Canvas canvas;
}

class _TabButton extends StatelessWidget {
  const _TabButton({required this.label, required this.active, required this.onTap});
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: active
              ? theme.colorScheme.secondary
              : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            color: active
                ? theme.colorScheme.onSecondary
                : theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.active, required this.onTap});
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return active
        ? FilledButton(
            onPressed: onTap,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            ),
            child: Text(label),
          )
        : OutlinedButton(
            onPressed: onTap,
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            ),
            child: Text(label),
          );
  }
}

/// One deck/hymn card — port of the list cards in Canvases.tsx.
class _CollectionCard extends StatelessWidget {
  const _CollectionCard({
    required this.canvas,
    required this.isHymn,
    required this.isPublicTab,
    required this.canManage,
    required this.onEdit,
    required this.onQueue,
    required this.onPlay,
    required this.onShare,
    required this.onDelete,
    required this.onDuplicate,
    required this.onOpen,
  });

  final Canvas canvas;
  final bool isHymn;
  final bool isPublicTab;
  final bool canManage;
  final VoidCallback onEdit;
  final VoidCallback onQueue;
  final VoidCallback onPlay;
  final VoidCallback onShare;
  final VoidCallback onDelete;
  final VoidCallback onDuplicate;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final slides = canvas.slides;
    final count = slides.length;
    final title =
        isHymn ? formatHymnTitle(_HymnCanvasEntry(canvas)) : canvas.title;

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
                    CanvasSlideView(slide: slides.first)
                  else
                    const Center(
                      child: Icon(Icons.slideshow_outlined,
                          color: Colors.white24, size: 40),
                    ),
                  if (!isPublicTab)
                    Positioned(
                      top: 4,
                      left: 4,
                      child: _Badge(
                        label: canvas.isPublic
                            ? 'Public'
                            : (isHymn ? 'Draft' : 'Private'),
                        color: canvas.isPublic
                            ? const Color(0xFF059669) // emerald-600
                            : Colors.black54,
                      ),
                    ),
                  Positioned(
                    bottom: 4,
                    right: 4,
                    child: _Badge(
                      label: '$count slide${count == 1 ? '' : 's'}',
                      color: Colors.black54,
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
                  onTap: isPublicTab ? onOpen : null,
                  child: Text(
                    title,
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
                      _CardButton(
                        label: 'Edit',
                        icon: Icons.edit,
                        style: _CardButtonStyle.secondary,
                        onPressed: onEdit,
                      ),
                      _CardButton(
                        label: 'Delete',
                        icon: Icons.delete_outline,
                        style: _CardButtonStyle.ghost,
                        onPressed: onDelete,
                      ),
                    ],
                    if (!isPublicTab) ...[
                      _CardButton(
                        label: 'Queue',
                        icon: Icons.add,
                        style: _CardButtonStyle.primary,
                        onPressed: onQueue,
                      ),
                      _CardButton(
                        label: 'Play',
                        icon: Icons.play_arrow,
                        style: _CardButtonStyle.outline,
                        onPressed: onPlay,
                      ),
                      if (canvas.isPublic)
                        _CardButton(
                          label: 'Share',
                          icon: Icons.share,
                          style: _CardButtonStyle.ghost,
                          onPressed: onShare,
                        ),
                    ] else ...[
                      _CardButton(
                        label: 'Play',
                        icon: Icons.play_arrow,
                        style: _CardButtonStyle.outline,
                        onPressed: onPlay,
                      ),
                      _CardButton(
                        label: 'Queue',
                        icon: Icons.add,
                        style: _CardButtonStyle.primary,
                        onPressed: onQueue,
                      ),
                      _CardButton(
                        label: 'Duplicate',
                        icon: Icons.copy_all,
                        style: _CardButtonStyle.outline,
                        onPressed: onDuplicate,
                      ),
                      _CardButton(
                        label: 'Share',
                        icon: Icons.share,
                        style: _CardButtonStyle.ghost,
                        onPressed: onShare,
                      ),
                    ],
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

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: const TextStyle(color: Colors.white, fontSize: 11),
      ),
    );
  }
}

enum _CardButtonStyle { primary, secondary, outline, ghost }

class _CardButton extends StatelessWidget {
  const _CardButton({
    required this.label,
    required this.icon,
    required this.style,
    required this.onPressed,
  });
  final String label;
  final IconData icon;
  final _CardButtonStyle style;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final padding = style == _CardButtonStyle.ghost
        ? null
        : const EdgeInsets.symmetric(horizontal: 8, vertical: 4);
    switch (style) {
      case _CardButtonStyle.primary:
        return FilledButton.icon(
          onPressed: onPressed,
          icon: Icon(icon, size: 14),
          label: Text(label),
          style: FilledButton.styleFrom(
            padding: padding ?? EdgeInsets.zero,
            visualDensity: VisualDensity.compact,
          ),
        );
      case _CardButtonStyle.secondary:
        return FilledButton.tonalIcon(
          onPressed: onPressed,
          icon: Icon(icon, size: 14),
          label: Text(label),
          style: FilledButton.styleFrom(
            padding: padding ?? EdgeInsets.zero,
            visualDensity: VisualDensity.compact,
          ),
        );
      case _CardButtonStyle.outline:
        return OutlinedButton.icon(
          onPressed: onPressed,
          icon: Icon(icon, size: 14),
          label: Text(label),
          style: OutlinedButton.styleFrom(
            padding: padding ?? EdgeInsets.zero,
            visualDensity: VisualDensity.compact,
          ),
        );
      case _CardButtonStyle.ghost:
        return TextButton.icon(
          onPressed: onPressed,
          icon: Icon(icon, size: 14, color: theme.colorScheme.onSurfaceVariant),
          label: Text(label),
          style: TextButton.styleFrom(
            foregroundColor: theme.colorScheme.onSurfaceVariant,
            visualDensity: VisualDensity.compact,
          ),
        );
    }
  }
}
