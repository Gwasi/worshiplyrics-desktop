import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:file_picker/file_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../data/local_db.dart';
import '../data/sync_service.dart';
import '../models/canvas.dart';
import '../models/content_models.dart';

final _uuid = const Uuid();
String _nowIso() => DateTime.now().toUtc().toIso8601String();
String? _sessionUserId() =>
    Supabase.instance.client.auth.currentUser?.id;

/// Local-first data access. Reads come from [LocalDb] (works offline);
/// writes land locally first and are pushed by [SyncService] when online.
class LocalServices {
  LocalServices._();
  static final LocalServices instance = LocalServices._();

  LocalDb get db => LocalDb.instance;

  Map<String, Profile> _profilesMap(Iterable<Map<String, dynamic>> rows) {
    final map = <String, Profile>{};
    for (final r in rows) {
      final uid = r['user_id'] as String?;
      if (uid != null) map[uid] = Profile.fromRow(r);
    }
    return map;
  }

  Future<Map<String, Profile>> profiles() async =>
      _profilesMap(await db.allRows('profiles'));
}

// ---------------------------------------------------------------------------
// Lyrics
// ---------------------------------------------------------------------------

class LyricsService {
  LyricsService();
  LocalDb get _db => LocalDb.instance;

  Future<List<Lyric>> fetchAll({Map<String, Profile>? profiles}) async {
    final rows = await _db.allRows('lyrics');
    final profilesMap = profiles ?? await LocalServices.instance.profiles();
    final list = rows.map((r) => Lyric.fromRow(r)).toList();
    for (final l in list) {
      l.userDisplayName = profilesMap[l.userId]?.displayName;
    }
    return list;
  }

  Future<int> countForUser(String userId) async {
    final rows = await _db.allRows('lyrics');
    return rows.where((r) => r['user_id'] == userId).length;
  }

  Future<Lyric> create(Map<String, dynamic> data) async {
    final row = <String, dynamic>{
      'created_at': _nowIso(),
      'updated_at': _nowIso(),
      'user_id': data['user_id'] ?? _sessionUserId(),
      ...data,
      'id': data['id'] ?? _uuid.v4(),
    };
    await _db.put('lyrics', row, pushed: false);
    SyncService.instance.schedulePush();
    return Lyric.fromRow(row);
  }

  Future<Lyric> update(String id, Map<String, dynamic> data) async {
    await _db.putMerge('lyrics', id, data);
    SyncService.instance.schedulePush();
    final row = await _db.row('lyrics', id);
    return Lyric.fromRow(row ?? {'id': id, ...data});
  }

  Future<void> delete(String id) async {
    await _db.markDeleted('lyrics', id);
    SyncService.instance.schedulePush();
  }

  Future<Lyric?> byId(String id) async {
    final row = await _db.row('lyrics', id);
    return row == null ? null : Lyric.fromRow(row);
  }
}

// ---------------------------------------------------------------------------
// Chord sheets
// ---------------------------------------------------------------------------

class ChordsService {
  ChordsService();
  LocalDb get _db => LocalDb.instance;

  Future<List<ChordSheet>> fetchAll() async {
    final rows = await _db.allRows('chord_sheets');
    final profiles = await LocalServices.instance.profiles();
    final list = rows.map((r) => ChordSheet.fromRow(r)).toList();
    for (final s in list) {
      s.userDisplayName = profiles[s.userId]?.displayName;
    }
    return list;
  }

  Future<List<ChordSheet>> fetchPublic() async {
    final rows = await _db.allRows('chord_sheets');
    return rows
        .where((r) => r['is_public'] == true)
        .map((r) => ChordSheet.fromRow(r))
        .toList();
  }

  Future<ChordSheet?> byId(String id) async {
    final row = await _db.row('chord_sheets', id);
    return row == null ? null : ChordSheet.fromRow(row);
  }

  Future<ChordSheet> create(Map<String, dynamic> data) async {
    final row = <String, dynamic>{
      'id': data['id'] ?? _uuid.v4(),
      'created_at': _nowIso(),
      'updated_at': _nowIso(),
      'user_id': data['user_id'] ?? _sessionUserId(),
      ...data,
    };
    await _db.put('chord_sheets', row, pushed: false);
    SyncService.instance.schedulePush();
    return ChordSheet.fromRow(row);
  }

  Future<ChordSheet> update(String id, Map<String, dynamic> data) async {
    await _db.putMerge('chord_sheets', id, data);
    SyncService.instance.schedulePush();
    final row = await _db.row('chord_sheets', id);
    return ChordSheet.fromRow(row ?? {'id': id, ...data});
  }

