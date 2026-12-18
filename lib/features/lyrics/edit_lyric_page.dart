import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/utils.dart';
import '../../models/content_models.dart';
import '../../services/content_services.dart';
import '../../widgets/app_page.dart';
import 'lyrics_editor.dart';

/// Port of src/pages/EditLyric.tsx — find the lyric by slug and edit it.
class EditLyricPage extends StatefulWidget {
  const EditLyricPage({super.key, required this.slug});
  final String slug;

  @override
  State<EditLyricPage> createState() => _EditLyricPageState();
}

class _EditLyricPageState extends State<EditLyricPage> {
  final _service = LyricsService();
  Lyric? _lyric;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final all = await _service.fetchAll();
      final found =
          all.where((l) => createSlug(l.title) == widget.slug).firstOrNull;
      if (mounted) setState(() => _lyric = found);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: Text('Loading...'));
    }
    final lyric = _lyric;
    if (lyric == null) {
      return AppPage(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Lyric not found'),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => context.go('/lyrics'),
                child: const Text('Back to Lyrics'),
              ),
            ],
          ),
        ),
      );
    }
    return AppPage(
      maxContentWidth: 896,
      child: LyricsEditor(
        lyrics: lyric,
        onSave: () => context.go('/lyrics'),
        onCancel: () => context.go('/lyrics'),
      ),
    );
  }
}
