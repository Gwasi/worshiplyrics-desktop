import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../services/auth_service.dart';
import '../../services/content_services.dart';
import '../../widgets/app_page.dart';
import 'chord_sheet_editor.dart';

/// Port of src/pages/CreateChord.tsx — sign-in gate + chord sheet editor.
class CreateChordPage extends StatelessWidget {
  const CreateChordPage({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();

    if (!auth.isAuthenticated) {
      return AppPage(
        child: Center(
          child: FilledButton(
            onPressed: () => context.go('/auth'),
            child: const Text('Sign in to create chord sheets'),
          ),
        ),
      );
    }

    return AppPage(
      child: ChordSheetEditor(
        onSave: (data) async {
          await ChordsService().create({...data, 'user_id': auth.userId});
          if (context.mounted) context.go('/chords');
        },
        onCancel: () => context.go('/chords'),
      ),
    );
  }
}
