import 'package:collection/collection.dart';

/// Port of src/lib/utils.ts — slug helpers used for lyric/chord routes.
String createSlug(String title) {
  var s = title.toLowerCase();
  // Replace whitespace runs with a single hyphen.
  s = s.replaceAll(RegExp(r'\s+'), '-');
  // Keep Unicode letters, numbers, marks, and hyphens.
  final kept = StringBuffer();
  for (final ch in s.runes) {
    final c = String.fromCharCode(ch);
    if (_isLetterOrNumberOrMark(c) || c == '-') {
      kept.write(c);
    }
  }
  s = kept.toString();
  // Collapse repeated hyphens, trim, drop leading/trailing hyphens.
  s = s.replaceAll(RegExp('-+'), '-').trim().replaceAll(RegExp(r'^-+|-+$'), '');
  return s.isEmpty ? 'untitled' : s;
}

bool _isLetterOrNumberOrMark(String c) {
  // Approximates \p{L}\p{N}\p{M} without depending on RegExp unicode props.
  if (RegExp(r'[A-Za-z0-9]').hasMatch(c)) return true;
  final cp = c.runes.first;
  // ASCII symbols/punctuation are excluded above; for non-ASCII keep
  // characters from script blocks used by the app plus general letters.
  final unicodeLetter = RegExp(r'[\u00C0-\u024F\u0250-\u02AF\u0300-\u036F\u0400-\u04FF'
      r'\u0530-\u058F\u0590-\u05FF\u0600-\u06FF\u0900-\u097F\u0980-\u09FF\u0A00-\u0A7F'
      r'\u0E00-\u0E7F\u1000-\u109F\u10A0-\u10FF\u1780-\u17FF\u1800-\u18AF\u19E0-\u19FF'
      r'\u2000-\u206F\u2070-\u209F\u20A0-\u20CF\u2100-\u214F\u2150-\u218F\u2460-\u24FF'
      r'\u2500-\u257F\u25A0-\u25FF\u2600-\u26FF\u2E00-\u2E7F\u3000-\u303F\u3040-\u309F'
      r'\u30A0-\u30FF\u3100-\u312F\u3130-\u318F\u3190-\u319F\u31C0-\u31EF\u3200-\u32FF'
      r'\u3300-\u33FF\u3400-\u4DBF\u4E00-\u9FFF\uA000-\uA4CF\uA4D0-\uA4FF\uA500-\uA63F'
      r'\uA640-\uA69F\uA700-\uA7FF\uA800-\uA82F\uA840-\uA87F\uA880-\uA8DF\uA900-\uA92F'
      r'\uA930-\uA95F\uAA00-\uAA7F\uAA80-\uAADF\uABC0-\uABFF\uFB00-\uFB4F\uFDF0-\uFDFF'
      r'\uFE20-\uFE2F\uFE70-\uFEFF\uFF00-\uFFEF]');
  if (unicodeLetter.hasMatch(c)) return true;
  // Marks and digits beyond ASCII (combining signs etc.)
  if (cp >= 0x0300 && cp <= 0x036F) return true; // combining diacritical marks
  if (cp >= 0x1AB0 && cp <= 0x1AFF) return true;
  if (cp >= 0x1DC0 && cp <= 0x1DFF) return true;
  if (cp >= 0x20D0 && cp <= 0x20FF) return true;
  if (cp >= 0xFE00 && cp <= 0xFE0F) return true; // variation selectors
  if (cp >= 0x10E60 && cp <= 0x10E7F) return true; // Rumi numeral digits
  return false;
}

T? findBySlug<T>(Iterable<T> items, String Function(T) slugOf, String slug) {
  for (final item in items) {
    if (slugOf(item) == slug) return item;
  }
  return null;
}

/// Port of src/lib/lyricLanguage.ts
String resolveLyricLanguage(String choice, String customName) =>
    (choice == 'Others' ? customName : choice).trim();

/// Port of src/lib/canvasPermissions.ts — controls visibility only;
/// Supabase policies enforce all writes.
bool canManageCanvas(String? userId, String ownerId, bool isAdmin) =>
    userId != null && (isAdmin || userId == ownerId);

// ---------------------------------------------------------------------------
// Hymn collection helpers — port of src/lib/hymnCollection.ts
// ---------------------------------------------------------------------------

enum HymnSort { number, title, language, recent }

const hymnSorts = <({HymnSort value, String label})>[
  (value: HymnSort.number, label: 'Hymn number'),
  (value: HymnSort.title, label: 'Title A–Z'),
  (value: HymnSort.language, label: 'Language, then number'),
  (value: HymnSort.recent, label: 'Recently updated'),
];

class HymnEntry {
  const HymnEntry({
    required this.title,
    this.hymnNumber,
    this.isPublic,
    this.language,
    this.updatedAt,
  });
  final String title;
  final String? hymnNumber;
  final bool? isPublic;
  final String? language;
  final String? updatedAt;
}