  Future<void> delete(String id) async {
    await _db.markDeleted('chord_sheets', id);
    SyncService.instance.schedulePush();
  }
}

// ---------------------------------------------------------------------------
// Canvases (decks & hymns)
// ---------------------------------------------------------------------------

class CanvasesService {
  CanvasesService();
  LocalDb get _db => LocalDb.instance;

  Future<List<Canvas>> fetchMine(CanvasKind kind, String userId) async {
    final rows = await _db.allRows('canvases');
    return rows
        .where((r) =>
            r['kind'] == kind.name &&
            (r['user_id'] == userId || r['user_id'] == null))
        .map((r) => Canvas.fromRow(r))
        .toList();
  }

  Future<List<Canvas>> fetchPublic(CanvasKind kind) async {
    final rows = await _db.allRows('canvases');
    return rows
        .where((r) => r['is_public'] == true && r['kind'] == kind.name)
        .map((r) => Canvas.fromRow(r))
        .toList();
  }

  Future<Canvas?> byId(String id) async {
    final row = await _db.row('canvases', id);
    return row == null ? null : Canvas.fromRow(row);
  }

  Future<Canvas> create({
    required CanvasKind kind,
    required String userId,
    String? title,
    List<Slide>? slides,
  }) async {
    return createFull(
      kind: kind,
      userId: userId,
      title: title ?? (kind == CanvasKind.hymn ? 'Untitled Hymn' : 'Untitled Deck'),
      slides: slides ?? const [],
    );
  }

  Future<Canvas> createFull({
    required CanvasKind kind,
    required String userId,
    String? title,
    List<Slide>? slides,
    bool isPublic = false,
    String? hymnNumber,
    String? language,
  }) async {
    final row = <String, dynamic>{
      'id': _uuid.v4(),
      'user_id': userId,
      'kind': kind.name,
      'title': title ?? (kind == CanvasKind.hymn ? 'Untitled Hymn' : 'Untitled Deck'),
      'slides': (slides ?? const <Slide>[])
          .map((s) => s.toJson())
          .toList(),
      'elements': <dynamic>[],
      'background': <String, dynamic>{},
      'width': 1920,
      'height': 1080,
      'is_public': isPublic,
      'hymn_number': hymnNumber,
      'language': language ?? 'English',
      'created_at': _nowIso(),
      'updated_at': _nowIso(),
    };
    await _db.put('canvases', row, pushed: false);
    SyncService.instance.schedulePush();
    return Canvas.fromRow(row);
  }

  Future<Canvas> update(String id, Map<String, dynamic> updates) async {
    // Supabase's width/height columns are INTEGER; a double (1080.0) is
    // rejected with 22P02 and would fail the push forever.
    final fixed = Map<String, dynamic>.from(updates);
    for (final k in const ['width', 'height']) {
      final v = fixed[k];
      if (v is double) fixed[k] = v.round();
    }
    await _db.putMerge('canvases', id, fixed);
    SyncService.instance.schedulePush();
    final row = await _db.row('canvases', id);
    return Canvas.fromRow(row ?? {'id': id, ...fixed});
  }

  Future<void> delete(String id) async {
    await _db.markDeleted('canvases', id);
    SyncService.instance.schedulePush();
  }

  /// Duplication preserves kind (project rule) and elements.
  Future<Canvas> duplicate(Canvas source, String userId) async {
    final row = <String, dynamic>{
      'id': _uuid.v4(),
      'user_id': userId,
      'kind': source.kind.name,
      'title': '${source.title} (Copy)',
      'slides': source.slides
          .map((s) => Slide(
                id: newId(),
                elements: s.elements.map((e) {
                  final json = Map<String, dynamic>.from(e.toJson());
                  json['id'] = newId();
                  return CanvasElement.fromJson(json);
                }).toList(),
                background: CanvasBackground(
                  color: s.background.color,
                  imageUrl: s.background.imageUrl,
                  youtubeUrl: s.background.youtubeUrl,
                ),
                transition: s.transition,
              ))
          .map((s) => s.toJson())
          .toList(),
      'width': source.width,
      'height': source.height,
      'is_public': false,
      'hymn_number': source.hymnNumber,
      'language': source.language ?? 'English',
      'created_at': _nowIso(),
      'updated_at': _nowIso(),
    };
    await _db.put('canvases', row, pushed: false);
    SyncService.instance.schedulePush();
    return Canvas.fromRow(row);
  }

