import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'local_db.dart';

enum SyncStatus { offline, syncing, synced, error }

/// Reconciles the local offline store with Supabase.
///
/// Model:
///  - Reads always come from [LocalDb] (the app works fully offline).
///  - Local writes are marked dirty (`pushed = 0`) and pushed when online.
///  - Pulls merge remote rows in, never overwriting a locally-pending row
///    (local wins for unsynced edits).
///  - First sign-in triggers a full bootstrap pull so the cache is complete.
class SyncService {
  SyncService._();
  static final SyncService instance = SyncService._();

  final _client = Supabase.instance.client;
  final ValueNotifier<SyncStatus> status = ValueNotifier(SyncStatus.offline);

  static const entities = <String>[
    'lyrics',
    'chord_sheets',
    'canvases',
    'profiles',
    'favorite_lyrics',
    'favorite_chords',
    'app_settings',
    'custom_content',
    'navigation_items',
    'custom_menu_items',
    'posts',
    'post_comments',
    'post_comment_replies',
    'post_likes',
    'comments',
    'slideshow_queue',
  ];

  StreamSubscription<List<ConnectivityResult>>? _connSub;
  Timer? _retryTimer;
  Timer? _pushDebounce;
  bool _syncing = false;
  bool _started = false;
  DateTime? lastSyncAt;

  /// Callbacks fired after every successful sync (services refresh their
  /// in-memory views from the cache here).
  final List<void Function()> onSynced = [];

  // ---------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------

  Future<void> start() async {
    if (_started) return;
    _started = true;
    await LocalDb.instance.init();

    _connSub = Connectivity().onConnectivityChanged.listen((results) {
      if (_isOnline(results)) {
        syncOnce();
      } else {
        status.value = SyncStatus.offline;
      }
    });

    final results = await Connectivity().checkConnectivity();
    if (_isOnline(results)) {
      handleAuth(_client.auth.currentUser);
    } else {
      status.value = SyncStatus.offline;
    }
  }

  /// Called by [AuthService] on every auth change.
  Future<void> handleAuth(User? user) async {
    if (user == null) {
      _retryTimer?.cancel();
      _retryTimer = null;
      return;
    }
    await bootstrap(user.id);
    _startRetryTimer();
    await syncOnce();
  }

  Future<void> _startRetryTimer() async {
    _retryTimer?.cancel();
    _retryTimer = Timer.periodic(const Duration(seconds: 45), (_) {
      final results = _lastResults;
      if (_isOnline(results ?? <ConnectivityResult>[])) syncOnce();
    });
  }

  List<ConnectivityResult>? _lastResults;

  bool _isOnline(List<ConnectivityResult> results) =>
      results.isNotEmpty && !results.every((r) => r == ConnectivityResult.none);

  /// Debounced push trigger fired by services after local writes.
  void schedulePush() {
    _pushDebounce?.cancel();
    _pushDebounce = Timer(const Duration(milliseconds: 1500), () {
      syncOnce();
    });
  }

  // ---------------------------------------------------------------------
  // Bootstrap / pull
  // ---------------------------------------------------------------------

  /// First sign-in (or user switch): cache everything the server allows.
  Future<void> bootstrap(String userId) async {
    final done = await LocalDb.instance.getMeta('bootstrapped_user');
    if (done == userId) return;
    await _pull(full: true);
    await LocalDb.instance.setMeta('bootstrapped_user', userId);
  }

