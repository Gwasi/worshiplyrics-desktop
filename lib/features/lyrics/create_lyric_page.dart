import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../services/auth_service.dart';
import '../../services/content_services.dart';
import '../../core/utils.dart';
import '../../widgets/app_page.dart';
import 'lyrics_editor.dart';

/// Port of src/pages/CreateLyric.tsx — tutorial eligibility gate + editor.
/// Project rule: eligibility is an account-scoped lyric count; creation is
/// blocked while the count is unknown or failed.
class CreateLyricPage extends StatefulWidget {
  const CreateLyricPage({super.key});

  @override
  State<CreateLyricPage> createState() => _CreateLyricPageState();
}

class _CreateLyricPageState extends State<CreateLyricPage> {
  final _service = LyricsService();
  int? _count;
  bool _checking = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final auth = context.read<AuthService>();
    final user = auth.user;
    if (user == null) {
      setState(() => _checking = false);
      return;
    }
    setState(() {
      _checking = true;
      _failed = false;
    });
    try {
      final count = await _service.countForUser(user.id);
      if (mounted) setState(() => _count = count);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    final user = auth.user;

    Widget body;
    if (auth.loading || _checking) {
      body = const Text('Checking your lyrics…');
    } else if (user == null) {
      body = Center(
        child: FilledButton(
          onPressed: () => context.go('/auth'),
          child: const Text('Sign in to create lyrics'),
        ),
      );
    } else if (_failed) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text("We couldn't check your lyrics. Please try again before starting."),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: _check,
              child: const Text('Try again'),
            ),
          ],
        ),
      );
    } else {
      body = LyricsEditor(
        key: ValueKey(user.id),
        requireTutorial: needsFirstLyricTutorial(user.id, _count),
        onSave: () => context.go('/lyrics'),
        onCancel: () => context.go('/lyrics'),
      );
    }

    return AppPage(maxContentWidth: 896, child: body);
  }
}