  Future<List<Canvas>> fetchByLanguage(CanvasKind kind, String language) async {
    final rows = await _db.allRows('canvases');
    return rows
        .where((r) =>
            r['kind'] == kind.name && r['language'] == language)
        .map((r) => Canvas.fromRow(r))
        .toList();
  }
}

// ---------------------------------------------------------------------------
// Favorites
// ---------------------------------------------------------------------------

class FavoritesService {
  FavoritesService();
  LocalDb get _db => LocalDb.instance;

  Future<Set<String>> favoriteLyricIds(String userId) async {
    final rows = await _db.allRows('favorite_lyrics');
    return rows
        .where((r) => r['user_id'] == userId)
        .map((r) => r['lyrics_id'] as String)
        .toSet();
  }

  Future<Set<String>> favoriteChordIds(String userId) async {
    final rows = await _db.allRows('favorite_chords');
    return rows
        .where((r) => r['user_id'] == userId)
        .map((r) => r['chord_sheet_id'] as String)
        .toSet();
  }

  Future<void> toggleLyricFavorite(
      String userId, String lyricId, bool currentlyFav) async {
    if (currentlyFav) {
      final rows = await _db.allRows('favorite_lyrics');
      for (final r in rows) {
        if (r['user_id'] == userId && r['lyrics_id'] == lyricId) {
          await _db.markDeleted('favorite_lyrics', r['id'] as String);
        }
      }
    } else {
      await _db.put(
          'favorite_lyrics',
          {
            'id': _uuid.v4(),
            'user_id': userId,
            'lyrics_id': lyricId,
            'created_at': _nowIso(),
            'updated_at': _nowIso(),
          },
          pushed: false);
    }
    SyncService.instance.schedulePush();
  }

  Future<void> toggleChordFavorite(
      String userId, String chordId, bool currentlyFav) async {
    if (currentlyFav) {
      final rows = await _db.allRows('favorite_chords');
      for (final r in rows) {
        if (r['user_id'] == userId && r['chord_sheet_id'] == chordId) {
          await _db.markDeleted('favorite_chords', r['id'] as String);
        }
      }
    } else {
      await _db.put(
          'favorite_chords',
          {
            'id': _uuid.v4(),
            'user_id': userId,
            'chord_sheet_id': chordId,
            'created_at': _nowIso(),
            'updated_at': _nowIso(),
          },
          pushed: false);
    }
    SyncService.instance.schedulePush();
  }
}

// ---------------------------------------------------------------------------
// Posts, comments, likes
// ---------------------------------------------------------------------------

class PostsService {
  PostsService();
  LocalDb get _db => LocalDb.instance;

  Future<List<Post>> fetchFeed(
      [Future<Map<String, Profile>> Function(Iterable<String>)?
          profilesOf]) async {
    final posts = await _db.allRows('posts');
    final comments = await _db.allRows('post_comments');
    final likes = await _db.allRows('post_likes');
    final profiles = await LocalServices.instance.profiles();

    final likeCounts = <String, int>{};
    final myLikes = <String>{};
    for (final l in likes) {
      final pid = l['post_id'] as String?;
      if (pid == null) continue;
      likeCounts[pid] = (likeCounts[pid] ?? 0) + 1;
      myLikes.add('$pid:${l['user_id']}');
    }
    final commentCounts = <String, int>{};
    for (final c in comments) {
      final pid = c['post_id'] as String?;
      if (pid == null) continue;
      commentCounts[pid] = (commentCounts[pid] ?? 0) + 1;
    }

    final list = posts.map((r) => Post.fromRow(r)).toList();
    for (final p in list) {
      p.authorDisplayName = profiles[p.userId]?.displayName;
      p.authorPhoto = profiles[p.userId]?.profilePhoto;
      p.likeCount = likeCounts[p.id] ?? 0;
      p.commentCount = commentCounts[p.id] ?? 0;
      p.likedByMe = myLikes.contains('${p.id}:${_sessionUserId()}');
    }
    return list;
  }

  Future<Post> createPost(String userId, String content) async {
    final row = {
      'id': _uuid.v4(),
      'user_id': userId,
      'content': content,
      'created_at': _nowIso(),
      'updated_at': _nowIso(),
    };
    await _db.put('posts', row, pushed: false);
    debugPrint('[news] createPost persisted id=${row['id']}');
    SyncService.instance.schedulePush();
    return Post.fromRow(row);
  }

