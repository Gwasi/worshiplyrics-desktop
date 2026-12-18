import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Offline-first local store for WorshipLyrics.
///
/// Every Supabase row is cached as a JSON blob keyed by (entity, id) with
/// sync metadata:
///  - `deleted`  — tombstone for local deletes (pushed to the server later)
///  - `pushed`   — 1 when the row matches the server; 0 when the user has
///    local changes that still need to be pushed (offline writes)
///
/// Reads always come from here so the app works fully offline; writes go
/// here first and [SyncService] reconciles with Supabase when online.
class LocalDb {
  LocalDb._();

  static final LocalDb instance = LocalDb._();

  Database? _db;
  Database get db => _db!;

  static const _path = 'worshiplyrics.db';

  Future<void> init() async {
    if (_db != null) return;
    final dir = await getDatabasesPath();
    _db = await openDatabase(
      p.join(dir, _path),
      version: 1,
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE rows (
            entity TEXT NOT NULL,
            id TEXT NOT NULL,
            user_id TEXT,
            updated_at TEXT,
            data TEXT NOT NULL,
            deleted INTEGER NOT NULL DEFAULT 0,
            pushed INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY (entity, id)
          )
        ''');
        await db.execute(
            'CREATE INDEX rows_entity ON rows (entity, pushed, deleted)');
        await db.execute('''
          CREATE TABLE meta (
            key TEXT PRIMARY KEY,
            value TEXT
          )
        ''');
      },
    );
  }

  // ---------------------------------------------------------------------
  // Reads
  // ---------------------------------------------------------------------

  /// All live (non-deleted) rows of [entity], newest first.
  Future<List<Map<String, dynamic>>> allRows(String entity) async {
    final rows = await db.query('rows',
        where: 'entity = ? AND deleted = 0',
        whereArgs: [entity],
        orderBy: 'updated_at DESC');
    return rows.map(_toRow).toList();
  }

  Future<Map<String, dynamic>?> row(String entity, String id) async {
    final rows = await db.query('rows',
        where: 'entity = ? AND id = ? AND deleted = 0', whereArgs: [entity, id]);
    if (rows.isEmpty) return null;
    return _toRow(rows.first);
  }

  /// Rows with unsynced local changes (creates, edits, deletes).
  Future<List<Map<String, dynamic>>> pendingRows(String entity) async {
    final rows = await db
        .query('rows', where: 'entity = ? AND pushed = 0', whereArgs: [entity]);
    return rows.map(_toRow).toList();
  }

  Future<Set<String>> entitiesWithPending() async {
    final rows = await db
        .rawQuery('SELECT DISTINCT entity FROM rows WHERE pushed = 0');
    return rows.map((r) => r['entity'] as String).toSet();
  }

  Future<int> count(String entity) async {
    final rows = await db.rawQuery(
        'SELECT COUNT(*) AS c FROM rows WHERE entity = ? AND deleted = 0',
        [entity]);
    return (rows.first['c'] as int?) ?? 0;
  }

  // ---------------------------------------------------------------------
  // Writes
  // ---------------------------------------------------------------------

  /// Insert or replace a row. [markDirty]=true means it carries local
  /// changes that must be pushed (pushed=0); pulls use pushed=1.
  Future<void> put(String entity, Map<String, dynamic> row,
      {bool pushed = true, bool deleted = false}) async {
    final id = row['id']?.toString();
    if (id == null) return;
    await db.insert(
      'rows',
      {
        'entity': entity,
        'id': id,
        'user_id': row['user_id']?.toString(),
        'updated_at': row['updated_at']?.toString() ??
            DateTime.now().toUtc().toIso8601String(),
        'data': jsonEncode(row),
        'deleted': deleted ? 1 : 0,
        'pushed': pushed ? 1 : 0,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Merge [updates] into an existing local row (keeps unknown columns) and
  /// mark it dirty for push.
  Future<void> putMerge(
      String entity, String id, Map<String, dynamic> updates) async {
    final existing = await db.query('rows',
        where: 'entity = ? AND id = ?', whereArgs: [entity, id]);
    final base = existing.isEmpty
        ? <String, dynamic>{'id': id}
        : Map<String, dynamic>.from(jsonDecode(existing.first['data'] as String)
            as Map);
    base.addAll(updates);
    base['updated_at'] = DateTime.now().toUtc().toIso8601String();
    await put(entity, base, pushed: false);
  }

  Future<void> markPushed(String entity, String id) async {
    await db.update('rows', {'pushed': 1},
        where: 'entity = ? AND id = ?', whereArgs: [entity, id]);
  }

  Future<void> markDeleted(String entity, String id) async {
    await db.update('rows', {'deleted': 1, 'pushed': 0},
        where: 'entity = ? AND id = ?', whereArgs: [entity, id]);
  }

  /// Drop a tombstone/row once its delete reached the server.
  Future<void> removeRow(String entity, String id) async {
    await db.delete('rows', where: 'entity = ? AND id = ?',
        whereArgs: [entity, id]);
  }

  Future<void> clearAll() async {
    await db.delete('rows');
    await db.delete('meta');
  }

  // ---------------------------------------------------------------------
  // Meta (watermarks, bootstrap flags)
  // ---------------------------------------------------------------------

  Future<String?> getMeta(String key) async {
    final rows =
        await db.query('meta', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> setMeta(String key, String value) async {
    await db.insert('meta', {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Map<String, dynamic> _toRow(Map<String, Object?> record) {
    final data =
        Map<String, dynamic>.from(jsonDecode(record['data'] as String) as Map);
    data['__deleted'] = (record['deleted'] as int?) == 1;
    data['__pushed'] = (record['pushed'] as int?) == 1;
    return data;
  }
}
