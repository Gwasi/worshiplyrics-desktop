import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../services/audience_session.dart';
import '../state/slideshow_controller.dart';

/// Slideshow queue as a docked right-side bar (replaces the old popup
/// dialog): reorderable list with jump/remove, plus start / present /
/// clear controls. Lives beside the page content — it never overlays or
/// pushes content vertically.
class SlideshowQueueSidebar extends StatelessWidget {
  const SlideshowQueueSidebar({
    super.key,
    required this.onClose,
    this.width = 340,
  });

  final VoidCallback onClose;
  final double width;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final slideshow = context.watch<SlideshowController>();
    final entries = slideshow.queue;

    return Container(
      width: width,
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        border: Border(left: BorderSide(color: theme.colorScheme.outline)),
      ),
      child: Column(
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
            child: Row(
              children: [
                Icon(Icons.playlist_play,
                    size: 20, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text('Slideshow Queue',
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text('${entries.length}',
                      style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w600)),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  tooltip: 'Close queue',
                  onPressed: onClose,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          // Queue list
          Expanded(
            child: entries.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Queue is empty.\n\nAdd songs or decks from the '
                        'Lyrics and Decks pages.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ),
                  )
                : ReorderableListView.builder(
                    buildDefaultDragHandles: false,
                    padding: const EdgeInsets.all(10),
                    itemCount: entries.length,
                    onReorder: (oldIndex, newIndex) =>
                        slideshow.reorder(oldIndex, newIndex),
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      final lyric = entry.lyric;
                      return _QueueRow(
                        key: ValueKey(entry.queueItemId),
                        index: index,
                        title: lyric.title,
                        subtitle: entry.canvas != null
                            ? 'Deck · ${entry.canvas!.slides.length} slides'
                            : '${lyric.artist ?? 'No artist'} · '
                                '${lyric.sections.length} sections',
                        active: slideshow.currentIndex == index,
                        onTap: () => slideshow.setCurrentIndex(index),
                        onUp: index == 0
                            ? null
                            : () => slideshow.reorder(index, index - 1),
                        onDown: index == entries.length - 1
                            ? null
                            : () => slideshow.reorder(index, index + 1),
                        onRemove: () =>
                            slideshow.removeFromSlideshow(lyric.id),
                      );
                    },
                  ),
          ),
          // Controls
          if (entries.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  FilledButton.icon(
                    onPressed: () async {
                      slideshow
                        ..setCurrentIndex(0)
                        ..startSlideshow();
                      onClose();
                      await SystemChrome.setEnabledSystemUIMode(
                          SystemUiMode.immersiveSticky);
                    },
                    icon: const Icon(Icons.play_arrow, size: 18),
                    label: const Text('Start Slideshow'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      // PowerPoint-style: main window becomes the presenter
                      // view; the audience window presents fullscreen on the
                      // external display. Capture context-dependent values
                      // before unmounting the sidebar.
                      final themeName =
                          Theme.of(context).brightness == Brightness.dark
                              ? 'dark'
                              : 'light';
                      final router = GoRouter.of(context);
                      slideshow
                        ..setCurrentIndex(0)
                        ..startProjectorPresentation();
                      onClose();
                      final ok = await AudienceSession.start(
                        slideshow,
                        themeModeOf: () => themeName,
                      );
                      if (ok) {
                        router.go('/presenter');
                      } else {
                        // No second-window support on this platform:
                        // fall back to the in-app fullscreen slideshow.
                        slideshow.startSlideshow();
                      }
                    },
                    icon: const Icon(Icons.monitor, size: 18),
                    label: const Text('Present On External Display'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: slideshow.clearSlideshow,
                    child: const Text('Clear All'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _QueueRow extends StatelessWidget {
  const _QueueRow({
    super.key,
    required this.index,
    required this.title,
    required this.subtitle,
    required this.active,
    required this.onTap,
    required this.onUp,
    required this.onDown,
    required this.onRemove,
  });

  final int index;
  final String title;
  final String subtitle;
  final bool active;
  final VoidCallback onTap;
  final VoidCallback? onUp;
  final VoidCallback? onDown;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: active
            ? theme.colorScheme.primary.withValues(alpha: 0.10)
            : theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: active
              ? theme.colorScheme.primary
              : theme.colorScheme.outline,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
          child: Row(
            children: [
              ReorderableDragStartListener(
                index: index,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6),
                  child: Icon(Icons.drag_handle,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant)),
                  ],
                ),
              ),
              if (active)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Icon(Icons.play_arrow,
                      size: 16, color: theme.colorScheme.primary),
                ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.arrow_upward, size: 14),
                    onPressed: onUp,
                    tooltip: 'Move up',
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.arrow_downward, size: 14),
                    onPressed: onDown,
                    tooltip: 'Move down',
                  ),
                ],
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close,
                    size: 16, color: theme.colorScheme.error),
                onPressed: onRemove,
                tooltip: 'Remove from queue',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
