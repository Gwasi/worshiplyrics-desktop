import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/canvas.dart' as cm;

/// Maps the model's [cm.TextAlign] (stored per text element) to Flutter's
/// [TextAlign] for `Text.textAlign` parameters — same value names, distinct
/// libraries.
TextAlign canvasTextAlignToUi(cm.TextAlign align) => switch (align) {
      cm.TextAlign.center => TextAlign.center,
      cm.TextAlign.right => TextAlign.right,
      cm.TextAlign.left => TextAlign.left,
    };

/// Font-family plumbing for canvas text elements — port of the FONT_OPTIONS
/// list in src/pages/Canvases.tsx plus the CSS-stack → Flutter family mapping.
///
/// The persisted `fontFamily` value is the exact CSS stack string the web app
/// stores (e.g. `'"Playfair Display", Georgia, serif'`), so decks/hymns saved
/// by either client render the same. [resolveCanvasFont] maps those stacks to
/// families available natively (google_fonts for the Google families, platform
/// families for Georgia/Courier/Impact/Trebuchet/Verdana, and the bundled
/// 'Lisu Makrain' as a fallback so Lisu Fraser glyphs always render).

/// Font dropdown options — labels and persisted values identical to web.
const canvasFontOptions = <({String label, String value})>[
  (label: 'Default', value: ''),
  (label: 'Inter / Sans', value: 'Inter, system-ui, sans-serif'),
  (label: 'Georgia Serif', value: 'Georgia, "Times New Roman", serif'),
  (label: 'Courier Mono', value: '"Courier New", monospace'),
  (label: 'Impact', value: 'Impact, Haettenschweiler, sans-serif'),
  (label: 'Trebuchet', value: '"Trebuchet MS", sans-serif'),
  (label: 'Verdana', value: 'Verdana, Geneva, sans-serif'),
  // Google Fonts
  (label: 'Playfair Display', value: '"Playfair Display", Georgia, serif'),
  (label: 'Montserrat', value: '"Montserrat", sans-serif'),
  (label: 'Roboto', value: '"Roboto", sans-serif'),
  (label: 'Oswald', value: '"Oswald", sans-serif'),
  (label: 'Lora', value: '"Lora", serif'),
  (label: 'Poppins', value: '"Poppins", sans-serif'),
  (label: 'Bebas Neue', value: '"Bebas Neue", sans-serif'),
  (label: 'Dancing Script', value: '"Dancing Script", cursive'),
  (label: 'Merriweather', value: '"Merriweather", serif'),
  (label: 'Raleway', value: '"Raleway", sans-serif'),
  (label: 'Noto Sans Myanmar', value: '"Noto Sans Myanmar", sans-serif'),
  (label: 'Padauk (Myanmar)', value: '"Padauk", sans-serif'),
];

/// Always appended so Lisu Fraser code points fall through to the bundled
/// 'Lisu Makrain' family regardless of the primary family.
const List<String> canvasFontFallbacks = ['Lisu Makrain'];

