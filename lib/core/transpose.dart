/// Port of src/utils/transpose.ts — chromatic transposition for chord sheets.
const chromaticScale = <String>[
  'C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B',
];

const _enharmonicMap = <String, String>{
  'C#': 'Db', 'Db': 'C#', 'D#': 'Eb', 'Eb': 'D#',
  'F#': 'Gb', 'Gb': 'F#', 'G#': 'Ab', 'Ab': 'G#',
  'A#': 'Bb', 'Bb': 'A#',
};

String _normalizeNote(String note) {
  final m = _enharmonicMap[note];
  return (m != null && m.contains('#')) ? m : note;
}

int _getKeyIndex(String key) => chromaticScale.indexOf(_normalizeNote(key));

String _transposeNote(String note, int semitones) {
  final normalized = _normalizeNote(note);
  final currentIndex = chromaticScale.indexOf(normalized);
  if (currentIndex == -1) return note;
  final newIndex = (currentIndex + semitones + 12) % 12;
  final newNote = chromaticScale[newIndex];
  if (note.contains('b')) {
    final flat = _enharmonicMap[newNote];
    if (flat != null) return flat;
  }
  return newNote;
}

String transposeChord(String chord, String fromKey, String toKey) {
  final fromIndex = _getKeyIndex(fromKey);
  final toIndex = _getKeyIndex(toKey);
  final semitones = (toIndex - fromIndex + 12) % 12;

  final match = RegExp(r'^([A-G][b#]?)(.*)$').firstMatch(chord);
  if (match == null) return chord;
  final root = match.group(1)!;
  final suffix = match.group(2)!;
  final transposedRoot = _transposeNote(root, semitones);

  final bassMatch = RegExp(r'^(.*)/([A-G][b#]?)$').firstMatch(suffix);
  if (bassMatch != null) {
    final chordSuffix = bassMatch.group(1)!;
    final bassNote = bassMatch.group(2)!;
    final transposedBass = _transposeNote(bassNote, semitones);
    return '$transposedRoot$chordSuffix/$transposedBass';
  }
  return '$transposedRoot$suffix';
}

List<String> transposeChords(List<String> chords, String fromKey, String toKey) =>
    chords.map((c) => transposeChord(c, fromKey, toKey)).toList();

List<String> transposeBeats(List<String> beats, String fromKey, String toKey) =>
    beats.map((b) => b.isNotEmpty ? transposeChord(b, fromKey, toKey) : b).toList();
