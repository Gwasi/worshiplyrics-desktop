import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worship_lyrics/features/canvases/canvas_fonts.dart';

void main() {
  group('parseCanvasColor — CSS color formats', () {
    test('#RRGGBB is opaque and channel-exact (black is NOT red)', () {
      expect(parseCanvasColor('#000000'), const Color(0xFF000000));
      expect(parseCanvasColor('#ffffff'), const Color(0xFFFFFFFF));
      expect(parseCanvasColor('#3b82f6'), const Color(0xFF3B82F6));
      expect(parseCanvasColor('#C84B31'), const Color(0xFFC84B31));
      expect(parseCanvasColor('#ef4444'), const Color(0xFFEF4444));
    });

    test('#RGB expands each nibble', () {
      expect(parseCanvasColor('#000'), const Color(0xFF000000));
      expect(parseCanvasColor('#fff'), const Color(0xFFFFFFFF));
      expect(parseCanvasColor('#f00'), const Color(0xFFFF0000));
      expect(parseCanvasColor('#123'), const Color(0xFF112233));
    });

    test('#RGBA follows CSS order (alpha is LAST)', () {
      expect(parseCanvasColor('#fff0'), const Color(0x00FFFFFF));
      expect(parseCanvasColor('#ff0f'), const Color(0xFFFFFF00));
      expect(parseCanvasColor('#0008'), const Color(0x88000000));
    });

    test('#RRGGBBAA keeps CSS order', () {
      expect(parseCanvasColor('#ffffff00'), const Color(0x00FFFFFF));
      expect(parseCanvasColor('#000000ff'), const Color(0xFF000000));
    });

    test('rgb()/rgba() functions', () {
      expect(parseCanvasColor('rgb(255, 0, 0)'), const Color(0xFFFF0000));
      expect(parseCanvasColor('rgba(255,255,255,0.75)'),
          const Color(0xBFFFFFFF));
      expect(parseCanvasColor('rgb(100%, 0%, 0%)'), const Color(0xFFFF0000));
      expect(parseCanvasColor('rgba(0, 0, 0, 0.5)'), const Color(0x80000000));
    });

    test('named colors and transparent', () {
      expect(parseCanvasColor('transparent'), const Color(0x00000000));
      expect(parseCanvasColor('white'), const Color(0xFFFFFFFF));
      expect(parseCanvasColor('BLACK'), const Color(0xFF000000));
      expect(parseCanvasColor('red'), const Color(0xFFFF0000));
    });

    test('invalid values return null', () {
      expect(parseCanvasColor(null), isNull);
      expect(parseCanvasColor(''), isNull);
      expect(parseCanvasColor('notacolor'), isNull);
      expect(parseCanvasColor('#12'), isNull);
      expect(parseCanvasColor('rgb(1,2)'), isNull);
    });
  });
}
