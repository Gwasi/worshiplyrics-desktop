import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:worship_lyrics/features/canvases/canvas_stage.dart';
import 'package:worship_lyrics/models/canvas.dart';

/// Repro for the empty Slide Navigator: replicates the exact item layout
/// from _buildNavigator (Row + stretch + AspectRatio + ColoredBox +
/// CanvasSlideView inside a ListView.separated) and asserts the thumbnail
/// actually gets a non-zero size.
void main() {
  testWidgets('navigator slide thumbnail has non-zero size', (tester) async {
    final slide = newSlide();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 192,
            height: 600,
            child: Column(
              children: [
                const Divider(height: 1),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.all(8),
                    itemCount: 2,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, i) => GestureDetector(
                      onTap: () {},
                      child: Container(
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.grey, width: 1),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            SizedBox(
                              width: 20,
                              child: Center(child: Text('${i + 1}')),
                            ),
                            Expanded(
                              child: AspectRatio(
                                aspectRatio: 16 / 9,
                                child: ColoredBox(
                                  color: Colors.black,
                                  child: CanvasSlideView(slide: slide),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final finder = find.byType(ColoredBox);
    expect(finder, findsWidgets);
    for (final e in finder.evaluate()) {
      final box = e.renderObject! as dynamic;
      final sz = box.size;
      debugPrint('ColoredBox size: $sz');
      expect(sz.width, greaterThan(0));
      expect(sz.height, greaterThan(0));
    }
  });
}
