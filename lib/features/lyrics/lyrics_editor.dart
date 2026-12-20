import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../core/utils.dart';
import '../../models/content_models.dart';
import '../../services/content_services.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../services/image_cache.dart';

/// Port of src/components/LyricsEditor.tsx — the shared lyric creation /
/// editing form, including the ordered first-lyric tutorial (project rule:
/// saving cannot bypass the guide).
class LyricsEditor extends StatefulWidget {
  const LyricsEditor({
    super.key,
    this.lyrics,
    required this.onSave,
    required this.onCancel,
    this.requireTutorial = false,
  });

  final Lyric? lyrics;
  final VoidCallback onSave;
  final VoidCallback onCancel;
  final bool requireTutorial;

  @override
  State<LyricsEditor> createState() => _LyricsEditorState();
}

class _LyricsEditorState extends State<LyricsEditor> {
  final _service = LyricsService();
  final _uuid = const Uuid();

  late final TextEditingController _title;
  late final TextEditingController _artist;
  late final TextEditingController _youtube;
  late final TextEditingController _background;
  late final TextEditingController _customLanguage;
  late final List<_SectionDraft> _sections;

  String _language = 'English';
  bool _isPublic = true;
  bool _saving = false;
  int _tutorialStep = 0;

  bool get _tutorial => widget.requireTutorial && widget.lyrics == null;

  @override
  void initState() {
    super.initState();
    final l = widget.lyrics;
    _title = TextEditingController(text: l?.title ?? '');
    _artist = TextEditingController(text: l?.artist ?? '');
    _youtube = TextEditingController(text: l?.youtubeUrl ?? '');
    _background = TextEditingController(text: l?.backgroundUrl ?? '');
    final existingCustom = l != null &&
            l.language.isNotEmpty &&
            !lyricsLanguages.contains(l.language)
        ? l.language
        : '';
    _customLanguage = TextEditingController(text: existingCustom);
    _language = l != null &&
            l.language.isNotEmpty &&
            !lyricsLanguages.contains(l.language)
        ? 'Others'
        : (l?.language ?? 'English');
    _isPublic = l?.isPublic ?? true;
    _sections = [
      for (final s in (l?.sections ?? <LyricSection>[]))
        _SectionDraft(
            id: _uuid.v4(), name: s.name, controller: TextEditingController(text: s.content)),
    ];
  }

  @override
  void dispose() {
    _title.dispose();
    _artist.dispose();
    _youtube.dispose();
    _background.dispose();
    _customLanguage.dispose();
    for (final s in _sections) {
      s.controller.dispose();
    }
    super.dispose();
  }

  String get _resolvedLanguage =>
      resolveLyricLanguage(_language, _customLanguage.text);

  FirstLyricForm get _tutorialForm => FirstLyricForm(
        title: _title.text,
        language: _resolvedLanguage,
        sectionContents: _sections.map((s) => s.controller.text).toList(),
      );

  void _addSection() {
    setState(() {
      _sections.add(_SectionDraft(
        id: _uuid.v4(),
        name: 'Verse 1',
        controller: TextEditingController(),
      ));
    });
  }

  void _duplicateSection(int index) {
    final s = _sections[index];
    setState(() {
      _sections.insert(
        index + 1,
        _SectionDraft(
          id: _uuid.v4(),
          name: s.name,
          controller: TextEditingController(text: s.controller.text),
        ),
      );
    });
  }

  void _removeSection(int index) {
    setState(() {
      _sections[index].controller.dispose();
      _sections.removeAt(index);
    });
  }

