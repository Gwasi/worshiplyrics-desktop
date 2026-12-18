import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../data/local_db.dart';
import '../data/sync_service.dart';
import '../models/content_models.dart';

final _uuid = const Uuid();
String _nowIso() => DateTime.now().toUtc().toIso8601String();

/// App settings (logo_url, site_title, …) — mirrors useAppSettings.
/// Local-first: reads/writes the offline cache; sync pushes/pulls.
class SettingsService extends ChangeNotifier {
  SettingsService() {
    SyncService.instance.onSynced.add(fetch);
    fetch();
  }

  final Map<String, String> settings = {};
  List<AppSetting> allSettings = [];
  bool loading = true;

  String getSetting(String key, [String fallback = '']) =>
      settings[key] ?? fallback;

  Future<void> fetch() async {
    try {
      final rows = await LocalDb.instance.allRows('app_settings');
      rows.sort((a, b) =>
          (a['key'] as String? ?? '').compareTo(b['key'] as String? ?? ''));
      allSettings = rows.map((r) => AppSetting.fromRow(r)).toList();
      settings.clear();
      for (final s in allSettings) {
        settings[s.key] = s.value ?? '';
      }
    } catch (_) {
      // Non-fatal: defaults are used.
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>?> _rowByKey(String key) async {
    final rows = await LocalDb.instance.allRows('app_settings');
    for (final r in rows) {
      if (r['key'] == key) return r;
    }
    return null;
  }

  Future<void> updateSetting(String key, String value) async {
    final existing = await _rowByKey(key);
    if (existing == null) {
      await LocalDb.instance.put(
          'app_settings',
          {
            'id': _uuid.v4(),
            'key': key,
            'value': value,
            'created_at': _nowIso(),
            'updated_at': _nowIso(),
          },
          pushed: false);
    } else {
      await LocalDb.instance
          .putMerge('app_settings', existing['id'] as String, {'value': value});
    }
    SyncService.instance.schedulePush();
    await fetch();
  }

  /// Updates a setting row by its primary key id
  /// (mirrors pages/AppSettings.tsx updateSetting).
  Future<void> updateSettingById(String id, String value) async {
    await LocalDb.instance
        .putMerge('app_settings', id, {'value': value});
    SyncService.instance.schedulePush();
    await fetch();
  }

  /// Inserts a brand-new setting row (pages/AppSettings.tsx createSetting).
  Future<void> createSetting({
    required String key,
    required String value,
    String settingType = 'text',
    String description = '',
  }) async {
    await LocalDb.instance.put(
        'app_settings',
        {
          'id': _uuid.v4(),
          'key': key,
          'value': value,
          'setting_type': settingType,
          'description': description,
          'created_at': _nowIso(),
          'updated_at': _nowIso(),
        },
        pushed: false);
    SyncService.instance.schedulePush();
    await fetch();
  }

  /// Deletes a setting row by id (pages/AppSettings.tsx deleteSetting).
  Future<void> deleteSetting(String id) async {
    await LocalDb.instance.markDeleted('app_settings', id);
    SyncService.instance.schedulePush();
    await fetch();
  }
}

/// Custom content blocks (footer disclaimer, etc.) — mirrors useCustomContent.
/// Local-first.
class CustomContentService {
  CustomContentService() {
    SyncService.instance.onSynced.add(fetch);
    fetch();
  }

  List<CustomContent> _items = [];

  Future<void> fetch() async {
    try {
      final rows = await LocalDb.instance.allRows('custom_content');
      _items = rows.map((r) => CustomContent.fromRow(r)).toList();
    } catch (_) {}
  }

  CustomContent? getContentByKey(String key) {
    for (final item in _items) {
      if (item.key == key && item.isActive) return item;
    }
    return null;
  }

  Future<List<CustomContent>> fetchAll() async {
    await fetch();
    return _items;
  }

  Future<Map<String, dynamic>?> _rowByKey(String key) async {
    final rows = await LocalDb.instance.allRows('custom_content');
    for (final r in rows) {
      if (r['key'] == key) return r;
    }
    return null;
  }

  Future<void> upsert(String key, String title, String content,
      {bool isActive = true}) async {
    final existing = await _rowByKey(key);
    if (existing == null) {
      await LocalDb.instance.put(
          'custom_content',
          {
            'id': _uuid.v4(),
            'key': key,
            'title': title,
            'content': content,
            'is_active': isActive,
            'created_at': _nowIso(),
            'updated_at': _nowIso(),
          },
          pushed: false);
    } else {
      await LocalDb.instance.putMerge(
          'custom_content', existing['id'] as String,
          {'title': title, 'content': content, 'is_active': isActive});
    }
    SyncService.instance.schedulePush();
    await fetch();
  }

  /// Updates a row by its unique key — mirrors useCustomContent.updateContent
  /// (admin panel home-page / content editors).
  Future<void> updateByKey(String key, Map<String, dynamic> updates) async {
    final existing = await _rowByKey(key);
    if (existing != null) {
      await LocalDb.instance
          .putMerge('custom_content', existing['id'] as String, updates);
      SyncService.instance.schedulePush();
      await fetch();
    }
  }
}

/// Database-driven navigation items — mirrors useNavigationItems. Local-first.
class NavigationService {
  NavigationService();

  Future<List<NavigationItem>> fetch() async {
    final rows = await LocalDb.instance.allRows('navigation_items');
    final list = rows.map((r) => NavigationItem.fromRow(r)).toList();
    list.sort((a, b) => a.position.compareTo(b.position));
    return list;
  }

  Future<void> updateItem(String id, Map<String, dynamic> updates) async {
    await LocalDb.instance.putMerge('navigation_items', id, updates);
    SyncService.instance.schedulePush();
  }

  Future<void> addItem(Map<String, dynamic> item) async {
    final row = Map<String, dynamic>.from(item)
      ..['id'] = item['id'] ?? _uuid.v4()
      ..['created_at'] = _nowIso()
      ..['updated_at'] = _nowIso();
    await LocalDb.instance.put('navigation_items', row, pushed: false);
    SyncService.instance.schedulePush();
  }

  Future<void> deleteItem(String id) async {
    await LocalDb.instance.markDeleted('navigation_items', id);
    SyncService.instance.schedulePush();
  }
}

/// Profiles helpers — display names/photos for lists. Local-first with an
/// online top-up for ids missing from the cache.
class ProfilesService {
  ProfilesService();
  final _client = Supabase.instance.client;

  Future<Map<String, Profile>> byUserIds(Iterable<String> userIds) async {
    final ids = userIds.toSet();
    if (ids.isEmpty) return {};
    final rows = await LocalDb.instance.allRows('profiles');
    final result = <String, Profile>{};
    final missing = <String>[];
    for (final r in rows) {
      final uid = r['user_id'] as String?;
      if (uid != null && ids.contains(uid)) {
        result[uid] = Profile.fromRow(r);
      }
    }
    for (final id in ids) {
      if (!result.containsKey(id)) missing.add(id);
    }
    if (missing.isNotEmpty) {
      try {
        final remote = await _client
            .from('profiles')
            .select('id, user_id, display_name, profile_photo, status')
            .inFilter('user_id', missing);
        for (final r in remote) {
          final uid = r['user_id'] as String;
          result[uid] = Profile.fromRow(r);
          await LocalDb.instance
              .put('profiles', Map<String, dynamic>.from(r), pushed: true);
        }
      } catch (_) {
        // Offline and not cached — callers fall back to 'Anonymous'.
      }
    }
    return result;
  }

  Future<Profile?> byUserId(String userId) async {
    final map = await byUserIds([userId]);
    return map[userId];
  }
}

// ---------------------------------------------------------------------------
// Admin panel (src/pages/AdminPanel.tsx + useAdminActions + edge function)
// ---------------------------------------------------------------------------

/// A contact_messages row (footer "Contact Us" form inbox).
class ContactMessage {
  ContactMessage({
    required this.id,
    this.userId,
    required this.name,
    required this.email,
    this.subject,
    required this.message,
    this.isRead = false,
    this.createdAt,
  });

  final String id;
  final String? userId;
  String name;
  String email;
  String? subject;
  String message;
  bool isRead;
  DateTime? createdAt;

  factory ContactMessage.fromRow(Map<String, dynamic> row) => ContactMessage(
        id: row['id'] as String,
        userId: row['user_id'] as String?,
        name: row['name'] as String? ?? '',
        email: row['email'] as String? ?? '',
        subject: row['subject'] as String?,
        message: row['message'] as String? ?? '',
        isRead: row['is_read'] as bool? ?? false,
        createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
      );
}

/// A profiles row plus the user's role from user_roles (users tab).
class AdminUserEntry {
  AdminUserEntry({
    required this.profileId,
    required this.userId,
    this.displayName,
    this.createdAt,
    this.role = 'user',
  });

  final String profileId; // profiles.id
  final String userId; // auth user id (profiles.user_id)
  String? displayName;
  DateTime? createdAt;
  String role; // 'admin' | 'moderator' | 'user'
}

/// A canvases row summarised for the admin decks tab.
class AdminDeck {
  AdminDeck({
    required this.id,
    this.title,
    required this.userId,
    required this.isPublic,
    this.createdAt,
    this.slideCount = 0,
    this.userDisplayName,
  });

  final String id;
  String? title;
  final String userId;
  final bool isPublic;
  final DateTime? createdAt;
  final int slideCount;
  String? userDisplayName;
}

/// Result of an admin-user-actions edge function call.
class AdminActionOutcome {
  const AdminActionOutcome({this.error});
  final String? error;
  bool get success => error == null;
}

/// Contact messages inbox — admin-only table (contact_messages).
class ContactMessagesService {
  ContactMessagesService();
  final _client = Supabase.instance.client;

  /// Newest first, capped at 200 like the web admin panel.
  Future<List<ContactMessage>> fetch() async {
    final rows = await _client
        .from('contact_messages')
        .select()
        .order('created_at', ascending: false)
        .limit(200);
    return rows.map((r) => ContactMessage.fromRow(r)).toList();
  }

  Future<void> setRead(String id, bool isRead) async {
    await _client
        .from('contact_messages')
        .update({'is_read': isRead})
        .eq('id', id);
  }

  Future<void> delete(String id) async {
    await _client.from('contact_messages').delete().eq('id', id);
  }
}

/// custom_menu_items CRUD — admin panel navigation section + app settings page.
class CustomMenuItemsService {
  CustomMenuItemsService();
  final _client = Supabase.instance.client;

  /// All menu items (including inactive) ordered by position — admin view,
  /// matching AdminPanel.tsx `select('*').order('position')`.
  Future<List<CustomMenuItem>> fetchAll() async {
    final rows =
        await _client.from('custom_menu_items').select().order('position');
    return rows.map((r) => CustomMenuItem.fromRow(r)).toList();
  }

  Future<void> add({
    required String title,
    required String url,
    String? icon,
    int position = 0,
  }) async {
    await _client.from('custom_menu_items').insert({
      'title': title,
      'url': url,
      'icon': (icon == null || icon.isEmpty) ? null : icon,
      'position': position,
    });
  }

  Future<void> setActive(String id, bool isActive) async {
    await _client
        .from('custom_menu_items')
        .update({'is_active': isActive})
        .eq('id', id);
  }

  Future<void> delete(String id) async {
    await _client.from('custom_menu_items').delete().eq('id', id);
  }
}

/// Admin panel data fetches, user_roles management and the
/// admin-user-actions edge function (ban / unban / reset_password /
/// delete_user). Only admins pass the edge function's role check and the
/// table RLS policies, mirroring the web panel.
class AdminService {
  AdminService();
  final _client = Supabase.instance.client;

  /// Fetches one user's role — mirrors useUserRole's own query + loading.
  Future<UserRole> fetchRole(String userId) async {
    try {
      final row = await _client
          .from('user_roles')
          .select('role')
          .eq('user_id', userId)
          .maybeSingle();
      return userRoleFromString(row?['role'] as String?);
    } catch (_) {
      return UserRole.user;
    }
  }

  /// profiles (newest first) merged with user_roles — the users tab. The web
  /// page intended a user_roles join; roles are fetched separately because
  /// the "Admins can view all roles" RLS policy allows it.
  Future<List<AdminUserEntry>> fetchUsers() async {
    final rows = await _client
        .from('profiles')
        .select('id, user_id, display_name, created_at')
        .order('created_at', ascending: false);
    final roleByUser = <String, String>{};
    try {
      final roleRows = await _client.from('user_roles').select('user_id, role');
      for (final r in roleRows) {
        final uid = r['user_id'] as String?;
        if (uid != null) {
          roleByUser[uid] = r['role'] as String? ?? 'user';
        }
      }
    } catch (_) {
      // Role visibility can fail; default everyone to 'user' like the web.
    }
    return rows
        .map((r) => AdminUserEntry(
              profileId: r['id'] as String,
              userId: r['user_id'] as String,
              displayName: r['display_name'] as String?,
              createdAt: DateTime.tryParse(r['created_at'] as String? ?? ''),
              role: roleByUser[r['user_id'] as String] ?? 'user',
            ))
        .toList();
  }

  /// Mirrors useAdminActions.updateUserRole: delete existing role(s), then
  /// insert the new one.
  Future<void> updateUserRole(String userId, String role) async {
    await _client.from('user_roles').delete().eq('user_id', userId);
    await _client.from('user_roles').insert({'user_id': userId, 'role': role});
  }

  Future<List<ChordSheet>> fetchChordSheets() async {
    final rows = await _client
        .from('chord_sheets')
        .select('id, title, artist, user_id, is_public, created_at')
        .order('created_at', ascending: false);
    return rows.map((r) => ChordSheet.fromRow(r)).toList();
  }

  /// Mirrors useAdminActions.deleteChordSheet.
  Future<void> deleteChordSheet(String id) async {
    await _client.from('chord_sheets').delete().eq('id', id);
  }

  Future<List<Post>> fetchPosts() async {
    final rows = await _client
        .from('posts')
        .select('id, content, user_id, created_at')
        .order('created_at', ascending: false)
        .limit(200);
    return rows.map((r) => Post.fromRow(r)).toList();
  }

  Future<void> deletePost(String id) async {
    await _client.from('posts').delete().eq('id', id);
  }

  /// Canvases (decks) with slide counts + author display names — the web
  /// admin decks tab.
  Future<List<AdminDeck>> fetchDecks() async {
    final rows = await _client
        .from('canvases')
        .select('id, title, user_id, is_public, created_at, slides')
        .order('created_at', ascending: false)
        .limit(200);
    final decks = rows.map((r) {
      final slides = r['slides'];
      return AdminDeck(
        id: r['id'] as String,
        title: r['title'] as String?,
        userId: r['user_id'] as String? ?? '',
        isPublic: r['is_public'] as bool? ?? false,
        createdAt: DateTime.tryParse(r['created_at'] as String? ?? ''),
        slideCount: slides is List ? slides.length : 0,
      );
    }).toList();
    // Author display names (profiles), mirroring the web profileMap with an
    // 'Unknown' fallback.
    final userIds =
        decks.map((d) => d.userId).where((s) => s.isNotEmpty).toSet();
    final names = <String, String?>{};
    if (userIds.isNotEmpty) {
      try {
        final profileRows = await _client
            .from('profiles')
            .select('user_id, display_name')
            .inFilter('user_id', userIds.toList());
        for (final r in profileRows) {
          names[r['user_id'] as String] = r['display_name'] as String?;
        }
      } catch (_) {
        // Leave names empty; fallback below applies.
      }
    }
    for (final d in decks) {
      final n = names[d.userId];
      d.userDisplayName = (n == null || n.isEmpty) ? 'Unknown' : n;
    }
    return decks;
  }

  Future<void> deleteDeck(String id) async {
    await _client.from('canvases').delete().eq('id', id);
  }

  /// All non-Bible lyrics with author display names — mirrors useLyrics'
  /// query used by the admin LyricsList.
  Future<List<Lyric>> fetchAllLyrics() async {
    final rows = await _client
        .from('lyrics')
        .select('*')
        .neq('language', 'Bible')
        .order('updated_at', ascending: false);
    final lyrics = rows.map((r) => Lyric.fromRow(r)).toList();
    final userIds = lyrics
        .map((l) => l.userId)
        .whereType<String>()
        .where((s) => s.isNotEmpty)
        .toSet();
    final names = <String, String>{};
    if (userIds.isNotEmpty) {
      try {
        final profileRows = await _client
            .from('profiles')
            .select('user_id, display_name')
            .inFilter('user_id', userIds.toList());
        for (final r in profileRows) {
          final name = r['display_name'] as String?;
          final uid = r['user_id'] as String?;
          if (uid != null && name != null && name.isNotEmpty) {
            names[uid] = name;
          }
        }
      } catch (_) {
        // Fallback to 'Anonymous' below.
      }
    }
    for (final l in lyrics) {
      l.userDisplayName = names[l.userId] ?? 'Anonymous';
    }
    return lyrics;
  }

  Future<void> deleteLyric(String id) async {
    await _client.from('lyrics').delete().eq('id', id);
  }

  /// Invokes the admin-user-actions edge function. Mirrors AdminPanel.tsx
  /// callAdminAction: both transport errors and `{error: ...}` JSON bodies
  /// (HTTP 4xx/5xx arrive as FunctionException with the decoded body in
  /// `details`) count as failures.
  Future<AdminActionOutcome> runUserAction({
    required String action,
    String? targetUserId,
    String? email,
    String? redirectTo,
  }) async {
    final body = <String, dynamic>{'action': action};
    if (targetUserId != null) body['target_user_id'] = targetUserId;
    if (email != null) body['email'] = email;
    if (redirectTo != null) body['redirect_to'] = redirectTo;
    try {
      final response =
          await _client.functions.invoke('admin-user-actions', body: body);
      final data = response.data;
      if (data is Map && data['error'] != null) {
        return AdminActionOutcome(error: data['error'].toString());
      }
      return const AdminActionOutcome();
    } on FunctionException catch (e) {
      final details = e.details;
      if (details is Map && details['error'] != null) {
        return AdminActionOutcome(error: details['error'].toString());
      }
      return AdminActionOutcome(error: 'Action failed (HTTP ${e.status})');
    } catch (e) {
      return AdminActionOutcome(error: e.toString());
    }
  }
}
