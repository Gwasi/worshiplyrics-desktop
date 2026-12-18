import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:worship_lyrics/features/slideshow/presentation_stage.dart';

/// Proves the slideshow shortcut/remote key map through a real focused node:
/// arrows + PageUp/PageDown navigate, Space = next, B/`.` = black screen
/// (presentation-remote blank keys), Escape exits.
void main() {
  testWidgets('slideshow keys and remote keys', (tester) async {
    var prev = 0, next = 0, exit = 0, black = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Focus(
          autofocus: true,
          onKeyEvent: (node, event) => presentationKeyEvent(
            event,
            onPrevious: () => prev++,
            onNext: () => next++,
            onExit: () => exit++,
            onToggleBlackScreen: () => black++,
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );

    // Remotes + keyboards: navigation.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.pageDown);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.pageUp);
    // Blank-screen keys some remotes send.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyB);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.period);
    // End show.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);

    expect(next, 4);
    expect(prev, 3);
    expect(black, 2);
    expect(exit, 1);
  });
}
