import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/supabase_config.dart';
import '../../core/theme.dart';
import '../../core/transpose.dart';
import '../../core/utils.dart';
import '../../models/content_models.dart';
import '../../services/auth_service.dart';
import '../../services/content_services.dart';
import '../../services/platform_services.dart';
import 'chord_sheet_editor.dart';
import 'chord_sheet_view.dart';

/// Port of src/pages/Chords.tsx — chord sheet library with search,
/// grid/list views, and in-page viewer/editor states.
class ChordsPage extends StatefulWidget {
  const ChordsPage({super.key, this.slug});
  final String? slug;

  @override
  State<ChordsPage> createState() => _ChordsPageState();
}

class _ChordsPageState extends State<ChordsPage> {
  final _service = ChordsService();
  List<ChordSheet> _sheets = [];
  bool _loading = true;
  String _searchQuery = '';
  bool _gridView = false;
  ChordSheet? _viewing;
  ChordSheet? _editing;
  bool _isCreating = false;
  Set<String> _favorites = {};

  @override
  void initState() {
    super.initState();
    _loadAndFavorites();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final sheets = await _service.fetchAll();
      // Attach author display names.
      final userIds =
          sheets.map((s) => s.userId ?? '').where((s) => s.isNotEmpty).toSet();
      if (userIds.isNotEmpty && mounted) {
        final profiles =
            await context.read<ProfilesService>().byUserIds(userIds);
        for (final s in sheets) {
          s.userDisplayName = profiles[s.userId]?.displayName;
        }
      }
      if (mounted) {
        setState(() {
          _sheets = sheets;
          // Deep-link via /chord/:slug or /chords/:slug → open viewer.
          if (widget.slug != null && _viewing == null) {
            for (final s in sheets) {
              if (createSlug(s.title) == widget.slug) {
                _viewing = s;
                break;
              }
            }
          }
        });
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadFavorites() async {
    final auth = context.read<AuthService>();
    final user = auth.user;
    if (user == null) return;
    final favs =
        await FavoritesService().favoriteChordIds(user.id);
    if (mounted) setState(() => _favorites = favs);
  }

  Future<void> _loadAndFavorites() async {
    await _load();
    await _loadFavorites();
  }

  bool _canEdit(ChordSheet sheet) {
    final auth = context.read<AuthService>();
    final user = auth.user;
    return user != null && (sheet.userId == user.id || auth.hasAdminAccess);
  }

  List<ChordSheet> get _filtered {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return _sheets;
    return _sheets
        .where((s) =>
            s.title.toLowerCase().contains(q) ||
            (s.artist?.toLowerCase().contains(q) ?? false))
        .toList();
  }

  Future<void> _saveEditor(Map<String, dynamic> data) async {
    try {
      if (_editing != null) {
        await _service.update(_editing!.id, data);
      } else {
        final auth = context.read<AuthService>();
        await _service.create({...data, 'user_id': auth.user?.id});
      }
      setState(() {
        _editing = null;
        _viewing = null;
        _isCreating = false;
      });
      _load();
    } catch (e) {
    }
  }

  Future<void> _delete(ChordSheet sheet) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Chord Sheet'),
        content: Text(
            'Are you sure you want to delete "${sheet.title}"? This action cannot be undone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _service.delete(sheet.id);
    setState(() {
      _viewing = null;
    });
    _load();
  }

  Future<void> _toggleFavorite(ChordSheet sheet) async {
    final auth = context.read<AuthService>();
    final user = auth.user;
    if (user == null) return;
    final isFav = _favorites.contains(sheet.id);
    await FavoritesService()
        .toggleChordFavorite(user.id, sheet.id, isFav);
    _loadFavorites();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = context.watch<AuthService>();

    // Viewer state
    final viewing = _viewing;
    if (viewing != null) {
      return _ChordViewerState(
        sheet: viewing,
        onBack: () => setState(() => _viewing = null),
      );
    }

    // Editor state (create or edit)
    if (_isCreating || _editing != null) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ChordSheetEditor(
          chordSheet: _editing,
          onSave: _saveEditor,
          onCancel: () => setState(() {
            _editing = null;
            _isCreating = false;
          }),
        ),
      );
    }

    // List state
    final filtered = _filtered;
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1280),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Chord Sheets',
                            style: theme.textTheme.headlineMedium
                                ?.copyWith(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        Text(
                            'Discover, create, and manage your chord sheets for worship and Christian music.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  if (auth.isAuthenticated)
                    FilledButton.icon(
                      onPressed: () => setState(() => _isCreating = true),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Create New'),
                    ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Toggle View',
                    onPressed: () =>
                        setState(() => _gridView = !_gridView),
                    icon: Icon(_gridView
                        ? Icons.view_list_outlined
                        : Icons.grid_view_outlined),
                  ),
                ],
              ),
              const SizedBox(height: 32),
              // Search card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: TextField(
                    decoration: const InputDecoration(
                      hintText: 'Search by title or artist...',
                      prefixIcon: Icon(Icons.search, size: 20),
                    ),
                    onChanged: (v) => setState(() => _searchQuery = v),
                  ),
                ),
              ),
              const SizedBox(height: 32),
              // Body
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 64),
                  child: Center(child: Text('Loading chord sheets...')),
                )
              else if (filtered.isEmpty)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 64),
                    child: Column(
                      children: [
                        Icon(Icons.music_note,
                            size: 48,
                            color: theme.colorScheme.onSurfaceVariant),
                        const SizedBox(height: 16),
                        Text('No Chord Sheets Found',
                            style: theme.textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Text(
                            _sheets.isEmpty
                                ? "You haven't created any chord sheets yet."
                                : 'Try adjusting your search or filters.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant)),
                        if (auth.isAuthenticated) ...[
                          const SizedBox(height: 24),
                          FilledButton.icon(
                            onPressed: () => setState(() => _isCreating = true),
                            icon: const Icon(Icons.add, size: 18),
                            label: const Text('Create First Chord Sheet'),
                          ),
                        ],
                      ],
                    ),
                  ),
                )
              else
                _gridView
                    ? GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 320,
                          childAspectRatio: 0.85,
                          crossAxisSpacing: 24,
                          mainAxisSpacing: 24,
                        ),
                        itemCount: filtered.length,
                        itemBuilder: (context, index) => _SheetCard(
                          sheet: filtered[index],
                          isFavorite:
                              _favorites.contains(filtered[index].id),
                          canEdit: _canEdit(filtered[index]),
                          onView: () =>
                              setState(() => _viewing = filtered[index]),
                          onEdit: () =>
                              setState(() => _editing = filtered[index]),
                          onDelete: () => _delete(filtered[index]),
                          onFavorite: () => _toggleFavorite(filtered[index]),
                        ),
                      )
                    : Column(
                        children: [
                          for (final sheet in filtered)
                            Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                title: Text(sheet.title,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600)),
                                subtitle: Text(
                                    '${sheet.artist?.isNotEmpty == true ? 'by ${sheet.artist}' : ''}${sheet.userDisplayName != null ? ' · ${sheet.userDisplayName}' : ''} · Key: ${sheet.key}'),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: Icon(
                                        _favorites.contains(sheet.id)
                                            ? Icons.favorite
                                            : Icons.favorite_border,
                                        size: 20,
                                        color: _favorites.contains(sheet.id)
                                            ? theme.colorScheme.error
                                            : null,
                                      ),
                                      onPressed: () => _toggleFavorite(sheet),
                                    ),
                                    if (_canEdit(sheet))
                                      PopupMenuButton<String>(
                                        icon: const Icon(Icons.more_horiz),
                                        itemBuilder: (_) => [
                                          const PopupMenuItem(
                                              value: 'edit',
                                              child: Text('Edit')),
                                          PopupMenuItem(
                                            value: 'delete',
                                            child: Text('Delete',
                                                style: TextStyle(
                                                    color: theme
                                                        .colorScheme.error)),
                                          ),
                                        ],
                                        onSelected: (v) {
                                          if (v == 'edit') {
                                            setState(() => _editing = sheet);
                                          } else {
                                            _delete(sheet);
                                          }
                                        },
                                      ),
                                  ],
                                ),
                                onTap: () =>
                                    setState(() => _viewing = sheet),
                              ),
                            ),
                        ],
                      ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetCard extends StatelessWidget {
  const _SheetCard({
    required this.sheet,
    required this.isFavorite,
    required this.canEdit,
    required this.onView,
    required this.onEdit,
    required this.onDelete,
    required this.onFavorite,
  });

  final ChordSheet sheet;
  final bool isFavorite;
  final bool canEdit;
  final VoidCallback onView;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onFavorite;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: InkWell(
        onTap: onView,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(sheet.title,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w600)),
                        if (sheet.artist != null &&
                            sheet.artist!.isNotEmpty)
                          Text('by ${sheet.artist}',
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  Icon(
                    sheet.isPublic ? Icons.public : Icons.lock_outline,
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
              const Spacer(),
              Row(
                children: [
                  Icon(Icons.person_outline,
                      size: 16, color: theme.colorScheme.onSurfaceVariant),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(sheet.userDisplayName ?? 'Unknown',
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant)),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: Icon(isFavorite ? Icons.favorite : Icons.favorite_border,
                        size: 18,
                        color: isFavorite ? theme.colorScheme.error : null),
                    onPressed: onFavorite,
                  ),
                  if (canEdit)
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.more_horiz, size: 18),
                      itemBuilder: (_) => [
                        const PopupMenuItem(value: 'edit', child: Text('Edit')),
                        PopupMenuItem(
                          value: 'delete',
                          child:
                              Text('Delete', style: TextStyle(color: theme.colorScheme.error)),
                        ),
                      ],
                      onSelected: (v) => v == 'edit' ? onEdit() : onDelete(),
                    ),
                ],
              ),
              Wrap(
                spacing: 8,
                children: [
                  _Badge(label: 'Key: ${sheet.key}', filled: true),
                  if (sheet.tempo != null)
                    _Badge(label: '${sheet.tempo} BPM'),
                  if (sheet.timeSignature != null)
                    _Badge(label: sheet.timeSignature!, outlined: true),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, this.filled = false, this.outlined = false});
  final String label;
  final bool filled;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: filled ? theme.colorScheme.primary : Colors.transparent,
        border: Border.all(
            color: outlined || !filled
                ? theme.colorScheme.outline
                : Colors.transparent),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          color: filled
              ? theme.colorScheme.onPrimary
              : theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// In-page viewer — ChordSheetViewer.tsx with scale + transpose + share.