/// Maps a persisted CSS font-stack string to a Flutter [TextStyle].
///
/// - `''`/null → app default (Montserrat via the theme) + Lisu fallback.
/// - Google-font names → google_fonts families (Playfair Display, Montserrat,
///   Roboto, Oswald, Lora, Poppins, Bebas Neue, Dancing Script, Merriweather,
///   Raleway).
/// - 'Noto Sans Myanmar' / 'Padauk' → those families (bundled/installed).
/// - Georgia / Courier / Impact / Trebuchet /Verdana → platform families.
TextStyle canvasTextStyle(
  String? fontFamily, {
  double fontSize = 48,
  Color color = const Color(0xFFFFFFFF),
  int fontWeight = 400,
  TextAlign align = TextAlign.left,
  double? lineHeight,
}) {
  final stack = fontFamily ?? '';
  String? family;
  if (stack.contains('Playfair Display')) {
    family = GoogleFonts.playfairDisplay().fontFamily;
  } else if (stack.contains('Montserrat')) {
    family = GoogleFonts.montserrat().fontFamily;
  } else if (stack.contains('Roboto')) {
    family = GoogleFonts.roboto().fontFamily;
  } else if (stack.contains('Oswald')) {
    family = GoogleFonts.oswald().fontFamily;
  } else if (stack.contains('Lora')) {
    family = GoogleFonts.lora().fontFamily;
  } else if (stack.contains('Poppins')) {
    family = GoogleFonts.poppins().fontFamily;
  } else if (stack.contains('Bebas Neue')) {
    family = GoogleFonts.bebasNeue().fontFamily;
  } else if (stack.contains('Dancing Script')) {
    family = GoogleFonts.dancingScript().fontFamily;
  } else if (stack.contains('Merriweather')) {
    family = GoogleFonts.merriweather().fontFamily;
  } else if (stack.contains('Raleway')) {
    family = GoogleFonts.raleway().fontFamily;
  } else if (stack.contains('Noto Sans Myanmar')) {
    family = 'Noto Sans Myanmar';
  } else if (stack.contains('Padauk')) {
    family = 'Padauk';
  } else if (stack.contains('Georgia')) {
    family = 'Georgia';
  } else if (stack.contains('Courier')) {
    family = 'Courier New';
  } else if (stack.contains('Impact')) {
    family = 'Impact';
  } else if (stack.contains('Trebuchet')) {
    family = 'Trebuchet MS';
  } else if (stack.contains('Verdana')) {
    family = 'Verdana';
  }
  // 'Inter, system-ui, sans-serif' and '' fall through to the app default.

  return TextStyle(
    fontFamily: family,
    fontFamilyFallback: canvasFontFallbacks,
    fontSize: fontSize,
    color: color,
    fontWeight: canvasFontWeight(fontWeight),
    height: lineHeight ?? 1.15,
  );
}

/// CSS font-weight integer (100..900) → nearest [FontWeight].
FontWeight canvasFontWeight(int weight) {
  if (weight <= 100) return FontWeight.w100;
  if (weight <= 200) return FontWeight.w200;
  if (weight <= 300) return FontWeight.w300;
  if (weight <= 400) return FontWeight.w400;
  if (weight <= 500) return FontWeight.w500;
  if (weight <= 600) return FontWeight.w600;
  if (weight <= 700) return FontWeight.w700;
  if (weight <= 800) return FontWeight.w800;
  return FontWeight.w900;
}

/// Common CSS named colors (the values canvas data can realistically carry
/// beyond hex; the full CSS list has 148 — this covers the everyday ones).
const Map<String, Color> _namedColors = {
  'white': Color(0xFFFFFFFF),
  'black': Color(0xFF000000),
  'red': Color(0xFFFF0000),
  'green': Color(0xFF008000),
  'blue': Color(0xFF0000FF),
  'yellow': Color(0xFFFFFF00),
  'cyan': Color(0xFF00FFFF),
  'aqua': Color(0xFF00FFFF),
  'magenta': Color(0xFFFF00FF),
  'fuchsia': Color(0xFFFF00FF),
  'silver': Color(0xFFC0C0C0),
  'gray': Color(0xFF808080),
  'grey': Color(0xFF808080),
  'maroon': Color(0xFF800000),
  'olive': Color(0xFF808000),
  'lime': Color(0xFF00FF00),
  'purple': Color(0xFF800080),
  'teal': Color(0xFF008080),
  'navy': Color(0xFF000080),
  'orange': Color(0xFFFFA500),
  'gold': Color(0xFFFFD700),
  'pink': Color(0xFFFFC0CB),
  'brown': Color(0xFFA52A2A),
  'darkred': Color(0xFF8B0000),
  'darkgreen': Color(0xFF006400),
  'darkblue': Color(0xFF00008B),
  'lightblue': Color(0xFFADD8E6),
  'lightgray': Color(0xFFD3D3D3),
  'lightgrey': Color(0xFFD3D3D3),
  'darkgray': Color(0xFFA9A9A9),
  'darkgrey': Color(0xFFA9A9A9),
  'dimgray': Color(0xFF696969),
  'dimgrey': Color(0xFF696969),
  'gainsboro': Color(0xFFDCDCDC),
  'indigo': Color(0xFF4B0082),
  'violet': Color(0xFFEE82EE),
  'crimson': Color(0xFFDC143C),
  'coral': Color(0xFFFF7F50),
  'salmon': Color(0xFFFA8072),
  'khaki': Color(0xFFF0E68C),
  'lavender': Color(0xFFE6E6FA),
  'beige': Color(0xFFF5F5DC),
  'ivory': Color(0xFFFFFFF0),
  'turquoise': Color(0xFF40E0D0),
  'skyblue': Color(0xFF87CEEB),
  'steelblue': Color(0xFF4682B4),
  'slategray': Color(0xFF708090),
  'darkslategray': Color(0xFF2F4F4F),
};

