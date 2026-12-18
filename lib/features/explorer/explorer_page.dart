import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/transpose.dart';
import '../../core/utils.dart';
import '../../models/content_models.dart';
import '../../services/auth_service.dart';
import '../../services/content_services.dart';
import '../../services/platform_services.dart';
import '../../widgets/app_page.dart';
import '../chords/chord_sheet_editor.dart';
import '../chords/chord_sheet_view.dart';

/// Port of src/pages/Explorer.tsx — chord sheet search/browse with in-page
/// viewer and editor states.
class ExplorerPage extends StatefulWidget {
  const ExplorerPage({super.key, this.searchQuery = ''});
  final String searchQuery;

  @override
  State<ExplorerPage> createState() => _ExplorerPageState();
}

class _ExplorerPageState extends State<ExplorerPage> {
  final _service = ChordsService();
  List<ChordSheet> _sheets = [];
  bool _loading = true;
  late String _query = widget.searchQuery;
  ChordSheet? _viewing;
  ChordSheet? _editing;
  bool _isCreating = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final sheets = await _service.fetchAll();
      final userIds =
          sheets.map((s) => s.userId ?? '').where((s) => s.isNotEmpty).toSet();
      if (userIds.isNotEmpty && mounted) {
        final profiles =
            await context.read<ProfilesService>().byUserIds(userIds);
        for (final s in sheets) {
          s.userDisplayName = profiles[s.userId]?.displayName;
        }
      }
      if (mounted) setState(() => _sheets = sheets);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<ChordSheet> get _filtered {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _sheets;
    return _sheets
        .where((s) =>
            s.title.toLowerCase().contains(q) ||
            (s.artist?.toLowerCase().contains(q) ?? false) ||
            s.key.toLowerCase().contains(q) ||
            (s.userDisplayName?.toLowerCase().contains(q) ?? false))
        .toList();
  }

  Future<void> _saveEditor(Map<String, dynamic> data) async {
    final auth = context.read<AuthService>();
    try {
      if (_editing != null) {
        await _service.update(_editing!.id, data);
      } else {
        await _service.create({...data, 'user_id': auth.user?.id});
      }
      setState(() {
        _editing = null;
        _isCreating = false;
        _viewing = null;
      });
      _load();
    } catch (e) {
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (_viewing != null) {
      return _ExplorerViewer(
        sheet: _viewing!,
        onBack: () => setState(() => _viewing = null),
      );
    }

    if (_isCreating || _editing != null) {
      return AppPage(
        showFooter: false,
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

    final filtered = _filtered;
    return AppPage(
      maxContentWidth: 1280,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Explorer',
              style: theme.textTheme.headlineMedium
                  ?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          TextField(
            decoration: const InputDecoration(
              hintText: 'Search by title, artist, key or author...',
              prefixIcon: Icon(Icons.search, size: 20),
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: 24),
          Text('Chord Sheets (${filtered.length})',
              style:
                  theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 16),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: Text('Loading...')),
            )
          else if (filtered.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: Text('No chord sheets found.')),
            )
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 340,
                childAspectRatio: 1.6,
                crossAxisSpacing: 16,
                mainAxisSpacing: 16,
              ),
              itemCount: filtered.length,
              itemBuilder: (context, index) {
                final sheet = filtered[index];
                return Card(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(() => _viewing = sheet),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(sheet.title,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.w600)),
                              ),
                              Icon(
                                sheet.isPublic
                                    ? Icons.public
                                    : Icons.lock_outline,
                                size: 16,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            [
                              if (sheet.artist != null &&
                                  sheet.artist!.isNotEmpty)
                                'by ${sheet.artist}',
                              if (sheet.userDisplayName != null)
                                sheet.userDisplayName!,
                            ].join(' · '),
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant),
                          ),
                          const Spacer(),
                          Wrap(
                            spacing: 8,
                            children: [
                              _Chip(label: 'Key: ${sheet.key}'),
                              if (sheet.tempo != null)
                                _Chip(label: '${sheet.tempo} BPM'),
                              if (sheet.timeSignature != null)
                                _Chip(label: sheet.timeSignature!),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outline),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(label, style: const TextStyle(fontSize: 11)),
    );
  }
}

class _ExplorerViewer extends StatefulWidget {
  const _ExplorerViewer({required this.sheet, required this.onBack});
  final ChordSheet sheet;
  final VoidCallback onBack;

  @override
  State<_ExplorerViewer> createState() => _ExplorerViewerState();
}

class _ExplorerViewerState extends State<_ExplorerViewer> {
  late ChordSheet _sheet = widget.sheet;

  void _transpose(String newKey) {
    final groups = _sheet.groups
        .map((g) => ChordGroup(
              id: g.id,
              name: g.name,
              bars: g.bars
                  .map((b) => ChordBar(
                        id: b.id,
                        beats: transposeBeats(b.beats, _sheet.key, newKey),
                        isRepeat: b.isRepeat,
                        repeatCount: b.repeatCount,
                      ))
                  .toList(),
            ))
        .toList();
    setState(() {
      _sheet = ChordSheet(
        id: _sheet.id,
        title: _sheet.title,
        key: newKey,
        groups: groups,
        tempo: _sheet.tempo,
        timeSignature: _sheet.timeSignature,
        artist: _sheet.artist,
        userId: _sheet.userId,
        isPublic: _sheet.isPublic,
        userDisplayName: _sheet.userDisplayName,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      showFooter: false,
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
            ],
          ),
          const SizedBox(height: 16),
          ChordSheetView(
            sheet: _sheet,
            currentKey: _sheet.key,
            onTranspose: _transpose,
          ),
          const SizedBox(height: 48),
        ],
      ),
    );
  }
}
