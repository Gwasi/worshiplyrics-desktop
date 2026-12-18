import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../models/content_models.dart';
import '../../data/sync_service.dart';
import '../../services/auth_service.dart';
import '../../services/content_services.dart';
import '../../services/platform_services.dart';
import '../../widgets/app_page.dart';
import 'post_card.dart';

/// Port of src/pages/NewsFeed.tsx — community feed with post composer.
class NewsFeedPage extends StatefulWidget {
  const NewsFeedPage({super.key});

  @override
  State<NewsFeedPage> createState() => _NewsFeedPageState();
}

class _NewsFeedPageState extends State<NewsFeedPage> {
  final _service = PostsService();
  final _composer = TextEditingController();
  List<Post> _posts = [];
  bool _loading = true;
  bool _posting = false;

  @override
  void initState() {
    super.initState();
    _load();
    // Refresh once a background sync completes, so the feed fills in even
    // when the page opened before the cache had posts.
    SyncService.instance.status.addListener(_onSyncStatus);
  }

  DateTime _lastSyncReload = DateTime.fromMillisecondsSinceEpoch(0);

  /// Refresh the feed whenever a background sync completes (debounced), so
  /// posts/deletes made elsewhere (web, other devices) appear live instead
  /// of only on page re-entry.
  void _onSyncStatus() {
    if (SyncService.instance.status.value != SyncStatus.synced) return;
    final now = DateTime.now();
    if (now.difference(_lastSyncReload) < const Duration(seconds: 2)) return;
    _lastSyncReload = now;
    _load();
  }

  @override
  void dispose() {
    SyncService.instance.status.removeListener(_onSyncStatus);
    _composer.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final profilesSvc = context.read<ProfilesService>();
      final posts = await _service
          .fetchFeed((userIds) => profilesSvc.byUserIds(userIds));
      debugPrint('[news] load: ${posts.length} posts');
      if (mounted) setState(() => _posts = posts);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _submit() async {
    final auth = context.read<AuthService>();
    final text = _composer.text.trim();
    debugPrint('[news] submit: len=${text.length} user=${auth.user?.id}');
    if (text.isEmpty || auth.user == null) return;
    setState(() => _posting = true);
    try {
      await _service.createPost(auth.user!.id, text);
      _composer.clear();
      await _load();
    } catch (e) {
      debugPrint('[news] post failed: $e');
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = context.watch<AuthService>();

    if (!auth.isAuthenticated) {
      return AppPage(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 672),
            child: Column(
              children: [
                Text('News Feed',
                    style: theme.textTheme.headlineMedium
                        ?.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 16),
                Text(
                    'Please sign in to view and create posts in the community feed.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () => context.go('/auth'),
                  child: const Text('Sign In'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return AppPage(
      maxContentWidth: 672,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Community Feed',
              textAlign: TextAlign.center,
              style:
                  theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text('Share your thoughts and connect with the community',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 24),
          // Composer
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.add, size: 20),
                      const SizedBox(width: 8),
                      Text("What's in your mind?",
                          style: theme.textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _composer,
                    minLines: 3,
                    maxLines: 8,
                    decoration: const InputDecoration(
                        hintText: "What's on your mind?"),
                  ),
                  const SizedBox(height: 12),
                  // Live-listen to the composer so the Post button enables
                  // as soon as there is text (build-time checks leave it
                  // disabled forever because typing doesn't rebuild).
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _composer,
                    builder: (context, value, _) => Row(
                      children: [
                        FilledButton.icon(
                          onPressed: _posting || value.text.trim().isEmpty
                              ? null
                              : _submit,
                          icon: const Icon(Icons.send, size: 16),
                          label: const Text('Post'),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: () => _composer.clear(),
                          child: const Text('Clear'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          // Feed
          if (_loading)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Text('Loading posts...',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ),
            )
          else if (_posts.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Text(
                    'No posts yet. Be the first to share something with the community!',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ),
            )
          else
            for (final post in _posts)
              // Key per post id: without it Flutter reuses each card's
              // State (and its cached post copy) for whatever post lands
              // in that slot — the feed would show stale cards after
              // posting/deleting.
              PostCard(
                  key: ValueKey(post.id),
                  post: post,
                  onDeleted: _load),
        ],
      ),
    );
  }
}
