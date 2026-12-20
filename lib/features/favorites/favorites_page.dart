import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/utils.dart';
import '../../models/content_models.dart';
import '../../services/auth_service.dart';
import '../../services/content_services.dart';
import '../../services/platform_services.dart';
import '../../widgets/app_page.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../services/image_cache.dart';

/// Port of src/pages/Favorites.tsx — favorite chord sheets and lyrics.
class FavoritesPage extends StatefulWidget {
  const FavoritesPage({super.key});

  @override
  State<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends State<FavoritesPage> {
  final _chords = ChordsService();
  final _lyrics = LyricsService();
  final _favorites = FavoritesService();

  List<ChordSheet> _chordSheets = [];
  List<Lyric> _lyricsList = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final auth = context.read<AuthService>();
    final user = auth.user;
    if (user == null) return;
    setState(() => _loading = true);
    try {
      final favChordIds = await _favorites.favoriteChordIds(user.id);
      final favLyricIds = await _favorites.favoriteLyricIds(user.id);
      final allChords = await _chords.fetchAll();
      final allLyrics = await _lyrics.fetchAll();
      final userIds = <String>{
        ...allChords.where((s) => favChordIds.contains(s.id)).map((s) => s.userId ?? ''),
        ...allLyrics.where((l) => favLyricIds.contains(l.id)).map((l) => l.userId ?? ''),
      }..removeWhere((s) => s.isEmpty);
      Map<String, Profile> profiles = {};
      if (userIds.isNotEmpty) {
        profiles = await context.read<ProfilesService>().byUserIds(userIds);
      }
      if (mounted) {
        setState(() {
          _chordSheets = allChords
              .where((s) => favChordIds.contains(s.id))
              .toList();
          for (final s in _chordSheets) {
            s.userDisplayName = profiles[s.userId]?.displayName;
          }
          _lyricsList =
              allLyrics.where((l) => favLyricIds.contains(l.id)).toList();
          for (final l in _lyricsList) {
            l.userDisplayName = profiles[l.userId]?.displayName;
          }
        });
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String? _thumbnail(String? url) {
    if (url == null) return null;
    final m = RegExp(
            r'(?:youtube\.com\/(?:[^\/]+\/.+\/|(?:v|e(?:mbed)?)\/|.*[?&]v=)|youtu\.be\/)([^"&?\/\s]{11})')
        .firstMatch(url);
    if (m != null) return 'https://img.youtube.com/vi/${m[1]}/default.jpg';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = context.watch<AuthService>();

    if (!auth.isAuthenticated) {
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
                        'Sign in or create an account to access your favorites, and more.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant)),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: () => context.go('/auth'),
                      child: const Text('Sign In'),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: () => context.go('/auth?signup=true'),
                      child: const Text('Sign Up'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return AppPage(
      maxContentWidth: 1024,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Favorites',
              style: theme.textTheme.headlineMedium
                  ?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 24),
          // Chord sheets section
          Text('Chord Sheets (${_chordSheets.length})',
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: Text('Loading...')),
            )
          else if (_chordSheets.isEmpty)
            Text('No favorite chord sheets yet.',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant))
          else
            for (final sheet in _chordSheets)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: Icon(Icons.music_note,
                      color: theme.colorScheme.primary),
                  title: Text(sheet.title,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                      '${sheet.artist?.isNotEmpty == true ? 'by ${sheet.artist}' : 'No artist'} · Key: ${sheet.key}${sheet.tempo != null ? ' · ${sheet.tempo} BPM' : ''}'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.visibility_outlined, size: 18),
                        tooltip: 'View',
                        onPressed: () => context
                            .go('/chord/${createSlug(sheet.title)}'),
                      ),
                      IconButton(
                        icon: Icon(Icons.delete_outline,
                            size: 18, color: theme.colorScheme.error),
                        tooltip: 'Remove from favorites',
                        onPressed: () async {
                          await _favorites.toggleChordFavorite(
                              auth.userId, sheet.id, true);
                          _load();
                        },
                      ),
                    ],
                  ),
                  onTap: () => context.go('/chord/${createSlug(sheet.title)}'),
                ),
              ),
          const SizedBox(height: 32),
          // Lyrics section
          Text('Lyrics (${_lyricsList.length})',
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          if (_loading)
            const SizedBox.shrink()
          else if (_lyricsList.isEmpty)
            Text('No favorite lyrics yet.',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant))
          else
            for (final lyric in _lyricsList)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: _thumbnail(lyric.youtubeUrl) != null
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: CachedNetworkImage(
                            cacheManager: AppImageCache.instance,
                            imageUrl: _thumbnail(lyric.youtubeUrl)!,
                            width: 64,
                            height: 36,
                            fit: BoxFit.cover,
                            errorWidget: (_, _, _) =>
                                const Icon(Icons.article_outlined),
                          ),
                        )
                      : const Icon(Icons.article_outlined),
                  title: Text(lyric.title,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                      '${lyric.artist?.isNotEmpty == true ? 'by ${lyric.artist}' : 'No artist'} · ${lyric.language}'),
                  trailing: IconButton(
                    icon: Icon(Icons.delete_outline,
                        size: 18, color: theme.colorScheme.error),
                    tooltip: 'Remove from favorites',
                    onPressed: () async {
                      await _favorites
                          .toggleLyricFavorite(auth.userId, lyric.id, true);
                      _load();
                    },
                  ),
                  onTap: () =>
                      context.push('/lyrics/${createSlug(lyric.title)}'),
                ),
              ),
        ],
      ),
    );
  }
}
