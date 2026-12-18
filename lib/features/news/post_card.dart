import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/time_ago.dart';
import '../../models/content_models.dart';
import '../../services/auth_service.dart';
import '../../services/content_services.dart';
import '../../services/platform_services.dart';
import 'comment_section.dart';
import '../../widgets/youtube_inline_player.dart';

/// Port of src/components/PostCard.tsx — post card with author, relative
/// time, delete (owner/admin), YouTube link preview and comments.
class PostCard extends StatefulWidget {
  const PostCard({
    super.key,
    required this.post,
    this.onDeleted,
  });

  final Post post;
  final VoidCallback? onDeleted;

  @override
  State<PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<PostCard> {
  final _service = PostsService();
  bool _showComments = true;
  late Post _post = widget.post;

  @override
  void didUpdateWidget(covariant PostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Keep the cached copy in sync if the card is ever reused for a
    // different post (the feed also keys by post id).
    if (oldWidget.post.id != widget.post.id) {
      _post = widget.post;
    }
  }

  String? _youtubeId() {
    final match = RegExp(
            r'(?:youtube\.com\/(?:[^\/\n\s]+\/\S+\/|(?:v|e(?:mbed)?)\/|\S*?[?&]v=)|youtu\.be\/)([A-Za-z0-9_-]{11})')
        .firstMatch(_post.content);
    return match?.group(1);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = context.watch<AuthService>();
    final user = auth.user;
    final canDelete = user?.id == _post.userId || auth.isAdmin;
    final videoId = _youtubeId();

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Row(
              children: [
                GestureDetector(
                  onTap: () => context.go('/user/${_post.userId}'),
                  child: CircleAvatar(
                    radius: 20,
                    backgroundColor: theme.colorScheme.primary,
                    foregroundImage: _post.authorPhoto != null &&
                            _post.authorPhoto!.isNotEmpty
                        ? NetworkImage(_post.authorPhoto!)
                        : null,
                    child: Text(
                      (_post.authorDisplayName?.isNotEmpty ?? false)
                          ? _post.authorDisplayName![0].toUpperCase()
                          : 'U',
                      style: TextStyle(
                          color: theme.colorScheme.onPrimary,
                          fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      GestureDetector(
                        onTap: () => context.go('/user/${_post.userId}'),
                        child: Text(
                          _post.authorDisplayName ?? 'User',
                          style: theme.textTheme.bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      Text(formatDistanceToNow(_post.createdAt),
                          style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
                if (canDelete)
                  IconButton(
                    tooltip: 'Delete',
                    onPressed: () async {
                      debugPrint('[news] delete tapped id=${_post.id} '
                          'owner=${_post.userId}');
                      final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          content: const Text(
                              'Are you sure you want to delete this post?'),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('Cancel')),
                            FilledButton(
                              onPressed: () => Navigator.pop(ctx, true),
                              child: const Text('Delete'),
                            ),
                          ],
                        ),
                      );
                      debugPrint('[news] delete confirmed=$confirmed');
                      if (confirmed != true) return;
                      await _service.deletePost(_post.id);
                      widget.onDeleted?.call();
                    },
                    icon: Icon(Icons.delete_outline,
                        size: 18, color: theme.colorScheme.onSurfaceVariant),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            // Content
            Text(_post.content, style: theme.textTheme.bodyMedium),
            // YouTube video: plays INLINE in the feed — native stream
            // extraction + video_player (no webview), like the web's
            // embed iframe but without one.
            if (videoId != null) ...[
              const SizedBox(height: 12),
              YouTubeInlinePlayer(videoId: videoId),
            ],
            const SizedBox(height: 8),
            // Footer: like + comments
            Row(
              children: [
                TextButton.icon(
                  onPressed: () async {
                    if (user == null) return;
                    final liked = !_post.likedByMe;
                    setState(() {
                      _post.likedByMe = liked;
                      _post.likeCount += liked ? 1 : -1;
                    });
                    await _service.toggleLike(user.id, _post.id, !liked);
                  },
                  icon: Icon(
                    _post.likedByMe ? Icons.favorite : Icons.favorite_border,
                    size: 18,
                    color: _post.likedByMe ? theme.colorScheme.error : null,
                  ),
                  label: Text('${_post.likeCount}'),
                ),
                TextButton.icon(
                  onPressed: () =>
                      setState(() => _showComments = !_showComments),
                  icon: const Icon(Icons.mode_comment_outlined, size: 18),
                  label: Text('${_post.commentCount}'),
                ),
              ],
            ),
            if (_showComments)
              CommentSection(
                postId: _post.id,
                onCommentsChanged: (count) {
                  _post.commentCount = count;
                  setState(() {});
                },
              ),
          ],
        ),
      ),
    );
  }
}
