import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/time_ago.dart';
import '../../models/content_models.dart';
import '../../services/auth_service.dart';
import '../../services/content_services.dart';

/// Port of src/components/CommentSection.tsx — comments with replies,
/// add-comment box and delete for own comments/admins.
class CommentSection extends StatefulWidget {
  const CommentSection({super.key, required this.postId, this.onCommentsChanged});

  final String postId;
  final ValueChanged<int>? onCommentsChanged;

  @override
  State<CommentSection> createState() => _CommentSectionState();
}

class _CommentSectionState extends State<CommentSection> {
  final _service = PostsService();
  final _client = Supabase.instance.client;
  List<PostComment> _comments = [];
  bool _loading = true;
  final _newComment = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _newComment.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final comments = await _service.fetchComments(widget.postId);
      if (mounted) {
        setState(() {
          _comments = comments;
          _loading = false;
        });
        widget.onCommentsChanged?.call(comments.length);
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addComment() async {
    final auth = context.read<AuthService>();
    final user = auth.user;
    final text = _newComment.text.trim();
    if (text.isEmpty || user == null) return;
    await _service.addComment(user.id, widget.postId, text);
    _newComment.clear();
    _load();
  }

  Future<void> _deleteComment(PostComment comment) async {
    await _service.deleteComment(comment.id);
    _load();
  }

  Future<void> _deleteReply(PostCommentReply reply) async {
    await _service.deleteReply(reply.id);
    _load();
  }

  Future<void> _addReply(PostComment comment) async {
    final auth = context.read<AuthService>();
    final user = auth.user;
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Reply to ${comment.authorDisplayName ?? 'comment'}'),
        content: TextField(
          controller: controller,
          minLines: 2,
          maxLines: 4,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Write a reply...'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Reply'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (text != null && text.isNotEmpty && user != null) {
      await _service.addReply(user.id, comment.id, text);
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = context.watch<AuthService>();
    final user = auth.user;

    if (_loading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text('Loading comments...',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 24),
        // Add comment
        if (user != null)
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: _newComment,
                  minLines: 1,
                  maxLines: 3,
                  decoration: const InputDecoration(
                      hintText: 'Write a comment...', isDense: true),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _addComment,
                icon: const Icon(Icons.send, size: 16),
                tooltip: 'Comment',
              ),
            ],
          ),
        const SizedBox(height: 12),
        // Comments
        for (final comment in _comments)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GestureDetector(
                      onTap: () => context.go('/user/${comment.userId}'),
                      child: CircleAvatar(
                        radius: 14,
                        backgroundColor: theme.colorScheme.secondary,
                        foregroundImage: comment.authorPhoto != null &&
                                comment.authorPhoto!.isNotEmpty
                            ? NetworkImage(comment.authorPhoto!)
                            : null,
                        child: Text(
                          (comment.authorDisplayName?.isNotEmpty ?? false)
                              ? comment.authorDisplayName![0].toUpperCase()
                              : 'U',
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.onSurface.withOpacity(0.05),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(comment.authorDisplayName ?? 'User',
                                    style: theme.textTheme.bodySmall
                                        ?.copyWith(fontWeight: FontWeight.w600)),
                                const Spacer(),
                                if (user?.id == comment.userId ||
                                    auth.isAdmin)
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => _deleteComment(comment),
                                    icon: Icon(Icons.delete_outline,
                                        size: 13,
                                        color:
                                            theme.colorScheme.onSurfaceVariant),
                                  ),
                              ],
                            ),
                            Text(comment.content,
                                style: theme.textTheme.bodySmall),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 36, top: 2),
                  child: Row(
                    children: [
                      Text(formatDistanceToNow(comment.createdAt),
                          style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 11,
                              color: theme.colorScheme.onSurfaceVariant)),
                      const SizedBox(width: 12),
                      if (user != null)
                        GestureDetector(
                          onTap: () => _addReply(comment),
                          child: Text('Reply',
                              style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: theme.colorScheme.primary)),
                        ),
                    ],
                  ),
                ),
                // Replies
                for (final reply in comment.replies)
                  Padding(
                    padding: const EdgeInsets.only(left: 36, top: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color:
                                  theme.colorScheme.onSurface.withOpacity(0.03),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(reply.authorDisplayName ?? 'User',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600)),
                                    const Spacer(),
                                    if (user?.id == reply.userId ||
                                        auth.isAdmin)
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () => _deleteReply(reply),
                                        icon: Icon(Icons.delete_outline,
                                            size: 12,
                                            color: theme
                                                .colorScheme.onSurfaceVariant),
                                      ),
                                  ],
                                ),
                                Text(reply.content,
                                    style:
                                        theme.textTheme.bodySmall?.copyWith(fontSize: 12)),
                                Text(formatDistanceToNow(reply.createdAt),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                        fontSize: 10,
                                        color:
                                            theme.colorScheme.onSurfaceVariant)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
