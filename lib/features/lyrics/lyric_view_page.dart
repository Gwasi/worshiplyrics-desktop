import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/supabase_config.dart';
import '../../core/utils.dart';
import '../../models/content_models.dart';
import '../../services/auth_service.dart';
import '../../services/content_services.dart';
import '../../widgets/lyric_audio_player.dart';
import '../../widgets/app_page.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../services/image_cache.dart';

/// Port of src/pages/LyricView.tsx — the song detail page: dark header with
/// YouTube thumbnail, share bar, font-size controls and lyric sections.
///
/// Note: YouTube videos cannot be embedded without a webview, so the native
/// app shows an inline YouTube audio player (native stream extraction,
/// like the web VideoPlayer).
class LyricViewPage extends StatefulWidget {
  const LyricViewPage({super.key, this.slug, this.lyricId});
  final String? slug;
  final String? lyricId;

  @override
  State<LyricViewPage> createState() => _LyricViewPageState();
}

class _LyricViewPageState extends State<LyricViewPage> {
  final _service = LyricsService();
  Lyric? _lyric;
  bool _loading = true;
  double _fontSize = 16;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      Lyric? found;
      final sharedId =
          widget.lyricId?.replaceAll(RegExp(r'\.html$'), '');
      if (sharedId != null) {
        found = await _service.byId(sharedId);
      } else if (widget.slug != null) {
        final all = await _service.fetchAll();
        found = all.where((l) => createSlug(l.title) == widget.slug).firstOrNull;
      }
      if (mounted) setState(() => _lyric = found);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String get _shareUrl {
    final lyric = _lyric!;
    if (lyric.isPublic) {
      return '${SupabaseConfig.siteUrl}/share/lyrics/${lyric.id}/';
    }
    return '${SupabaseConfig.siteUrl}/lyrics/${Uri.encodeComponent(createSlug(lyric.title))}';
  }

