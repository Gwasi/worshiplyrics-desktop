import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/sync_service.dart';
import '../models/content_models.dart';

/// Auth + role + profile state, mirroring useAuth/useUserRole and the
/// profile fetch in App.tsx.
class AuthService extends ChangeNotifier {
  AuthService() {
    _init();
  }

  final _client = Supabase.instance.client;
  AuthState? _lastState;

  User? user;
  Session? session;
  bool loading = true;
  UserRole role = UserRole.user;
  String? displayName;
  String? profilePhoto;

  bool get isAuthenticated => user != null;
  bool get isAdmin => role == UserRole.admin;
  bool get isModerator => role == UserRole.moderator;
  bool get hasAdminAccess => isAdmin || isModerator;
  String get userId => user?.id ?? '';

  Future<void> _init() async {
    _client.auth.onAuthStateChange.listen((state) {
      debugPrint('[auth] event=${state.event} '
          'session=${state.session?.user?.email ?? 'null'}');
      _lastState = state;
      session = state.session;
      user = state.session?.user;
      loading = false;
      notifyListeners();
      SyncService.instance.handleAuth(user);
      if (user != null) {
        _loadRoleAndProfile();
      } else {
        role = UserRole.user;
        displayName = null;
        profilePhoto = null;
        notifyListeners();
      }
    });
    final existing = await _client.auth.getSession();
    session = existing;
    user = existing?.user;
    loading = false;
    notifyListeners();
    SyncService.instance.handleAuth(user);
    if (user != null) await _loadRoleAndProfile();
  }

  Future<void> _loadRoleAndProfile() async {
    final id = user?.id;
    if (id == null) return;
    try {
      final row = await _client
          .from('user_roles')
          .select('role')
          .eq('user_id', id)
          .maybeSingle();
      role = userRoleFromString(row?['role'] as String?);
    } catch (_) {
      role = UserRole.user;
    }
    await refreshProfile();
    notifyListeners();
  }

  Future<void> refreshProfile() async {
    final id = user?.id;
    if (id == null) return;
    try {
      final row = await _client
          .from('profiles')
          .select('profile_photo, display_name')
          .eq('user_id', id)
          .maybeSingle();
      displayName = row?['display_name'] as String? ?? '';
      profilePhoto = row?['profile_photo'] as String? ?? '';
      if (displayName!.isEmpty) {
        displayName = user?.userMetadata?['display_name'] as String?;
      }
      if ((profilePhoto ?? '').isEmpty) {
        profilePhoto = user?.userMetadata?['avatar_url'] as String? ?? '';
      }
    } catch (_) {
      // keep previous values
    }
  }

  String get initials {
    final name = displayName ??
        user?.userMetadata?['display_name'] as String? ??
        (user?.email?.split('@').first ?? 'U');
    return name.isEmpty ? 'U' : name[0].toUpperCase();
  }

  Future<void> signIn(String email, String password) async {
    await _client.auth.signInWithPassword(email: email, password: password);
  }

  Future<void> signUp({
    required String email,
    required String password,
    required String displayName,
  }) async {
    await _client.auth.signUp(
      email: email,
      password: password,
      data: {'display_name': displayName},
    );
  }

  Future<void> sendPasswordReset(String email) async {
    await _client.auth.resetPasswordForEmail(email);
  }

  Future<void> updateUser(UserAttributes attributes) async {
    await _client.auth.updateUser(attributes);
  }

  Future<void> updateDisplayName(String name) async {
    await _client.auth.updateUser(UserAttributes(data: {'display_name': name}));
    final id = user?.id;
    if (id != null) {
      await _client
          .from('profiles')
          .update({'display_name': name})
          .eq('user_id', id);
    }
    displayName = name;
    notifyListeners();
  }

  Future<void> updateEmail(String newEmail) async {
    await _client.auth.updateUser(UserAttributes(email: newEmail));
  }

  Future<void> updatePassword(String newPassword) async {
    await _client.auth.updateUser(UserAttributes(password: newPassword));
  }

  Future<void> signOut() async {
    await _client.auth.signOut();
  }
}
