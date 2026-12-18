import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../services/auth_service.dart';
import '../../services/content_services.dart';
import '../chords/chord_sheet_editor.dart';

/// Port of src/pages/Create.tsx — the /create route opens the chord sheet
/// editor directly (redirects to /auth when signed out).
class CreatePage extends StatelessWidget {
  const CreatePage({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();

    if (auth.loading) {
      return const Center(child: Text('Loading...'));
    }
    if (!auth.isAuthenticated) {
      // Web redirects to /auth; do the same.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) context.go('/auth');
      });
      return const SizedBox.shrink();
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ChordSheetEditor(
        onSave: (data) async {
          try {
            await ChordsService().create({...data, 'user_id': auth.userId});
            if (context.mounted) context.go('/explorer');
          } catch (_) {
            if (context.mounted) context.go('/explorer');
          }
        },
        onCancel: () => context.go('/explorer'),
      ),
    );
  }
}