  Future<void> deletePost(String postId) async {
    await _db.markDeleted('posts', postId);
    debugPrint('[news] deletePost marked id=$postId');
    SyncService.instance.schedulePush();
  }

  Future<void> toggleLike(String userId, String postId, bool liked) async {
    if (liked) {
      final rows = await _db.allRows('post_likes');
      for (final r in rows) {
        if (r['user_id'] == userId && r['post_id'] == postId) {
          await _db.markDeleted('post_likes', r['id'] as String);
        }
      }
    } else {
      await _db.put(
          'post_likes',
          {
            'id': _uuid.v4(),
            'user_id': userId,
            'post_id': postId,
            'created_at': _nowIso(),
            'updated_at': _nowIso(),
          },
          pushed: false);
    }
    SyncService.instance.schedulePush();
  }

  Future<List<PostComment>> fetchComments(String postId) async {
    final rows = await _db.allRows('post_comments');
    final replies = await _db.allRows('post_comment_replies');
    final profiles = await LocalServices.instance.profiles();
    final comments =
        rows.where((r) => r['post_id'] == postId).map((r) => PostComment.fromRow(r)).toList();
    for (final c in comments) {
      c.authorDisplayName = profiles[c.userId]?.displayName;
      c.authorPhoto = profiles[c.userId]?.profilePhoto;
      c.replies = replies
          .where((r) => r['comment_id'] == c.id)
          .map((r) => PostCommentReply.fromRow(r))
          .toList();
      for (final rep in c.replies) {
        rep.authorDisplayName = profiles[rep.userId]?.displayName;
        rep.authorPhoto = profiles[rep.userId]?.profilePhoto;
      }
    }
    return comments;
  }

  Future<void> addComment(String userId, String postId, String content) async {
    await _db.put(
        'post_comments',
        {
          'id': _uuid.v4(),
          'user_id': userId,
          'post_id': postId,
          'content': content,
          'created_at': _nowIso(),
          'updated_at': _nowIso(),
        },
        pushed: false);
    SyncService.instance.schedulePush();
  }

  Future<void> addReply(
      String userId, String commentId, String content) async {
    await _db.put(
        'post_comment_replies',
        {
          'id': _uuid.v4(),
          'user_id': userId,
          'comment_id': commentId,
          'content': content,
          'created_at': _nowIso(),
          'updated_at': _nowIso(),
        },
        pushed: false);
    SyncService.instance.schedulePush();
  }

  Future<void> deleteComment(String id) async {
    await _db.markDeleted('post_comments', id);
    SyncService.instance.schedulePush();
  }

  Future<void> deleteReply(String id) async {
    await _db.markDeleted('post_comment_replies', id);
    SyncService.instance.schedulePush();
  }
}

// ---------------------------------------------------------------------------
// Song comments (lyrics / chord sheets)
// ---------------------------------------------------------------------------

class SongCommentsService {
  SongCommentsService();
  LocalDb get _db => LocalDb.instance;

  Future<List<SongComment>> fetchForLyric(String lyricsId) async {
    final rows = await _db.allRows('comments');
    final profiles = await LocalServices.instance.profiles();
    return rows
        .where((r) => r['lyrics_id'] == lyricsId)
        .map((r) => SongComment.fromRow(r))
        .toList();
  }

  Future<List<SongComment>> fetchForChord(String chordSheetId) async {
    final rows = await _db.allRows('comments');
    return rows
        .where((r) => r['chord_sheet_id'] == chordSheetId)
        .map((r) => SongComment.fromRow(r))
        .toList();
  }

  Future<void> add({
    required String userId,
    required String content,
    String? lyricsId,
    String? chordSheetId,
  }) async {
    await _db.put(
        'comments',
        {
          'id': _uuid.v4(),
          'user_id': userId,
          'content': content,
          if (lyricsId != null) 'lyrics_id': lyricsId,
          if (chordSheetId != null) 'chord_sheet_id': chordSheetId,
          'created_at': _nowIso(),
          'updated_at': _nowIso(),
        },
        pushed: false);
    SyncService.instance.schedulePush();
  }

  Future<void> delete(String id) async {
    await _db.markDeleted('comments', id);
    SyncService.instance.schedulePush();
  }
}

// ---------------------------------------------------------------------------
// Slideshow queue (custom text/background stay in local prefs as before)
// ---------------------------------------------------------------------------

class SlideshowService {
  SlideshowService();
  LocalDb get _db => LocalDb.instance;
  static const customDataKey = 'slideshow_custom_data';

