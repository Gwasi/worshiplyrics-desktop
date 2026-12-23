import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/local_db.dart';
import '../data/sync_service.dart';
import '../models/canvas.dart';
import '../models/content_models.dart';
import '../services/app_log.dart';
import '../services/content_services.dart';

/// One resolved item ready for presentation. Mirrors the web slideshow
/// pipeline: canvas decks are adapted into Lyrics-shaped entries whose
/// sections are the deck slides (canvasToLyric in useSlideshowQueue.ts).
class PresentationEntry {
  PresentationEntry({
    required this.queueItemId,
    required this.lyric,
    this.canvas,
    this.customText,
    this.backgroundImage,
  });

  final String queueItemId;
  final Lyric lyric;

  /// Non-null when the queue item is a deck (canvas) — rendered visually.
  final Canvas? canvas;
  String? customText;
  String? backgroundImage;

  bool get isDeck => canvas != null;
}

/// Number of presentation "slides" for an entry — mirrors `totalSlides` in
/// SlideshowPresentation.tsx: decks show each deck slide (no title slide),
/// lyrics show a title slide plus one slide per section.
int presentationSlideCount(PresentationEntry entry) {
  if (entry.isDeck) {
    final n = entry.canvas?.slides.length ?? 0;
    return n > 0 ? n : 1;
  }
  return entry.lyric.sections.length + 1;
}

/// Port of canvasToLyric (useSlideshowQueue.ts): each deck slide becomes
/// one "section"; the presentation detects `__CANVAS_SLIDE__` content and
/// renders slides visually instead of as text. Top-level so the audience
/// (external display) window can rebuild deck entries too.
Lyric canvasToLyric(Canvas canvas) {
  final slides = canvas.slides;
  return Lyric(
    id: canvas.id,
    title: canvas.title.isEmpty ? 'Untitled Deck' : canvas.title,
    artist: 'Deck',
    sections: [
      for (var i = 0; i < slides.length; i++)
        LyricSection(
          id: slides[i].id,
          name: 'Slide ${i + 1}',
          content: '__CANVAS_SLIDE__',
        ),
    ],
    isPublic: false,
    userId: canvas.userId,
    language: 'English',
    createdAt: canvas.createdAt,
    updatedAt: canvas.updatedAt,
  );
}

/// Slideshow state — mirrors SlideshowContext + useSlideshowQueue.
class SlideshowController extends ChangeNotifier {
  SlideshowController() {
    _loadCustomData();
    SyncService.instance.status.addListener(_onSyncStatusChanged);
  }

  final _client = Supabase.instance.client;
  final _service = SlideshowService();

  String? _userId;
  List<SlideshowQueueItem> _queueRows = [];

  /// Whether the account queue should be reloaded after the next sync.
  bool _reloadAfterSync = false;

  /// Monotonic load token so overlapping loadQueue() calls cannot apply an
  /// older (pre-sync) result over a newer one.
  int _loadSeq = 0;

  /// The slideshow queue lives in the user's Supabase account and SyncService
  /// pulls it into LocalDb during bootstrap. Reload once that sync ends so a
  /// fresh install / first sign-in shows the account queue instead of the
  /// initially empty local cache.
  void _onSyncStatusChanged() {
    if (SyncService.instance.status.value != SyncStatus.synced) return;
    if (_userId == null || !_reloadAfterSync) return;
    _reloadAfterSync = false;
    loadQueue();
  }

  @override
  void dispose() {
    SyncService.instance.status.removeListener(_onSyncStatusChanged);
    super.dispose();
  }
  final Map<String, PresentationEntry> _resolved = {};
  List<PresentationEntry>? _directQueue; // "play now" transient queue

  int currentIndex = 0;
  bool isInSlideshow = false;
  bool isProjectorMode = false;
  bool isLoading = false;

  /// Position inside the current entry: for decks this is the deck slide
  /// index; for lyrics it is 0 = title slide, 1..n = sections. This is the
  /// native equivalent of the web overlay's local `currentSlide` state —
  /// it lives here (not in the widgets) so the in-app overlay and the
  /// projector route always show the same slide. On web this value is
  /// broadcast to /present over a BroadcastChannel as `{type:'state',
  /// lyricIndex, slide}` (src/lib/presenterChannel.ts); natively both
  /// views watch this same controller instance, so notifyListeners is the
  /// sync channel and no message passing is needed.
  int slideIndex = 0;

