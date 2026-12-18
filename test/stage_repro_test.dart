import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:worship_lyrics/features/canvases/canvas_stage.dart';
import 'package:worship_lyrics/models/canvas.dart';

/// Pixel-level repro for the editor stage: replicates the exact stage chain
/// (ColoredBox@0.4 → Padding → LayoutBuilder → ClipRect → Center →
/// GestureDetector → Container(boxShadow) → FittedBox(fill) →
/// SizedBox(1920x1080) → Stack[SlideBackgroundView + element box]) on a
/// LIGHT theme, at two zoom levels, and rasterizes each to a golden so the
/// rendered output can be inspected for stretch/distortion.
void main() {
  Future<void> pumpChain(WidgetTester tester, double zoom) async {
    final slide = newSlide();
    const cw = 1920.0;
    const ch = 1080.0;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(useMaterial3: true),
        home: Scaffold(
          body: ColoredBox(
            color: Colors.white,
            child: Center(
              child: SizedBox(
                width: 900,
                height: 600,
                child: ColoredBox(
                  color: const Color(0xFFE7E0EC).withOpacity(0.4),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final fitScale = math.max(
                          0.05,
                          math.min(
                            constraints.maxWidth / cw,
                            constraints.maxHeight / ch,
                          ),
                        );
                        final scale = fitScale * zoom;
                        final stageW = cw * fitScale;
                        final stageH = ch * fitScale;
                        return ClipRect(
                          child: Center(
                            child: Transform.scale(
                              scale: zoom,
                              child: GestureDetector(
                              onTap: () {},
                              child: Container(
                                width: stageW,
                                height: stageH,
                                decoration: BoxDecoration(
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withOpacity(0.25),
                                      blurRadius: 30,
                                      offset: const Offset(0, 10),
                                    ),
                                    BoxShadow(
                                      color: Colors.black.withOpacity(0.1),
                                      blurRadius: 0,
                                      spreadRadius: 1,
                                    ),
                                  ],
                                ),
                                child: FittedBox(
                                  fit: BoxFit.fill,
                                  child: SizedBox(
                                    width: cw,
                                    height: ch,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        SlideBackgroundView(
                                          background: slide.background,
                                          playVideo: true,
                                        ),
                                        // Mimic an editor element box:
                                        // Positioned at slide coordinates.
                                        Positioned(
                                          left: 200,
                                          top: 200,
                                          width: 800,
                                          height: 300,
                                          child: Container(
                                            key: const Key('el'),
                                            color: const Color(0xFFDC2626),
                                            child: const Center(
                                              child: Text(
                                                'HELLO',
                                                style: TextStyle(
                                                  fontSize: 120,
                                                  color: Colors.white,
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
                            ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final sz = tester.getSize(find.byKey(const Key('el')));
    debugPrint('zoom=$zoom element screen size: $sz '
        'aspect: ${(sz.width / sz.height).toStringAsFixed(3)}');
  }

  testWidgets('stage at zoom 1', (tester) async {
    await pumpChain(tester, 1.0);
    await expectLater(
      find.byType(GestureDetector),
      matchesGoldenFile('goldens/stage_zoom1.png'),
    );
  });

  testWidgets('stage at zoom 2', (tester) async {
    await pumpChain(tester, 2.0);
    await expectLater(
      find.byType(GestureDetector),
      matchesGoldenFile('goldens/stage_zoom2.png'),
    );
  });
}
