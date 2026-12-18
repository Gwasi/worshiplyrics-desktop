import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../core/transpose.dart';
import '../../models/content_models.dart';

/// Pretty chord symbol: root accidental shown as ♭/♯ (formatChordSymbol in
/// ChordSheetViewer.tsx).
String formatChordSymbol(String chord) {
  return chord.replaceFirstMapped(RegExp(r'^([A-G])([b#]?)'), (m) {
    final root = m.group(1)!;
    final acc = m.group(2) == 'b'
        ? '♭'
        : m.group(2) == '#'
            ? '♯'
            : '';
    return '$root$acc';
  });
}

/// Shared chord sheet renderer — port of ChordSheet.tsx / ChordSheetViewer.tsx
/// rendering: sheet-look card, groups with accent border, bars with beat
/// grids, repeat bars.
class ChordSheetView extends StatelessWidget {
  const ChordSheetView({
    super.key,
    required this.sheet,
    this.currentKey,
    this.onTranspose,
    this.scale = 1.0,
  });

  final ChordSheet sheet;
  final String? currentKey;
  final ValueChanged<String>? onTranspose;
  final double scale; // 0.5 .. 2.0 like the viewer

  static const _baseSizes = _Sizes();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.semantic;
    final displayKey = currentKey ?? sheet.key;
    final beatsPerBar = getBeatsPerBar(sheet.timeSignature);

    return Card(
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              semantic.sheetBackground,
              semantic.sheetBackground.darken(0.02),
            ],
          ),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(sheet.title,
                      style: TextStyle(
                          fontSize: 24 * scale, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text('Time Signature: (${sheet.timeSignature ?? '4/4'})',
                      style: TextStyle(
                          fontSize: 14 * scale,
                          color: theme.colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (sheet.userDisplayName != null) ...[
                        Text('Posted by: ',
                            style: TextStyle(
                                fontSize: 13 * scale,
                                color: theme.colorScheme.onSurfaceVariant)),
                        Text(sheet.userDisplayName!,
                            style: TextStyle(
                                fontSize: 13 * scale,
                                fontWeight: FontWeight.w500)),
                        const SizedBox(width: 16),
                      ],
                      if (sheet.tempo != null) ...[
                        Text('Tempo: ',
                            style: TextStyle(
                                fontSize: 13 * scale,
                                color: theme.colorScheme.onSurfaceVariant)),
                        Text('${sheet.tempo} BPM',
                            style: TextStyle(
                                fontSize: 13 * scale,
                                fontWeight: FontWeight.w500)),
                        const SizedBox(width: 16),
                      ],
                      const Spacer(),
                      if (onTranspose != null) ...[
                        Icon(Icons.music_note,
                            size: 14 * scale,
                            color: theme.colorScheme.onSurfaceVariant),
                        const SizedBox(width: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          decoration: BoxDecoration(
                            border:
                                Border.all(color: theme.colorScheme.outline),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              value: musicalKeys.contains(displayKey)
                                  ? displayKey
                                  : null,
                              hint: Text(displayKey,
                                  style: TextStyle(fontSize: 12 * scale)),
                              items: [
                                for (final k in musicalKeys)
                                  DropdownMenuItem(
                                      value: k,
                                      child: Text(k,
                                          style:
                                              TextStyle(fontSize: 12 * scale))),
                              ],
                              onChanged: (v) {
                                if (v != null) onTranspose!(v);
                              },
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            Divider(color: semantic.measureLine),
            const SizedBox(height: 16),
            // Groups
            for (final group in sheet.groups) ...[
              _GroupBlock(
                group: group,
                beatsPerBar: beatsPerBar,
                timeSignature: sheet.timeSignature,
                scale: scale,
              ),
              const SizedBox(height: 24),
            ],
          ],
        ),
      ),
    );
  }
}

class _Sizes {
  const _Sizes();
  double get title => 1.875;
  double get groupTitle => 1.25;
  double get beatFontSize => 1.2;
}

class _GroupBlock extends StatelessWidget {
  const _GroupBlock({
    required this.group,
    required this.beatsPerBar,
    required this.timeSignature,
    required this.scale,
  });

  final ChordGroup group;
  final int beatsPerBar;
  final String? timeSignature;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.semantic;
    final columns =
        timeSignature == '3/4' ? 3 : timeSignature == '6/8' ? 6 : 4;
    final barWidth = timeSignature == '6/8'
        ? 200.0
        : timeSignature == '3/4'
            ? 80.0
            : 120.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Group name with accent border (like border-l-4 border-primary)
        Container(
          padding: const EdgeInsets.only(left: 12),
          decoration: BoxDecoration(
            border: Border(
                left: BorderSide(color: theme.colorScheme.primary, width: 4)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(group.name,
                style: TextStyle(
                    fontSize: 18 * scale, fontWeight: FontWeight.w600)),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12 * scale,
          runSpacing: 12 * scale,
          children: [
            for (final bar in group.bars)
              Container(
                width: (barWidth * scale).clamp(60.0, 400.0),
                decoration: BoxDecoration(
                  color: bar.isRepeat
                      ? Colors.red
                      : theme.scaffoldBackgroundColor.withOpacity(0.5),
                  border: Border.all(
                      color:
                          bar.isRepeat ? Colors.red : semantic.measureLine),
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.all(6),
                child: bar.isRepeat
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.repeat,
                              size: 12 * scale, color: Colors.white),
                          Text(
                            (bar.repeatCount != null && bar.repeatCount! > 1)
                                ? 'Repeat x${bar.repeatCount}'
                                : 'Repeat',
                            style: TextStyle(
                                fontSize: 10 * scale, color: Colors.white),
                          ),
                        ],
                      )
                    : GridView.count(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        crossAxisCount: columns,
                        mainAxisSpacing: 4,
                        childAspectRatio: 1.4,
                        children: [
                          for (var i = 0; i < beatsPerBar; i++)
                            Center(
                              child: Text(
                                i < bar.beats.length && bar.beats[i].isNotEmpty
                                    ? formatChordSymbol(bar.beats[i])
                                    : '-',
                                style: TextStyle(
                                  fontSize: 12 * scale,
                                  fontWeight: FontWeight.bold,
                                  color: semantic.chordHighlight,
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
          ],
        ),
      ],
    );
  }
}

extension _ColorX on Color {
  Color darken(double amount) {
    final hslColor = HSLColor.fromColor(this);
    return hslColor
        .withLightness((hslColor.lightness - amount).clamp(0.0, 1.0))
        .toColor();
  }
}
