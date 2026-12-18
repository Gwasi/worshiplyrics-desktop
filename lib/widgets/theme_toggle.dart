import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/theme_controller.dart';

/// Theme toggle — mirrors ThemeToggle.tsx (dark default, sun/moon icon).
class ThemeToggle extends StatelessWidget {
  const ThemeToggle({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<ThemeController>();
    final isDark = controller.isDark;
    return IconButton(
      icon: Icon(
        isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
        size: 20,
      ),
      tooltip: isDark ? 'Switch to light theme' : 'Switch to dark theme',
      onPressed: controller.toggle,
    );
  }
}