  /// "Go dark" toggle (operator control, addition beyond the web overlay).
  bool blackScreen = false;

  final Map<String, Map<String, dynamic>> _customData = {};

  List<PresentationEntry> get queue => _directQueue ?? _resolvedEntries;
  List<PresentationEntry> get _resolvedEntries =>
      _queueRows
          .map((r) => _resolved[r.id])
          .whereType<PresentationEntry>()
          .toList();

  PresentationEntry? get current =>
      currentIndex >= 0 && currentIndex < queue.length
          ? queue[currentIndex]
          : null;

  bool get hasQueue => queue.isNotEmpty;

  // -------------------------------------------------------------------------
  // Binding & loading
  // -------------------------------------------------------------------------

  Future<void> bindUser(String? userId) async {
    if (_userId == userId) return;
    final hadUser = _userId != null;
    _userId = userId;
    if (userId == null) {
      _reloadAfterSync = false;
      _loadSeq++;
      isLoading = false;
      _queueRows = [];
      _resolved.clear();
      notifyListeners();
      return;
    }
    // Queue rows live in the user's Supabase account and SyncService pulls
    // them into LocalDb during bootstrap. Reload when that sync ends so a
    // fresh install / first sign-in shows the account queue.
    _reloadAfterSync = true;
    if (hadUser) {
      // Switching accounts: don't show the previous user's queue while loading.
      _queueRows = [];
      _resolved.clear();
    }
    await loadQueue();
  }

  Future<void> loadQueue() async {
    final userId = _userId;
    if (userId == null) return;
    final seq = ++_loadSeq;
    isLoading = true;
    notifyListeners();
    List<SlideshowQueueItem> rows;
    final resolved = <String, PresentationEntry>{};
    try {
      rows = await _service.fetchQueue(userId);
      // Resolve each queue item's content. One unreadable item must not
      // abort the whole load — that used to freeze the sidebar (every
      // later add/remove reload threw before notifying listeners).
      for (final row in rows) {
        try {
          final entry = await _resolveRow(row);
          if (entry != null) resolved[row.id] = entry;
        } catch (e) {
          appLog('queue: resolve ${row.itemType} ${row.id} failed: $e');
        }
      }
    } catch (e) {
      appLog('queue: load failed: $e');
      if (seq == _loadSeq && _userId == userId) {
        isLoading = false;
        _clampToQueue();
        notifyListeners();
      }
      return;
    }
    // Ignore stale loads: a newer load (or sign-out) happened meanwhile.
    if (seq != _loadSeq || _userId != userId) return;
    _queueRows = rows;
    _resolved.clear();
    _resolved.addAll(resolved);
    isLoading = false;
    _clampToQueue();
    notifyListeners();
  }

  Future<PresentationEntry?> _resolveRow(SlideshowQueueItem row) async {
    final custom = _customData[row.id];
    if (row.itemType == 'canvas' && row.canvasId != null) {
      // Local-first (same as lyrics): the cache is complete after a sync,
      // and a deck must still resolve when Supabase is unreachable —
      // otherwise every queue reload throws and the sidebar freezes.
      Map<String, dynamic>? canvas;
      try {
        canvas = await LocalDb.instance.row('canvases', row.canvasId!);
      } catch (e) {
        appLog('queue: local canvas read failed: $e');
      }
      canvas ??=
          await _client
              .from('canvases')
              .select('*')
              .eq('id', row.canvasId!)
              .maybeSingle();
      if (canvas == null) return null;
      final c = Canvas.fromRow(canvas);
      return PresentationEntry(
        queueItemId: row.id,
        lyric: _canvasToLyric(c),
        canvas: c,
        customText: custom?['customText'] as String?,
        backgroundImage:
            (custom?['backgroundImage'] as String?) ?? row.backgroundImage,
      );
    }
    if (row.lyricsId != null) {
      final lyric = await LyricsService().byId(row.lyricsId!);
      if (lyric == null) return null;
      return PresentationEntry(
        queueItemId: row.id,
        lyric: lyric,
        customText: custom?['customText'] as String?,
        backgroundImage:
            (custom?['backgroundImage'] as String?) ?? row.backgroundImage,
      );
    }
    return null;
  }