class _ChordViewerState extends StatefulWidget {
  const _ChordViewerState({required this.sheet, required this.onBack});
  final ChordSheet sheet;
  final VoidCallback onBack;

  @override
  State<_ChordViewerState> createState() => _ChordViewerStateState();
}

class _ChordViewerStateState extends State<_ChordViewerState> {
  double _scale = 1.0;
  late ChordSheet _sheet = widget.sheet;

  void _transpose(String newKey) {
    final transposedGroups = _sheet.groups.map((group) {
      return ChordGroup(
        id: group.id,
        name: group.name,
        bars: group.bars
            .map((bar) => ChordBar(
                  id: bar.id,
                  beats: transposeBeats(bar.beats, _sheet.key, newKey),
                  isRepeat: bar.isRepeat,
                  repeatCount: bar.repeatCount,
                ))
            .toList(),
      );
    }).toList();
    setState(() {
      _sheet = ChordSheet(
        id: _sheet.id,
        title: _sheet.title,
        key: newKey,
        groups: transposedGroups,
        tempo: _sheet.tempo,
        timeSignature: _sheet.timeSignature,
        artist: _sheet.artist,
        userId: _sheet.userId,
        isPublic: _sheet.isPublic,
        userDisplayName: _sheet.userDisplayName,
      );
    });
  }

  Future<void> _share() async {
    final url =
        '${SupabaseConfig.siteUrl}/chord/${createSlug(_sheet.title)}';
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Share'),
        content: SelectableText(url),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1024),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: widget.onBack,
                    icon: const Icon(Icons.arrow_back, size: 16),
                    label: const Text('Back'),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Decrease size',
                    onPressed: () => setState(() =>
                        _scale = (_scale - 0.1).clamp(0.5, 2.0)),
                    icon: const Icon(Icons.zoom_out, size: 18),
                  ),
                  Text('${(_scale * 100).round()}%',
                      style: theme.textTheme.bodySmall),
                  IconButton(
                    tooltip: 'Increase size',
                    onPressed: () => setState(() =>
                        _scale = (_scale + 0.1).clamp(0.5, 2.0)),
                    icon: const Icon(Icons.zoom_in, size: 18),
                  ),
                  IconButton(
                    tooltip: 'Share',
                    onPressed: _share,
                    icon: const Icon(Icons.share_outlined, size: 18),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              ChordSheetView(
                sheet: _sheet,
                currentKey: _sheet.key,
                onTranspose: _transpose,
                scale: _scale,
              ),
              const SizedBox(height: 48),
            ],
          ),
        ),
      ),
    );
  }
}
