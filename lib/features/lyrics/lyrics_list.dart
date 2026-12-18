import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/utils.dart';
import '../../models/content_models.dart';
import '../../services/auth_service.dart';
import '../../services/content_services.dart';
import '../../state/slideshow_controller.dart';

/// Port of src/components/LyricsList.tsx — the shared lyrics list rows with
/// view / add-to-slideshow / edit / delete actions.
class LyricsList extends StatefulWidget {
  const LyricsList({
    super.key,
    required this.lyrics,
    required this.isLoading,
    this.title,
    this.otherLangBanner,
    this.onDeleted,
  });

  final List<Lyric> lyrics;
  final bool isLoading;
  final String? title;
  final String? otherLangBanner;
  final VoidCallback? onDeleted;

  @override
  State<LyricsList> createState() => _LyricsListState();
}

class _LyricsListState extends State<LyricsList> {
  final _service = LyricsService();

  bool _canEdit(Lyric lyric) {
    final auth = context.read<AuthService>();
    final user = auth.user;
    return user != null &&
        (lyric.userId == user.id || auth.hasAdminAccess);
  }

  Future<void> _delete(Lyric lyric) async {
    try {
      await _service.delete(lyric.id);
      widget.onDeleted?.call();
    } catch (e) {
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (widget.isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Center(child: Text('Loading lyrics...')),
      );
    }
    if (widget.lyrics.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Center(
          child: Text('No lyrics found.',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.otherLangBanner != null) ...[
          Text.rich(TextSpan(children: [
            const TextSpan(text: 'Showing lyrics in '),
            TextSpan(
              text: widget.otherLangBanner,
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ]), style: theme.textTheme.bodySmall),
          const SizedBox(height: 16),
        ],
        if (widget.title != null) ...[
          Text(widget.title!,
              style:
                  theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
        ],
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 640),
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: widget.lyrics.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final lyric = widget.lyrics[index];
              return _LyricRow(
                lyric: lyric,
                canEdit: _canEdit(lyric),
                onView: () => context
                    .push('/lyrics/${createSlug(lyric.title)}'),
                onEdit: () => context.go(
                    '/edit-lyric/${createSlug(lyric.title)}'),
                onDelete: () => _delete(lyric),
                onAddToSlideshow: () async {
                  await context
                      .read<SlideshowController>()
                      .addLyricToSlideshow(lyric);
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _LyricRow extends StatelessWidget {
  const _LyricRow({
    required this.lyric,
    required this.canEdit,
    required this.onView,
    required this.onEdit,
    required this.onDelete,
    required this.onAddToSlideshow,
  });

  final Lyric lyric;
  final bool canEdit;
  final VoidCallback onView;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onAddToSlideshow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: InkWell(
        onTap: onView,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(lyric.title,
                        style: theme.textTheme.bodyLarge
                            ?.copyWith(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(lyric.artist?.isNotEmpty == true
                        ? lyric.artist!
                        : 'No artist',
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant)),
                    const SizedBox(height: 4),
                    Text('By: ${lyric.userDisplayName ?? 'Anonymous'}',
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant)),
                  ],
                ),
              ),
              FilledButton(
                onPressed: onAddToSlideshow,
                style: FilledButton.styleFrom(
                  // Black button + white text in light theme;
                  // white button + black text in dark theme.
                  backgroundColor:
                      theme.brightness == Brightness.dark
                          ? Colors.white
                          : Colors.black,
                  foregroundColor:
                      theme.brightness == Brightness.dark
                          ? Colors.black
                          : Colors.white,
                ),
                child: const Text('Add to SlideShow'),
              ),
              if (canEdit)
                IconButton(
                  tooltip: 'Edit',
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                ),
              if (canEdit)
                PopupMenuButton<String>(
                  tooltip: 'More actions',
                  icon: const Icon(Icons.more_horiz, size: 18),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          Icon(Icons.delete_outline,
                              size: 18, color: theme.colorScheme.error),
                          const SizedBox(width: 8),
                          Text('Delete',
                              style: TextStyle(color: theme.colorScheme.error)),
                        ],
                      ),
                    ),
                  ],
                  onSelected: (v) {
                    if (v == 'delete') onDelete();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