  Future<List<SlideshowQueueItem>> fetchQueue(String userId) async {
    final rows = await _db.allRows('slideshow_queue');
    final list = rows
        .where((r) => r['user_id'] == userId)
        .map((r) => SlideshowQueueItem.fromRow(r))
        .toList();
    list.sort((a, b) => a.position.compareTo(b.position));
    return list;
  }

  Future<void> add({
    required String userId,
    required String itemType,
    String? lyricsId,
    String? canvasId,
    required int position,
  }) async {
    await _db.put(
        'slideshow_queue',
        {
          'id': _uuid.v4(),
          'user_id': userId,
          'item_type': itemType,
          'lyrics_id': lyricsId,
          'canvas_id': canvasId,
          'position': position,
          'created_at': _nowIso(),
          'updated_at': _nowIso(),
        },
        pushed: false);
    SyncService.instance.schedulePush();
  }

  Future<void> remove(String id) async {
    await _db.markDeleted('slideshow_queue', id);
    SyncService.instance.schedulePush();
  }

  Future<void> clear(String userId) async {
    final rows = await _db.allRows('slideshow_queue');
    for (final r in rows) {
      if (r['user_id'] == userId) {
        await _db.markDeleted('slideshow_queue', r['id'] as String);
      }
    }
    SyncService.instance.schedulePush();
  }

  Future<void> updatePositions(List<String> idsInOrder) async {
    for (var i = 0; i < idsInOrder.length; i++) {
      await _db.putMerge('slideshow_queue', idsInOrder[i], {'position': i});
    }
    SyncService.instance.schedulePush();
  }
}

// ---------------------------------------------------------------------------
// Image upload (needs network by definition)
// ---------------------------------------------------------------------------

class UploadService {
  UploadService();
  final _client = Supabase.instance.client;
  static const maxSizeMb = 32;

  /// Picks an image file and uploads it; returns the public URL.
  Future<String?> pickAndUpload() async {
    final picked = await _pick();
    if (picked == null) return null;
    return uploadBytes(picked.$1, picked.$2, picked.$3);
  }

  /// Picks an image: uploads when online; when the upload fails (offline)
  /// the bytes are parked in the app documents dir and the LOCAL PATH is
  /// returned instead. [PendingUploadsService] swaps the path for the real
  /// URL on reconnect; elements render local files in the meantime.
  Future<String?> pickOrQueue() async {
    final picked = await _pick();
    if (picked == null) return null;
    final bytes = picked.$1;
    final mime = picked.$2;
    final name = picked.$3;
    try {
      return await uploadBytes(bytes, mime, name);
    } catch (e) {
      final dir = Directory(p.join(
          (await getApplicationDocumentsDirectory()).path,
          'pending_uploads'));
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final id = const Uuid().v4();
      final ext = p.extension(name).isEmpty ? '.jpg' : p.extension(name);
      final path = p.join(dir.path, '$id$ext');
      File(path).writeAsBytesSync(bytes);
      debugPrint('[uploads] offline — parked $id; will upload on reconnect');
      return path;
    }
  }

  Future<(Uint8List, String, String)?> _pick() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
    );
    if (result == null || result.files.isEmpty) return null;
    final file = result.files.first;
    final bytes = file.bytes;
    if (bytes == null) throw Exception('Could not read file');
    if (bytes.lengthInBytes > maxSizeMb * 1024 * 1024) {
      throw Exception('Image must be smaller than ${maxSizeMb}MB');
    }
    return (bytes, _mimeFor(file.extension ?? file.name), file.name);
  }

  /// Uploads raw bytes via the imgbb-upload edge function; public URL back.
  Future<String> uploadBytes(
      List<int> bytes, String mime, String name) async {
    final dataUrl = 'data:$mime;base64,${base64Encode(bytes)}';
    final response = await _client.functions.invoke(
      'imgbb-upload',
      body: {'image': dataUrl, 'name': name},
    );
    final data = response.data;
    if (data is Map) {
      final url = data['url'] ?? data['display_url'];
      if (url != null) return url as String;
      throw Exception(data['error']?.toString() ?? 'Upload failed');
    }
    throw Exception('Upload failed');
  }

  static String _mimeFor(String ext) {
    switch (ext.toLowerCase().replaceAll('.', '')) {
      case 'png':
        return 'image/png';
      case 'gif':
        return 'image/gif';
      case 'webp':
        return 'image/webp';
      default:
        return 'image/jpeg';
    }
  }
}