Color? _parseRgbFunction(String s) {
  final open = s.indexOf('(');
  final close = s.lastIndexOf(')');
  if (open == -1 || close == -1 || close < open) return null;
  final parts = s
      .substring(open + 1, close)
      .split(RegExp(r'[,\s]+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.length < 3) return null;
  double? channel(String p) {
    if (p.endsWith('%')) {
      final n = double.tryParse(p.substring(0, p.length - 1));
      return n == null ? null : (n * 255 / 100).clamp(0, 255);
    }
    final n = double.tryParse(p);
    return n == null ? null : n.clamp(0, 255);
  }

  final r = channel(parts[0]);
  final g = channel(parts[1]);
  final b = channel(parts[2]);
  if (r == null || g == null || b == null) return null;
  double a = 255;
  if (parts.length >= 4) {
    final ap = parts[3];
    final isPercent = ap.endsWith('%');
    final an = double.tryParse(isPercent ? ap.substring(0, ap.length - 1) : ap);
    if (an == null) return null;
    a = (isPercent ? an * 255 / 100 : an * 255).clamp(0, 255);
  }
  return Color((a.round() & 0xFF) << 24 |
      (r.round() & 0xFF) << 16 |
      (g.round() & 0xFF) << 8 |
      (b.round() & 0xFF));
}

/// Parses CSS colors stored on canvas elements/backgrounds:
/// `#RGB`, `#RGBA` (CSS 4-digit order: alpha LAST), `#RRGGBB`,
/// `#RRGGBBAA`, `rgb(...)` / `rgba(...)`, common named colors and
/// `transparent`. Flutter's Color int is 0xAARRGGBB.
/// Returns null for unparseable values (callers decide the fallback).
Color? parseCanvasColor(String? value) {
  final v = value?.trim();
  if (v == null || v.isEmpty) return null;
  final lower = v.toLowerCase();
  if (lower == 'transparent') return const Color(0x00000000);

  final named = _namedColors[lower];
  if (named != null) return named;

  if (lower.startsWith('rgb')) return _parseRgbFunction(lower);

  if (!lower.startsWith('#')) return null;
  final hex = lower.substring(1);
  int? byte(int start, int end) =>
      int.tryParse(hex.substring(start, end), radix: 16);
  int? nibble(int i) => byte(i, i + 1);
  try {
    switch (hex.length) {
      case 3: // #RGB → opaque
        return Color(0xFF000000 |
            (nibble(0)! * 17) << 16 |
            (nibble(1)! * 17) << 8 |
            (nibble(2)! * 17));
      case 4: // #RGBA (CSS order — alpha is the LAST digit)
        return Color((nibble(3)! * 17) << 24 |
            (nibble(0)! * 17) << 16 |
            (nibble(1)! * 17) << 8 |
            (nibble(2)! * 17));
      case 6: // #RRGGBB → opaque
        return Color(0xFF000000 |
            byte(0, 2)! << 16 |
            byte(2, 4)! << 8 |
            byte(4, 6)!);
      case 8: // #RRGGBBAA (CSS order)
        return Color(byte(6, 8)! << 24 |
            byte(0, 2)! << 16 |
            byte(2, 4)! << 8 |
            byte(4, 6)!);
    }
  } catch (_) {
    return null;
  }
  return null;
}
