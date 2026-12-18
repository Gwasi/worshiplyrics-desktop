import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:worship_lyrics/widgets/menu_icons.dart';

/// Renders every context-menu icon into a grid golden for visual review.
void main() {
  testWidgets('menu icons grid', (tester) async {
    const kinds = MenuIconKind.values;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.white,
          body: Center(
            child: Wrap(
              spacing: 18,
              runSpacing: 18,
              children: [
                for (final k in kinds)
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MenuIcon(k, size: 28, color: Colors.black),
                      const SizedBox(height: 4),
                      Text(k.name,
                          style: const TextStyle(fontSize: 9)),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await expectLater(
      find.byType(Wrap),
      matchesGoldenFile('goldens/menu_icons.png'),
    );
  });
}
