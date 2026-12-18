import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../models/content_models.dart';
import 'chord_sheet_view.dart';

/// Port of src/components/ChordSheetEditor.tsx — full chord sheet editor:
/// metadata, groups (add/rename/duplicate/remove/reorder), bars (add/remove,
/// repeat bars), beat chord picker with the common chords palette, and
/// time-signature-aware beat resizing.
class ChordSheetEditor extends StatefulWidget {
  const ChordSheetEditor({
    super.key,
    this.chordSheet,
    required this.onSave,
    required this.onCancel,
  });

  final ChordSheet? chordSheet;
  final void Function(Map<String, dynamic> data) onSave;
  final VoidCallback onCancel;

  @override
  State<ChordSheetEditor> createState() => _ChordSheetEditorState();
}

class _ChordSheetEditorState extends State<ChordSheetEditor> {
  final _uuid = const Uuid();

  late final TextEditingController _title;
  late final TextEditingController _artist;
  late final TextEditingController _tempo;
  late String _key;
  late String _timeSignature;
  late List<ChordGroup> _content;

  @override
  void initState() {
    super.initState();
    final s = widget.chordSheet;
    _title = TextEditingController(text: s?.title ?? '');
    _artist = TextEditingController(text: s?.artist ?? '');
    _tempo = TextEditingController(text: s?.tempo?.toString() ?? '');
    _key = s?.key ?? 'C';
    _timeSignature = s?.timeSignature ?? '4/4';
    if (s != null && s.groups.isNotEmpty) {
      _content = s.groups;
    } else {
      _content = [
        ChordGroup(
          id: _uuid.v4(),
          name: 'Verse',
          bars: [
            for (var i = 0; i < 8; i++)
              ChordBar(
                  id: '${_uuid.v4()}-$i',
                  beats: List.filled(getBeatsPerBar('4/4'), '')),
          ],
        ),
      ];
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _artist.dispose();
    _tempo.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------
  // Time signature change → resize all bars (project behavior: repeat bars
  // are left untouched).
  // ---------------------------------------------------------------------
  void _changeTimeSignature(String newTs) {
    setState(() {
      _timeSignature = newTs;
      final beatsPerBar = getBeatsPerBar(newTs);
      _content = _content
          .map((g) => ChordGroup(
                id: g.id,
                name: g.name,
                bars: g.bars.map((bar) {
                  if (bar.isRepeat) return bar;
                  final beats = List<String>.of(bar.beats);
                  if (beats.length > beatsPerBar) {
                    return ChordBar(
                        id: bar.id,
                        beats: beats.sublist(0, beatsPerBar),
                        isRepeat: bar.isRepeat,
                        repeatCount: bar.repeatCount);
                  }
                  while (beats.length < beatsPerBar) {
                    beats.add('');
                  }
                  return ChordBar(
                      id: bar.id,
                      beats: beats,
                      isRepeat: bar.isRepeat,
                      repeatCount: bar.repeatCount);
                }).toList(),
              ))
          .toList();
    });
  }

  void _addGroup() {
    final beatsPerBar = getBeatsPerBar(_timeSignature);
    setState(() {
      _content.add(ChordGroup(
        id: _uuid.v4(),
        name: 'Verse',
        bars: [
          ChordBar(
              id: _uuid.v4(), beats: List.filled(beatsPerBar, '')),
        ],
      ));
    });
  }

  void _removeGroup(String groupId) {
    setState(() => _content.removeWhere((g) => g.id == groupId));
  }

  void _duplicateGroup(String groupId) {
    final index = _content.indexWhere((g) => g.id == groupId);
    if (index == -1) return;
    final g = _content[index];
    setState(() {
      _content.insert(
        index + 1,
        ChordGroup(
          id: _uuid.v4(),
          name: g.name,
          bars: [
            for (final bar in g.bars)
              ChordBar(
                id: _uuid.v4(),
                beats: List<String>.of(bar.beats),
                isRepeat: bar.isRepeat,
                repeatCount: bar.repeatCount,
              ),
          ],
        ),
      );
    });
  }

  void _moveGroup(int index, int newIndex) {
    setState(() {
      final g = _content.removeAt(index);
      _content.insert(newIndex, g);
    });
  }

  void _addBar(String groupId) {
    final beatsPerBar = getBeatsPerBar(_timeSignature);
    setState(() {
      final g = _content.firstWhere((g) => g.id == groupId);
      g.bars.add(ChordBar(id: _uuid.v4(), beats: List.filled(beatsPerBar, '')));
    });
  }

  void _addOrIncrementRepeat(String groupId) {
    final beatsPerBar = getBeatsPerBar(_timeSignature);
    setState(() {
      final g = _content.firstWhere((g) => g.id == groupId);
      final lastRepeat =
          g.bars.isNotEmpty && g.bars.last.isRepeat ? g.bars.last : null;
      if (lastRepeat != null) {
        lastRepeat.repeatCount = (lastRepeat.repeatCount ?? 1) + 1;
      } else {
        g.bars.add(ChordBar(
          id: _uuid.v4(),
          beats: List.filled(beatsPerBar, ''),
          isRepeat: true,
          repeatCount: 1,
        ));
      }
    });
  }

  void _removeBar(String groupId, String barId) {
    setState(() {
      final g = _content.firstWhere((g) => g.id == groupId);
      g.bars.removeWhere((b) => b.id == barId);
    });
  }

  void _openChordDialog(String groupId, String barId, int beatIndex) {
    final g = _content.firstWhere((g) => g.id == groupId);
    final bar = g.bars.firstWhere((b) => b.id == barId);
    final custom = TextEditingController(text: bar.beats[beatIndex]);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Choose chord'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final chord in commonChords)
                    ActionChip(
                      label: Text(formatChordSymbol(chord),
                          style: const TextStyle(fontSize: 12)),
                      onPressed: () {
                        _setBeat(groupId, barId, beatIndex, chord);
                        Navigator.pop(ctx);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: custom,
                      decoration:
                          const InputDecoration(hintText: 'Custom chord...'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () {
                      _setBeat(
                          groupId, barId, beatIndex, custom.text.trim());
                      Navigator.pop(ctx);
                    },
                    child: const Text('Set'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () {
                  _setBeat(groupId, barId, beatIndex, '');
                  Navigator.pop(ctx);
                },
                child: const Text('Clear beat'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _setBeat(String groupId, String barId, int beatIndex, String chord) {
    setState(() {
      final g = _content.firstWhere((g) => g.id == groupId);
      final bar = g.bars.firstWhere((b) => b.id == barId);
      while (bar.beats.length <= beatIndex) {
        bar.beats.add('');
      }
      bar.beats[beatIndex] = chord;
    });
  }

  void _save() {
    if (_title.text.trim().isEmpty) {
      // Notifications removed app-wide; validation stays silent.
      return;
    }
    widget.onSave({
      'title': _title.text.trim(),
      'artist': _artist.text.trim().isEmpty ? null : _artist.text.trim(),
      'tempo': int.tryParse(_tempo.text.trim()),
      'key': _key,
      'time_signature': _timeSignature,
      'groups': _content.map((g) => g.toJson()).toList(),
      'is_public': true,
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final beatsPerBar = getBeatsPerBar(_timeSignature);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1100),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Metadata row
                LayoutBuilder(
                  builder: (context, constraints) {
                    final narrow = constraints.maxWidth < 700;
                    final fields = [
                      _field('Song Title', _title, 'Song title'),
                      _field('Artist', _artist, 'Artist name'),
                      _field('Tempo', _tempo, '120 BPM'),
                      _keyField(),
                      _timeSigField(),
                    ];
                    if (narrow) {
                      return Column(
                        children: [
                          for (final f in fields)
                            Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: f),
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final f in fields)
                          Expanded(
                              child: Padding(
                                  padding: const EdgeInsets.only(right: 12),
                                  child: f)),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 8),
                // Groups
                for (var gi = 0; gi < _content.length; gi++) ...[
                  _groupCard(theme, gi, beatsPerBar),
                  const SizedBox(height: 16),
                ],
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _addGroup,
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Add Group'),
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OutlinedButton(
                      onPressed: widget.onCancel,
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 12),
                    FilledButton(
                      onPressed: _save,
                      child: Text(
                          widget.chordSheet != null ? 'Update' : 'Save'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _field(String label, TextEditingController controller, String hint) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(fontWeight: FontWeight.w500)),
        const SizedBox(height: 4),
        TextField(controller: controller, decoration: InputDecoration(hintText: hint)),
      ],
    );
  }

  Widget _keyField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Key',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(fontWeight: FontWeight.w500)),
        const SizedBox(height: 4),
        DropdownButtonFormField<String>(
          initialValue: musicalKeys.contains(_key) ? _key : 'C',
          items: [
            for (final k in musicalKeys)
              DropdownMenuItem(value: k, child: Text(k)),
          ],
          onChanged: (v) => setState(() => _key = v ?? 'C'),
        ),
      ],
    );
  }

  Widget _timeSigField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Time Signature',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(fontWeight: FontWeight.w500)),
        const SizedBox(height: 4),
        DropdownButtonFormField<String>(
          initialValue:
              timeSignatures.contains(_timeSignature) ? _timeSignature : '4/4',
          items: [
            for (final ts in timeSignatures)
              DropdownMenuItem(value: ts, child: Text(ts)),
          ],
          onChanged: (v) {
            if (v != null) _changeTimeSignature(v);
          },
        ),
      ],
    );
  }

  Widget _groupCard(ThemeData theme, int gi, int beatsPerBar) {
    final group = _content[gi];
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 160,
                  child: DropdownButtonFormField<String>(
                    initialValue:
                        groupNames.contains(group.name) ? group.name : null,
                    items: [
                      for (final name in groupNames)
                        DropdownMenuItem(value: name, child: Text(name)),
                      if (!groupNames.contains(group.name))
                        DropdownMenuItem(
                            value: group.name, child: Text(group.name)),
                    ],
                    onChanged: (v) =>
                        setState(() => group.name = v ?? group.name),
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Move up',
                  visualDensity: VisualDensity.compact,
                  onPressed:
                      gi == 0 ? null : () => _moveGroup(gi, gi - 1),
                  icon: const Icon(Icons.arrow_upward, size: 16),
                ),
                IconButton(
                  tooltip: 'Move down',
                  visualDensity: VisualDensity.compact,
                  onPressed: gi == _content.length - 1
                      ? null
                      : () => _moveGroup(gi, gi + 1),
                  icon: const Icon(Icons.arrow_downward, size: 16),
                ),
                IconButton(
                  tooltip: 'Duplicate group',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _duplicateGroup(group.id),
                  icon: const Icon(Icons.copy_outlined, size: 16),
                ),
                IconButton(
                  tooltip: 'Remove group',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _removeGroup(group.id),
                  icon: Icon(Icons.delete_outline,
                      size: 16, color: theme.colorScheme.error),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var bi = 0; bi < group.bars.length; bi++)
                  _barWidget(theme, group, bi, beatsPerBar),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: () => _addBar(group.id),
                  icon: const Icon(Icons.add, size: 14),
                  label: const Text('Add Bar'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () => _addOrIncrementRepeat(group.id),
                  icon: const Icon(Icons.repeat, size: 14),
                  label: const Text('Repeat Bar'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _barWidget(
      ThemeData theme, ChordGroup group, int bi, int beatsPerBar) {
    final bar = group.bars[bi];
    return Container(
      width: _timeSignature == '6/8'
          ? 200
          : _timeSignature == '3/4'
              ? 110
              : 140,
      decoration: BoxDecoration(
        color: bar.isRepeat ? Colors.red : null,
        border: Border.all(
            color: bar.isRepeat ? Colors.red : theme.colorScheme.outline),
        borderRadius: BorderRadius.circular(8),
      ),
      padding: const EdgeInsets.all(6),
      child: Column(
        children: [
          if (bar.isRepeat)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.repeat, size: 14, color: Colors.white),
                  const SizedBox(width: 4),
                  Text(
                      'Repeat${(bar.repeatCount ?? 1) > 1 ? ' x${bar.repeatCount}' : ''}',
                      style: const TextStyle(
                          fontSize: 11,
                          color: Colors.white,
                          fontWeight: FontWeight.w600)),
                ],
              ),
            )
          else
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: beatsPerBar,
              mainAxisSpacing: 2,
              childAspectRatio: 1.3,
              children: [
                for (var i = 0; i < beatsPerBar; i++)
                  InkWell(
                    onTap: () => _openChordDialog(group.id, bar.id, i),
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        border: Border.all(
                            color: theme.colorScheme.outline.withOpacity(0.5)),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        i < bar.beats.length && bar.beats[i].isNotEmpty
                            ? formatChordSymbol(bar.beats[i])
                            : '·',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: i < bar.beats.length && bar.beats[i].isNotEmpty
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          Align(
            alignment: Alignment.centerRight,
            child: IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: () => _removeBar(group.id, bar.id),
              icon: Icon(Icons.close, size: 12, color: theme.colorScheme.error),
            ),
          ),
        ],
      ),
    );
  }
}