  void _moveSection(int oldIndex, int newIndex) {
    setState(() {
      final s = _sections.removeAt(oldIndex);
      _sections.insert(newIndex, s);
    });
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty || _resolvedLanguage.isEmpty) return;
    if (_tutorial && !canSaveFirstLyric(_tutorialStep, _tutorialForm)) return;
    setState(() => _saving = true);
    try {
      final data = {
        'title': _title.text.trim(),
        'artist': _artist.text.trim().isEmpty ? null : _artist.text.trim(),
        'youtube_url':
            _youtube.text.trim().isEmpty ? null : _youtube.text.trim(),
        'background_url':
            _background.text.trim().isEmpty ? null : _background.text.trim(),
        'language': _resolvedLanguage,
        'is_public': _isPublic,
        'sections': [
          for (final s in _sections)
            {'id': s.id, 'name': s.name, 'content': s.controller.text},
        ],
      };
      if (widget.lyrics != null) {
        await _service.update(widget.lyrics!.id, data);
      } else {
        await _service.create(data);
      }
      widget.onSave();
    } catch (e) {
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _labeled(String label, Widget child) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 4),
        child,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_tutorial)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: widget.onCancel,
              icon: const Icon(Icons.arrow_back, size: 16),
              label: const Text('Back'),
            ),
          ),
        if (!_tutorial) const SizedBox(height: 16),
        if (_tutorial) _buildTutorialGuide(),
        if (_tutorial && (_tutorialStep == 2 || _tutorialStep == 3))
          // Project rule: focus steps hide the basic-info card.
          const SizedBox.shrink()
        else
          _buildBasicInfoCard(theme),
        const SizedBox(height: 16),
        _buildSectionsCard(theme),
        const SizedBox(height: 16),
        if (_tutorial && _tutorialStep == 5) _buildReview(theme),
        const SizedBox(height: 16),
        Row(
          children: [
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.save_outlined, size: 18),
              label: Text(_saving
                  ? 'Saving...'
                  : (widget.lyrics != null ? 'Save Changes' : 'Create Lyrics')),
            ),
          ],
        ),
        const SizedBox(height: 48),
      ],
    );
  }

  Widget _buildTutorialGuide() {
    final theme = Theme.of(context);
    final step = firstLyricSteps[_tutorialStep];
    final canAdvance = canAdvanceFirstLyricStep(_tutorialStep, _tutorialForm);
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.colorScheme.onSurface.withOpacity(0.04),
        border: Border(
            left: BorderSide(color: theme.colorScheme.primary, width: 4)),
        borderRadius: const BorderRadius.horizontal(right: Radius.circular(8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Your first lyric · Step ${_tutorialStep + 1} of ${firstLyricSteps.length}',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 0; i < firstLyricSteps.length; i++)
                Expanded(
                  child: Container(
                    height: 4,
                    margin: const EdgeInsets.only(right: 4),
                    decoration: BoxDecoration(
                      color: i <= _tutorialStep
                          ? theme.colorScheme.primary
                          : theme.colorScheme.outline,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(step.title,
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(step.description,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 12),
          Row(
            children: [
              if (_tutorialStep > 0)
                OutlinedButton(
                  onPressed: () =>
                      setState(() => _tutorialStep--),
                  child: const Text('Previous'),
                ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _tutorialStep < firstLyricSteps.length - 1 && canAdvance
                    ? () => setState(() => _tutorialStep++)
                    : null,
                child: const Text('Next'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBasicInfoCard(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _labeled('Title', TextField(
                controller: _title,
                decoration: const InputDecoration(hintText: 'Song title'))),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _labeled(
                    'Language',
                    DropdownButtonFormField<String>(
                      initialValue: _language,
                      items: [
                        for (final lang in lyricsLanguages)
                          DropdownMenuItem(value: lang, child: Text(lang)),
                      ],
                      onChanged: (v) =>
                          setState(() => _language = v ?? 'English'),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _labeled(
                    'Artist (optional)',
                    TextField(controller: _artist),
                  ),
                ),
              ],
            ),
            if (_language == 'Others') ...[
              const SizedBox(height: 16),
              _labeled(
                'Language name',
                TextField(
                  controller: _customLanguage,
                  decoration:
                      const InputDecoration(hintText: 'e.g. Korean'),
                ),
              ),
            ],
            const SizedBox(height: 16),
            _labeled(
              'YouTube link (optional)',
              TextField(
                  controller: _youtube,
                  decoration:
                      const InputDecoration(hintText: 'https://youtube.com/...')),
            ),
            const SizedBox(height: 16),
            _labeled(
              'Slideshow background URL (optional)',
              TextField(
                  controller: _background,
                  decoration:
                      const InputDecoration(hintText: 'Image or video URL')),
            ),
            if (_background.text.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              _BackgroundPreview(url: _background.text.trim()),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Switch(
                  value: _isPublic,
                  onChanged: (v) => setState(() => _isPublic = v),
                ),
                const SizedBox(width: 8),
                const Text('Make lyrics public'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionsCard(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('Sections',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600)),
                const Spacer(),
                OutlinedButton.icon(
                  onPressed: _addSection,
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Add New Verse'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_sections.isEmpty)
              Text('No sections yet.',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant))
            else
              ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                itemCount: _sections.length,
                onReorder: _moveSection,
                itemBuilder: (context, index) {
                  final s = _sections[index];
                  return Card(
                    key: ValueKey(s.id),
                    margin: const EdgeInsets.only(bottom: 12),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              ReorderableDragStartListener(
                                index: index,
                                child: Icon(Icons.drag_handle,
                                    size: 18,
                                    color: theme.colorScheme.onSurfaceVariant),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  initialValue: lyricsSectionNames.contains(s.name)
                                      ? s.name
                                      : null,
                                  items: [
                                    for (final name in lyricsSectionNames)
                                      DropdownMenuItem(
                                          value: name, child: Text(name)),
                                    if (!lyricsSectionNames.contains(s.name))
                                      DropdownMenuItem(
                                          value: s.name, child: Text(s.name)),
                                  ],
                                  onChanged: (v) =>
                                      setState(() => s.name = v ?? s.name),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Duplicate',
                                icon: const Icon(Icons.copy_outlined, size: 16),
                                onPressed: () => _duplicateSection(index),
                              ),
                              IconButton(
                                tooltip: 'Remove',
                                icon: Icon(Icons.delete_outline,
                                    size: 16, color: theme.colorScheme.error),
                                onPressed: () => _removeSection(index),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: s.controller,
                            maxLines: 5,
                            decoration: const InputDecoration(
                                hintText: 'Enter the words...'),
                            onChanged: (_) => setState(() {}),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildReview(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Review',
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Text('${_title.text.trim()} · $_resolvedLanguage'),
            for (final s in _sections) ...[
              const SizedBox(height: 8),
              Text(s.name,
                  style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.primary)),
              Text(s.controller.text),
            ],
          ],
        ),
      ),
    );
  }
}

class _SectionDraft {
  _SectionDraft(
      {required this.id, required this.name, required this.controller});
  final String id;
  String name;
  final TextEditingController controller;
}

class _BackgroundPreview extends StatelessWidget {
  const _BackgroundPreview({required this.url});
  final String url;

  @override
  Widget build(BuildContext context) {
    final yt = RegExp(r'(?:youtube\.com\/(?:watch\?v=|embed\/|shorts\/)|youtu\.be\/)([A-Za-z0-9_-]{11})')
        .firstMatch(url);
    if (yt != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: CachedNetworkImage(
          cacheManager: AppImageCache.instance,
          imageUrl: 'https://img.youtube.com/vi/${yt[1]}/hqdefault.jpg',
          height: 128,
          fit: BoxFit.cover,
          errorWidget: (_, _, _) => const SizedBox.shrink(),
        ),
      );
    }
    if (url.matchAsPrefix('http') != null &&
        (url.endsWith('.mp4') || url.endsWith('.webm') || url.endsWith('.mov'))) {
      return Container(
        height: 128,
        color: Colors.black12,
        child: const Center(child: Icon(Icons.movie_outlined)),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: CachedNetworkImage(
        cacheManager: AppImageCache.instance,
        imageUrl: url,
        height: 128,
        fit: BoxFit.cover,
        errorWidget: (_, _, _) => const SizedBox.shrink(),
      ),
    );
  }
}
