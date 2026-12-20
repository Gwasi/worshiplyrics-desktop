import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/utils.dart';
import '../../models/content_models.dart';
import '../../services/auth_service.dart';
import '../../services/content_services.dart';
import '../../widgets/app_page.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../services/image_cache.dart';

/// Port of src/pages/Profile.tsx — own profile (photo, name, status,
/// password, my lyrics & chord sheets tabs) and public profile view for
/// /user/:userId.
class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, this.userId});
  final String? userId; // viewing another user when set

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _client = Supabase.instance.client;
  final _lyricsService = LyricsService();
  final _chordsService = ChordsService();

  Profile? _profile;
  String? _targetUserId;
  bool _loading = true;
  List<Lyric> _lyrics = [];
  List<ChordSheet> _chordSheets = [];
  int _tab = 0;

  final _displayName = TextEditingController();
  final _status = TextEditingController();
  bool _savingProfile = false;

  bool get _isSelf =>
      _targetUserId == null || _targetUserId == context.read<AuthService>().userId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _displayName.dispose();
    _status.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final auth = context.read<AuthService>();
    setState(() => _loading = true);
    final targetId = widget.userId ?? auth.userId;
    if (targetId == null || targetId.isEmpty) {
      setState(() => _loading = false);
      return;
    }
    try {
      _targetUserId = targetId;
      final profile = await _client
          .from('profiles')
          .select('id, user_id, display_name, profile_photo, status, created_at')
          .eq('user_id', targetId)
          .maybeSingle();
      _profile = profile == null ? null : Profile.fromRow(profile);
      _displayName.text = _profile?.displayName ?? '';
      _status.text = _profile?.status ?? '';

      final allLyrics = await _lyricsService.fetchAll();
      _lyrics = allLyrics
          .where((l) =>
              l.userId == targetId &&
              (l.isPublic || _isSelf))
          .toList();

      final allChords = await _chordsService.fetchAll();
      _chordSheets = allChords
          .where((s) =>
              s.userId == targetId && (s.isPublic || _isSelf))
          .toList();
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _uploadPhoto() async {
    final auth = context.read<AuthService>();
    final user = auth.user;
    if (user == null) return;
    final url = await UploadService().pickAndUpload();
    if (url == null) return;
    // Persist on the profile row (web also mirrors into supabase storage).
    await _client.from('profiles').upsert({
      'user_id': user.id,
      'profile_photo': url,
      if (_profile?.displayName != null) 'display_name': _profile!.displayName,
    });
    _profile = (_profile ??
            Profile(id: '', userId: user.id))
      ..profilePhoto = url;
    await auth.refreshProfile();
    if (mounted) setState(() {});
  }

  Future<void> _saveProfile() async {
    final auth = context.read<AuthService>();
    final user = auth.user;
    if (user == null) return;
    setState(() => _savingProfile = true);
    try {
      await _client.from('profiles').upsert({
        'user_id': user.id,
        'display_name': _displayName.text.trim(),
        'status': _status.text.trim(),
        if (_profile?.profilePhoto != null)
          'profile_photo': _profile!.profilePhoto,
      });
      await auth.updateDisplayName(_displayName.text.trim());
    } catch (e) {
    } finally {
      if (mounted) setState(() => _savingProfile = false);
    }
  }

  String? _thumbnail(String? url) {
    if (url == null) return null;
    final m = RegExp(
            r'(?:youtube\.com\/(?:[^\/]+\/.+\/|(?:v|e(?:mbed)?)\/|.*[?&]v=)|youtu\.be\/)([^"&?\/\s]{11})')
        .firstMatch(url);
    if (m != null) return 'https://img.youtube.com/vi/${m[1]}/hqdefault.jpg';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = context.watch<AuthService>();

    if (!auth.isAuthenticated && widget.userId == null) {
      return AppPage(
        showFooter: false,
        child: Center(
          child: Card(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 448),
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.asset('assets/images/logo.png',
                        width: 64, height: 64),
                    const SizedBox(height: 16),
                    Text('Welcome to WorshipLyric',
                        style: theme.textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Text(
                        'Sign in or create an account to access your profile, save favorites, and more.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant)),
                    const SizedBox(height: 24),
                    FilledButton(
                        onPressed: () => context.go('/auth'),
                        child: const Text('Sign In')),
                    const SizedBox(height: 12),
                    OutlinedButton(
                        onPressed: () => context.go('/auth?signup=true'),
                        child: const Text('Sign Up')),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (_loading) {
      return const Center(child: Text('Loading...'));
    }

    final name = _profile?.displayName ??
        auth.displayName ??
        auth.user?.email?.split('@').first ??
        'User';
    final photo = _profile?.profilePhoto ?? '';

    return AppPage(
      maxContentWidth: 1024,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header: avatar + name + status
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Stack(
                children: [
                  CircleAvatar(
                    radius: 44,
                    backgroundColor: theme.colorScheme.secondary,
                    foregroundImage:
                        photo.startsWith('http') ? NetworkImage(photo) : null,
                    child: Text(
                      name.isEmpty ? 'U' : name[0].toUpperCase(),
                      style: const TextStyle(
                          fontSize: 28, fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (_isSelf)
                    Positioned(
                      bottom: 0,
                      right: 0,
                      child: InkWell(
                        onTap: _uploadPhoto,
                        child: CircleAvatar(
                          radius: 14,
                          backgroundColor: theme.colorScheme.primary,
                          child: Icon(Icons.camera_alt,
                              size: 14,
                              color: theme.colorScheme.onPrimary),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_isSelf)
                      TextField(
                        controller: _displayName,
                        decoration: const InputDecoration(
                            isDense: true, hintText: 'Display name'),
                        style: theme.textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w600),
                      )
                    else
                      Text(name,
                          style: theme.textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    if (_isSelf)
                      TextField(
                        controller: _status,
                        decoration: const InputDecoration(
                            isDense: true, hintText: 'Status'),
                      )
                    else if ((_profile?.status ?? '').isNotEmpty)
                      Text(_profile!.status!,
                          style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant)),
                  ],
                ),
              ),
              if (_isSelf)
                Column(
                  children: [
                    FilledButton(
                      onPressed: _savingProfile ? null : _saveProfile,
                      child: Text(
                          _savingProfile ? 'Saving...' : 'Save Profile'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () async {
                        await auth.signOut();
                        if (context.mounted) context.go('/');
                      },
                      icon: const Icon(Icons.logout, size: 16),
                      label: const Text('Sign Out'),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 24),
          // Tabs: Lyrics / Chord sheets
          DefaultTabController(
            length: 2,
            child: Column(
              children: [
                TabBar(
                  onTap: (i) => setState(() => _tab = i),
                  tabs: const [
                    Tab(text: 'Lyrics'),
                    Tab(text: 'Chord Sheets'),
                  ],
                ),
                const SizedBox(height: 16),
                if (_tab == 0) _lyricsGrid(theme) else _chordsList(theme),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _lyricsGrid(ThemeData theme) {
    if (_lyrics.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Column(
          children: [
            Text('No Lyrics Found',
                style:
                    theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(
                _isSelf ? "You haven't created any lyrics yet." : 'No public lyrics.',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        ),
      );
    }
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 300,
        childAspectRatio: 1.5,
        crossAxisSpacing: 16,
        mainAxisSpacing: 16,
      ),
      itemCount: _lyrics.length,
      itemBuilder: (context, index) {
        final lyric = _lyrics[index];
        final thumb = _thumbnail(lyric.youtubeUrl ?? lyric.backgroundUrl);
        return GestureDetector(
          onTap: () => context.push('/lyrics/${createSlug(lyric.title)}'),
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (thumb != null)
                  CachedNetworkImage(
                      cacheManager: AppImageCache.instance,
                      imageUrl: thumb,
                      fit: BoxFit.cover,
                      errorWidget: (_, _, _) => const SizedBox.shrink()),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withOpacity(0.2),
                        Colors.black.withOpacity(0.75),
                      ],
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(lyric.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w600)),
                        if (lyric.artist?.isNotEmpty == true)
                          Text('by ${lyric.artist}',
                              style: const TextStyle(
                                  color: Colors.white70, fontSize: 13)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _chordsList(ThemeData theme) {
    if (_chordSheets.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Text(
            _isSelf
                ? "You haven't created any chord sheets yet."
                : 'No public chord sheets.',
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      );
    }
    return Column(
      children: [
        for (final sheet in _chordSheets)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: const Icon(Icons.music_note),
              title: Text(sheet.title,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle:
                  Text('Key: ${sheet.key}${sheet.tempo != null ? ' · ${sheet.tempo} BPM' : ''}'),
              trailing: _isSelf
                  ? IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: () =>
                          context.go('/chords?edit=${sheet.id}'),
                    )
                  : null,
              onTap: () => context.go('/chord/${createSlug(sheet.title)}'),
            ),
          ),
      ],
    );
  }
}