  Future<void> syncOnce({bool full = false}) async {
    if (_syncing) return;
    final results = await Connectivity().checkConnectivity();
    if (!_isOnline(results)) {
      status.value = SyncStatus.offline;
      return;
    }
    _syncing = true;
    status.value = SyncStatus.syncing;
    try {
      await _pushPending();
      await _pull(full: full);
      lastSyncAt = DateTime.now();
      status.value = SyncStatus.synced;
      for (final cb in List.of(onSynced)) {
        try {
          cb();
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('SyncService sync failed: $e');
      status.value = SyncStatus.error;
    } finally {
      _syncing = false;
    }
  }

  /// Merge remote rows into the cache. Never overwrites locally-pending rows.
  Future<void> _pull({required bool full}) async {
    final db = LocalDb.instance;
    final startedAt = DateTime.now().toUtc();
    final watermark = full
        ? '1970-01-01'
        : (await db.getMeta('pull_watermark') ?? '1970-01-01');

    for (final entity in entities) {
      // Per-entity resilience: one table the current user may not read
      // (e.g. admin-only custom_content) must not abort the whole pull.
      List<Map<String, dynamic>> rows;
      try {
        final base = full
            ? _client.from(entity).select('*')
            : _client.from(entity).select('*').gt('updated_at', watermark);
        rows = await base.order('updated_at', ascending: true).limit(2000);
      } catch (e) {
        debugPrint('[Sync] skip $entity: $e');
        continue;
      }
      for (final r in rows) {
        final map = Map<String, dynamic>.from(r);
        final id = map['id']?.toString();
        if (id == null) continue;
        final local = await db.row(entity, id);
        if (local != null && local['__pushed'] == false) {
          continue; // local pending edit wins
        }
        await db.put(entity, map, pushed: true);
      }
    }
    // Delete propagation: a pull cannot see rows removed server-side
    // (select simply omits them), so reconcile pushed-but-missing posts:
    // they were deleted remotely — mirror the delete locally. Pending
    // (unpushed) local rows are untouched.
    try {
      final remote = await _client.from('posts').select('id');
      final remoteIds = (remote as List)
          .map((r) => (r as Map)['id']?.toString())
          .whereType<String>()
          .toSet();
      for (final row in await db.allRows('posts')) {
        final id = row['id']?.toString();
        if (id == null) continue;
        if (row['__pushed'] == false) continue;
        if (!remoteIds.contains(id)) {
          await db.markDeleted('posts', id);
          debugPrint('[Sync] post $id deleted remotely — mirrored locally');
        }
      }
    } catch (e) {
      debugPrint('[Sync] post reconcile skipped: $e');
    }
    // Watermark = pull start time, so rows written during the pull are
    // picked up by the next incremental pull.
    await db.setMeta('pull_watermark', startedAt.toIso8601String());
  }

  // ---------------------------------------------------------------------
  // Push
  // ---------------------------------------------------------------------

  Future<void> _pushPending() async {
    final db = LocalDb.instance;
    final entitiesWithPending = await db.entitiesWithPending();
    for (final entity in entitiesWithPending) {
      final pending = await db.pendingRows(entity);
      for (final row in pending) {
        final id = row['id']?.toString();
        if (id == null) continue;
        final deleted = row['__deleted'] == true;
        try {
          if (deleted) {
            await _client.from(entity).delete().eq('id', id);
            await db.removeRow(entity, id);
          } else {
            final payload = Map<String, dynamic>.from(row)
              ..remove('__deleted')
              ..remove('__pushed');
            // Heal legacy rows written with doubles (1080.0): Supabase's
            // integer columns reject them (22P02) and retry forever.
            for (final k in const ['width', 'height']) {
              final v = payload[k];
              if (v is double) payload[k] = v.round();
            }
            // The server's language column is NOT NULL; web always sends
            // 'English' as the default — heal legacy null rows the same way.
            if (entity == 'canvases' && payload['language'] == null) {
              payload['language'] = 'English';
            }
            // Web-parity write path: UPDATE first (the table's RLS
            // rejects the INSERT path that upsert takes — 42501), then
            // insert only when the row doesn't exist remotely yet.
            final updated = await _client
                .from(entity)
                .update(payload)
                .eq('id', id)
                .select();
            final touched = updated is List ? updated : const [];
            if (touched.isEmpty) {
              await _client.from(entity).insert(payload);
            }
            await db.markPushed(entity, id);
          }
        } catch (e) {
          debugPrint('SyncService push failed for $entity/$id: $e');
          // Leave the row pending; retried on the next sync cycle.
          rethrow;
        }
      }
    }
  }

  Future<void> dispose() async {
    await _connSub?.cancel();
    _retryTimer?.cancel();
    _pushDebounce?.cancel();
  }
}