  String? _thumbnailUrl(String? youtubeUrl) {
    if (youtubeUrl == null) return null;
    try {
      final uri = Uri.parse(youtubeUrl);
      final host = uri.host.replaceFirst(RegExp(r'^(www\.|m\.)'), '');
      final parts = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      String? id;
      if (host == 'youtu.be') {
        id = parts.isNotEmpty ? parts[0] : null;
      } else if (host == 'youtube.com' || host == 'youtube-nocookie.com') {
        final v = uri.queryParameters['v'];
        if (v != null) {
          id = v;
        } else if (parts.length >= 2 &&
            ['embed', 'shorts', 'live', 'v'].contains(parts[0])) {
          id = parts[1];
        }
      }
      if (id != null && RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(id)) {
        return 'https://img.youtube.com/vi/$id/hqdefault.jpg';
      }
    } catch (_) {}
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (_loading) {
      return const Center(child: Text('Loading...'));
    }

    final lyric = _lyric;
    if (lyric == null) {
      // Access check happens on load; mirror the web "not found" state.
      return AppPage(
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('Lyric Not Found',
                  style: theme.textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.bold)),
              const SizedBox(height: 16),
              Text(
                "The lyric you're looking for doesn't exist or you do not have access.",
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => context.go('/lyrics'),
                child: const Text('Back to Lyrics'),
              ),
            ],
          ),
        ),
      );
    }

    final auth = context.watch<AuthService>();
    final user = auth.user;
    final canEdit = user != null &&
        (lyric.userId == user.id || auth.hasAdminAccess);
    final thumbnail = _thumbnailUrl(lyric.youtubeUrl);

    return AppPage(
      maxContentWidth: 1024,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Dark header card
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
            child: Container(
              color: const Color(0xFF171717), // neutral-900
              child: Stack(
                children: [
                  if (thumbnail != null)
                    Positioned.fill(
                      child: Opacity(
                        opacity: 0.3,
                        child: CachedNetworkImage(
                          cacheManager: AppImageCache.instance,
                          imageUrl: thumbnail,
                          fit: BoxFit.cover,
                          height: 160,
                          errorWidget: (_, _, _) =>
                              const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Material(
                              color: Colors.white.withOpacity(0.8),
                              shape: const CircleBorder(),
                              child: IconButton(
                                icon: const Icon(Icons.chevron_left,
                                    color: Colors.black),
                                onPressed: () {
                                  if (context.canPop()) {
                                    context.pop();
                                  } else {
                                    context.go('/lyrics');
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            if (canEdit)
                              IconButton(
                                tooltip: 'Edit',
                                icon: const Icon(Icons.edit_outlined,
                                    color: Colors.white),
                                onPressed: () => context.go(
                                    '/edit-lyric/${createSlug(lyric.title)}'),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(lyric.title,
                            style: theme.textTheme.headlineSmall?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.bold)),
                        if (lyric.artist != null &&
                            lyric.artist!.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(lyric.artist!,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                  color: Colors.white70,
                                  fontWeight: FontWeight.w500)),
                        ],
                        const SizedBox(height: 16),
                        // Share + font size controls
                        Row(
                          children: [
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFFDC2626)),
                              onPressed: () => showDialog(
                                context: context,
                                builder: (_) =>
                                    LyricShareOverlay(shareUrl: _shareUrl),
                              ),
                              icon: const Icon(Icons.share, size: 16),
                              label: const Text('Share'),
                            ),
                            const SizedBox(width: 16),
                            IconButton(
                              onPressed: () => setState(() =>
                                  _fontSize =
                                      (_fontSize - 2).clamp(12, 24).toDouble()),
                              icon: const Icon(Icons.remove,
                                  size: 14, color: Colors.white),
                            ),
                            IconButton(
                              onPressed: () => setState(() =>
                                  _fontSize =
                                      (_fontSize + 2).clamp(12, 24).toDouble()),
                              icon: const Icon(Icons.add,
                                  size: 18, color: Colors.white),
                            ),
                          ],
                        ),
                        // YouTube audio player — port of the web's inline
                        // VideoPlayer (LyricView.tsx): native stream
                        // extraction, no webview, custom controls.
                        if (lyric.youtubeUrl != null &&
                            lyric.youtubeUrl!.isNotEmpty) ...[
                          const SizedBox(height: 24),
                          LyricAudioPlayer(youtubeUrl: lyric.youtubeUrl!),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Sections
          Card(
            shape: RoundedRectangleBorder(
              borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(8)),
              side: BorderSide(color: theme.colorScheme.outline),
            ),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < lyric.sections.length; i++) ...[
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.onSurface.withOpacity(0.03),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(lyric.sections[i].name,
                              style: theme.textTheme.titleMedium?.copyWith(
                                  color: theme.colorScheme.primary,
                                  fontWeight: FontWeight.w600)),
                          const SizedBox(height: 12),
                          SelectableText(
                            lyric.sections[i].content,
                            style: TextStyle(
                              fontSize: _fontSize,
                              height: 1.6,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (i < lyric.sections.length - 1)
                      const SizedBox(height: 24),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Share overlay — URL + copy button (mirrors the web share bar fallback).
class LyricShareOverlay extends StatefulWidget {
  const LyricShareOverlay({super.key, required this.shareUrl});
  final String shareUrl;

  @override
  State<LyricShareOverlay> createState() => _LyricShareOverlayState();
}

class _LyricShareOverlayState extends State<LyricShareOverlay> {
  String _status = '';

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black45,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 320,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                children: [
                  SelectableText(widget.shareUrl,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12)),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () async {
                      await Clipboard.setData(
                          ClipboardData(text: widget.shareUrl));
                      setState(() => _status = 'Copied!');
                      Future.delayed(const Duration(milliseconds: 1500),
                          () {
                        if (mounted) setState(() => _status = '');
                      });
                    },
                    child: const Text('Copy'),
                  ),
                  if (_status.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_status,
                          style: const TextStyle(
                              color: Colors.green, fontSize: 12)),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFDC2626)),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }
}
