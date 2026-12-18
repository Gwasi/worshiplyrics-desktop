import 'package:flutter_test/flutter_test.dart';
import 'package:worship_lyrics/core/transpose.dart';
import 'package:worship_lyrics/core/utils.dart';

void main() {
  group('createSlug (web parity)', () {
    test('lowercases and hyphenates', () {
      expect(createSlug('How Great Thou Art'), 'how-great-thou-art');
    });
    test('strips punctuation, keeps letters/numbers/hyphens', () {
      expect(createSlug("What Man'er? Yes! (v2)"), 'what-maner-yes-v2');
    });
    test('keeps non-latin scripts', () {
      expect(createSlug('ကျေးဇူး'), 'ကျေးဇူး');
      expect(createSlug('ꓔꓴꓡꓙꓧꓦ ꓛꓲꓣꓐꓡ'), 'ꓔꓴꓡꓙꓧꓦ-ꓛꓲꓣꓐꓡ');
    });
    test('empty falls back to untitled', () {
      expect(createSlug('!!!'), 'untitled');
    });
  });

  group('transpose', () {
    test('C to G moves chords up a fifth', () {
      expect(transposeChord('C', 'C', 'G'), 'G');
      expect(transposeChord('Am', 'C', 'G'), 'Em');
      expect(transposeChord('F', 'C', 'G'), 'C');
    });
    test('flat keys follow the web enharmonic normalization quirk', () {
      // Web parity: normalizeNote maps 'Db'→'C#' (map value contains '#'),
      // so C→Db is +1 semitone; Bb (→A#) +1 = B, which has no flat twin.
      expect(transposeChord('Bb', 'C', 'Db'), 'B');
      // Standard case without the quirk: C→Eb is +3, Bb→Db stays flat.
      expect(transposeChord('Bb', 'C', 'Eb'), 'Db');
    });
    test('slash chords transpose both parts', () {
      expect(transposeChord('G/B', 'C', 'D'), 'A/C#');
    });
    test('beats keep empty slots empty', () {
      expect(transposeBeats(['C', '', 'G'], 'C', 'C'), ['C', '', 'G']);
    });
  });

  group('hymn collection (web parity)', () {
    final hymns = [
      const HymnEntry(title: 'God is Good', hymnNumber: '1', isPublic: true, language: 'English'),
      const HymnEntry(title: 'Amazing Grace', hymnNumber: '0002', isPublic: false, language: 'English'),
      const HymnEntry(title: '신영', hymnNumber: '3', isPublic: true, language: 'Korean'),
    ];

    test('public/draft filter', () {
      expect(filterHymns(hymns, state: 'public', query: '').length, 2);
      expect(filterHymns(hymns, state: 'draft', query: '').length, 1);
    });

    test('numeric search ignores leading zeros', () {
      expect(filterHymns(hymns, state: 'public', query: '0001').length, 1);
      expect(filterHymns(hymns, state: 'draft', query: '2').length, 1);
    });

    test('formatHymnTitle pads numbers to 4 digits', () {
      expect(formatHymnTitle(hymns[0]), '0001: God is Good');
      expect(formatHymnTitle(hymns[1]), '0002: Amazing Grace');
    });

    test('nextHymnNumber is per-language', () {
      expect(nextHymnNumber(hymns, 'English'), '0003');
      expect(nextHymnNumber(hymns, 'Korean'), '0004');
    });

    test('sortHymns by number', () {
      final sorted = sortHymns(hymns, HymnSort.number);
      expect(sorted.first.hymnNumber, '1');
    });
  });

  group('lyric language resolution', () {
    test('Others uses the custom name, trimmed', () {
      expect(resolveLyricLanguage('Others', '  Kreyol  '), 'Kreyol');
      expect(resolveLyricLanguage('Lisu', ''), 'Lisu');
    });
  });

  group('first-lyric tutorial', () {
    test('needed only for first lyric of a signed-in account', () {
      expect(needsFirstLyricTutorial('u1', 0), isTrue);
      expect(needsFirstLyricTutorial('u1', 1), isFalse);
      expect(needsFirstLyricTutorial('u1', null), isFalse);
      expect(needsFirstLyricTutorial(null, 0), isFalse);
    });

    test('steps gate on form state', () {
      const form = FirstLyricForm(
          title: '', language: '', sectionContents: []);
      expect(canAdvanceFirstLyricStep(0, form), isFalse);
      expect(
          canAdvanceFirstLyricStep(
              0, const FirstLyricForm(title: 'X', language: 'Lisu', sectionContents: [])),
          isTrue);
      expect(canSaveFirstLyric(0, form), isFalse);
      expect(
          canSaveFirstLyric(
              5,
              const FirstLyricForm(
                  title: 'X', language: 'Lisu', sectionContents: ['verse'])),
          isTrue);
    });
  });

  group('canManageCanvas', () {
    test('owner or admin only', () {
      expect(canManageCanvas('u1', 'u1', false), isTrue);
      expect(canManageCanvas('u2', 'u1', true), isTrue);
      expect(canManageCanvas('u2', 'u1', false), isFalse);
      expect(canManageCanvas(null, 'u1', true), isFalse);
    });
  });
}
