import 'package:flutter/material.dart';

/// App footer — copyright line only.
/// (Disclaimer and Contact Us were removed at the user's request; the web
/// app still has them, this native build intentionally does not.)
class AppFooter extends StatelessWidget {
  const AppFooter({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: theme.colorScheme.outline)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      width: double.infinity,
      child: Center(
        child: Text(
          '© 2025 WorshipLyrics.Me. All rights reserved.',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}