  /// Port of canvasToLyric — see the top-level [canvasToLyric].
  Lyric _canvasToLyric(Canvas canvas) => canvasToLyric(canvas);

  // -------------------------------------------------------------------------
  // Custom per-item data (localStorage 'slideshow_custom_data' on web)
  // -------------------------------------------------------------------------

  Future<void> _loadCustomData() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(SlideshowService.customDataKey);
    if (raw != null) {
      try {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        _customData.addAll(
          map.map((k, v) => MapEntry(k, Map<String, dynamic>.from(v as Map))),
        );
      } catch (_) {}
    }
  }

  Future<void> _saveCustomData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      SlideshowService.customDataKey,
      jsonEncode(_customData),
    );
  }

  Future<void> setCustomData(
    String queueItemId, {
    String? customText,
    String? backgroundImage,
  }) async {
    _customData[queueItemId] = {
      if (customText != null) 'customText': customText,
      if (backgroundImage != null) 'backgroundImage': backgroundImage,
    };
    await _saveCustomData();
    final entry = _resolved[queueItemId];
    if (entry != null) {
      entry.customText = customText ?? entry.customText;
      entry.backgroundImage = backgroundImage ?? entry.backgroundImage;
    }
    notifyListeners();
  }

  // -------------------------------------------------------------------------
  // Queue mutations (DB-backed)
  // -------------------------------------------------------------------------

  Future<void> addLyricToSlideshow(
    Lyric lyric, {
    String? backgroundImage,
  }) async {
    final userId = _userId;
    if (userId == null) return;
    if (_queueRows.any((r) => r.lyricsId == lyric.id)) return;
    try {
      await _service.add(
        userId: userId,
        itemType: 'lyrics',
        lyricsId: lyric.id,
        position: _queueRows.length,
      );
    } catch (e) {
      appLog('queue: add lyric ${lyric.id} failed: $e');
    }
    if (backgroundImage != null) {
      // backgroundImage is stored on the row via custom data locally; mirror
      // web behaviour which stores it in localStorage custom data.
    }
    await loadQueue();
  }

  Future<void> addCanvasToSlideshow(Canvas canvas) async {
    final userId = _userId;
    if (userId == null) return;
    if (_queueRows.any((r) => r.canvasId == canvas.id)) return;
    try {
      await _service.add(
        userId: userId,
        itemType: 'canvas',
        canvasId: canvas.id,
        position: _queueRows.length,
      );
    } catch (e) {
      appLog('queue: add canvas ${canvas.id} failed: $e');
    }
    await loadQueue();
  }

  Future<void> removeFromSlideshow(String lyricOrCanvasId) async {
    final row = _queueRows.firstWhereOrNullId(lyricOrCanvasId);
    if (row == null) return;
    final removedIndex = _queueRows.indexOf(row);
    if (removedIndex <= currentIndex && currentIndex > 0) {
      currentIndex--;
    }
    try {
      await _service.remove(row.id);
    } catch (e) {
      appLog('queue: remove ${row.id} failed: $e');
    }
    await loadQueue();
  }

  Future<void> clearSlideshow() async {
    final userId = _userId;
    if (userId == null) return;
    currentIndex = 0;
    slideIndex = 0;
    try {
      await _service.clear(userId);
    } catch (e) {
      appLog('queue: clear failed: $e');
    }
    await loadQueue();
  }

  Future<void> reorder(int oldIndex, int newIndex) async {
    final rows = List<SlideshowQueueItem>.of(_queueRows);
    final item = rows.removeAt(oldIndex);
    rows.insert(newIndex, item);
    _queueRows = rows;
    notifyListeners();
    try {
      await _service.updatePositions(rows.map((r) => r.id).toList());
    } catch (e) {
      appLog('queue: reorder failed: $e');
    }
  }

  // -------------------------------------------------------------------------
  // Presentation controls (SlideshowContext)
  //
  // Native sync note: the web app mirrors operator↔projector state over a
  // BroadcastChannel (`{type:'state', lyricIndex, slide}`, presenterChannel
  // .ts). Both native views (SlideshowPresentationOverlay and ProjectorPage)
  // read this same controller, so currentIndex/slideIndex/blackScreen are
  // the single source of truth and ChangeNotifier does the "broadcasting".
  // -------------------------------------------------------------------------

  /// Jump to a queue entry; resets to its first slide (web resets
  /// `currentSlide` whenever `currentLyricIndex` changes).
  void setCurrentIndex(int index) {
    final q = queue;
    if (q.isEmpty) {
      currentIndex = 0;
      slideIndex = 0;
    } else {
      currentIndex = _clampInt(index, 0, q.length - 1);
      slideIndex = 0;
    }
    notifyListeners();
  }

  /// Set the slide position inside the current entry (deck slide, or lyric
  /// title/section). Clamped to the entry's slide count.
  void setSlideIndex(int index) {
    final entry = current;
    if (entry == null) return;
    slideIndex = _clampInt(index, 0, presentationSlideCount(entry) - 1);
    notifyListeners();
  }

  void startSlideshow() {
    if (queue.isNotEmpty) {
      isInSlideshow = true;
      notifyListeners();
    }
  }

  void playNow(List<PresentationEntry> entries) {
    if (entries.isEmpty) return;
    _directQueue = entries;
    currentIndex = 0;
    slideIndex = 0;
    isInSlideshow = true;
    notifyListeners();
  }

  void endSlideshow() {
    isInSlideshow = false;
    _directQueue = null;
    slideIndex = 0;
    blackScreen = false;
    notifyListeners();
  }

  void startProjectorPresentation() {
    if (queue.isNotEmpty) {
      isProjectorMode = true;
      notifyListeners();
    }
  }

  void endProjectorPresentation() {
    isProjectorMode = false;
    notifyListeners();
  }

  void nextLyric() {
    if (currentIndex < queue.length - 1) {
      currentIndex++;
      slideIndex = 0;
      notifyListeners();
    }
  }

  void previousLyric() {
    if (currentIndex > 0) {
      currentIndex--;
      slideIndex = 0;
      notifyListeners();
    }
  }

  /// Next slide within the current entry; past the last slide, advance to
  /// the next queue entry (port of goNext in SlideshowPresentation.tsx).
  void goNext() {
    final entry = current;
    if (entry == null) return;
    if (slideIndex < presentationSlideCount(entry) - 1) {
      slideIndex++;
      notifyListeners();
    } else {
      nextLyric();
    }
  }

  /// Previous slide; before the first slide, go to the previous entry and
  /// land on its LAST slide (port of goPrev + goToLastSlideRef in
  /// SlideshowPresentation.tsx).
  void goPrevious() {
    final entry = current;
    if (entry == null) return;
    if (slideIndex > 0) {
      slideIndex--;
      notifyListeners();
    } else if (currentIndex > 0) {
      currentIndex--;
      final prev = current;
      slideIndex = prev == null ? 0 : presentationSlideCount(prev) - 1;
      notifyListeners();
    }
  }

  void setBlackScreen(bool value) {
    if (blackScreen == value) return;
    blackScreen = value;
    notifyListeners();
  }

  void toggleBlackScreen() => setBlackScreen(!blackScreen);

  /// Keep currentIndex/slideIndex valid after queue mutations/reloads.
  void _clampToQueue() {
    final q = queue;
    if (q.isEmpty) {
      currentIndex = 0;
      slideIndex = 0;
      return;
    }
    if (currentIndex >= q.length) currentIndex = q.length - 1;
    if (currentIndex < 0) currentIndex = 0;
    final entry = current;
    if (entry != null) {
      final max = presentationSlideCount(entry) - 1;
      if (slideIndex > max) slideIndex = max;
      if (slideIndex < 0) slideIndex = 0;
    }
  }
}

extension on List<SlideshowQueueItem> {
  SlideshowQueueItem? firstWhereOrNullId(String id) {
    for (final r in this) {
      if (r.lyricsId == id || r.canvasId == id || r.id == id) return r;
    }
    return null;
  }
}

/// Typed int clamp (`num.clamp` returns `num`, which is unusable for int
/// fields without this).
int _clampInt(int value, int min, int max) =>
    value < min ? min : (value > max ? max : value);