String _normalizeNumber(String n) {
  final t = n.trim().replaceAll(RegExp(r'^0+(?=\d)'), '');
  return t.toLowerCase();
}

List<T> filterHymns<T extends HymnEntry>(
  Iterable<T> items, {
  required String state, // 'public' | 'draft'
  required String query,
  String? language,
}) {
  final search = query.trim().toLowerCase();
  return items.where((item) {
    final publicOk =
        state == 'public' ? item.isPublic == true : item.isPublic != true;
    final langOk = language == null || item.language == language;
    final numberMatch = search.contains(RegExp(r'\d')) &&
        _normalizeNumber(item.hymnNumber ?? '')
            .contains(_normalizeNumber(search));
    final titleMatch = item.title.toLowerCase().contains(search);
    return publicOk && langOk && (titleMatch || numberMatch);
  }).toList();
}

/// Display a hymn as "0001: God is Good". Numeric numbers zero-pad to 4 digits.
String formatHymnTitle(HymnEntry item) {
  final n = item.hymnNumber;
  if (n == null || n.isEmpty) return item.title;
  final t = n.trim();
  final padded =
      RegExp(r'^\d+$').hasMatch(t) && t.length < 4 ? t.padLeft(4, '0') : t;
  return '$padded: ${item.title}';
}

/// Next hymn number within a language, zero-padded to 4 digits.
String nextHymnNumber(Iterable<HymnEntry> items, String language) {
  var max = 0;
  for (final item in items.where((i) => i.language == language)) {
    final n = int.tryParse(item.hymnNumber ?? '');
    if (n != null && n > max) max = n;
  }
  return (max + 1).toString().padLeft(4, '0');
}

List<T> sortHymns<T extends HymnEntry>(List<T> items, HymnSort sort) {
  final out = List<T>.of(items);
  int? parseNum(T t) => int.tryParse((t.hymnNumber ?? '').trim());

  int byNumber(T a, T b) {
    final an = parseNum(a);
    final bn = parseNum(b);
    if (an != null && bn != null) return an.compareTo(bn);
    if (an != null) return -1;
    if (bn != null) return 1;
    return 0;
  }

  switch (sort) {
    case HymnSort.title:
      out.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    case HymnSort.recent:
      out.sort((a, b) =>
          (b.updatedAt ?? '').compareTo(a.updatedAt ?? ''));
    case HymnSort.language:
      out.sort((a, b) {
        final l = (a.language ?? '').compareTo(b.language ?? '');
        if (l != 0) return l;
        final n = byNumber(a, b);
        if (n != 0) return n;
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
    case HymnSort.number:
      out.sort((a, b) {
        final n = byNumber(a, b);
        if (n != 0) return n;
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
  }
  return out;
}

// ---------------------------------------------------------------------------
// First-lyric tutorial — port of src/lib/firstLyricTutorial.ts
// ---------------------------------------------------------------------------

const firstLyricSteps = <({String title, String description})>[
  (
    title: 'Name your song',
    description:
        'Enter the song title, then choose its language. The artist name is optional.'
  ),
  (
    title: 'Choose your media',
    description:
        'You may add a YouTube link and a slideshow background. Leave them empty if you do not need them.'
  ),
  (
    title: 'Add your first verse',
    description:
        'Select Add New Verse to make a place for the words of your song.'
  ),
  (
    title: 'Write the words',
    description:
        'Enter the words in your verse. Choose a section name, such as Verse 1 or Chorus. You can add more verses here.'
  ),
  (
    title: 'Choose who can see it',
    description:
        'Keep Make lyrics public on to share your song, or turn it off to keep it private.'
  ),
  (
    title: 'Save your first lyric',
    description:
        'Review your song below, then select Create Lyrics. This guide finishes only after your song is saved.'
  ),
];

bool needsFirstLyricTutorial(String? userId, int? count) =>
    userId != null && count == 0;

class FirstLyricForm {
  const FirstLyricForm({
    required this.title,
    required this.language,
    required this.sectionContents,
  });
  final String title;
  final String language;
  final List<String> sectionContents;
}

bool canAdvanceFirstLyricStep(int step, FirstLyricForm form) {
  if (step == 0) return form.title.trim().isNotEmpty && form.language.isNotEmpty;
  if (step == 2) return form.sectionContents.isNotEmpty;
  if (step == 3) {
    return form.sectionContents.isNotEmpty &&
        form.sectionContents.every((c) => c.trim().isNotEmpty);
  }
  return step >= 0 && step < firstLyricSteps.length;
}

bool canSaveFirstLyric(int step, FirstLyricForm form) =>
    step == firstLyricSteps.length - 1 &&
    canAdvanceFirstLyricStep(0, form) &&
    canAdvanceFirstLyricStep(3, form);
