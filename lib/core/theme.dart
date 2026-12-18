import 'package:flutter/material.dart';

/// HSL color helper matching the web app's CSS-variable design tokens
/// (src/index.css). Values are h/s/l in percent-like units (0-100 for h is
/// degrees, 0-100 for s/l).
class Hsl {
  const Hsl(this.h, this.s, this.l);
  final double h;
  final double s;
  final double l;

  Color get color =>
      HSLColor.fromAHSL(1, h, s / 100, l / 100).toColor();
}

/// Custom semantic colors from the web theme (chord/lyric/measure/sheet/nav).
@immutable
class AppSemanticColors extends ThemeExtension<AppSemanticColors> {
  const AppSemanticColors({
    required this.chordHighlight,
    required this.lyricText,
    required this.measureLine,
    required this.sheetBackground,
    required this.navButton,
    required this.navButtonForeground,
  });

  final Color chordHighlight;
  final Color lyricText;
  final Color measureLine;
  final Color sheetBackground;
  final Color navButton;
  final Color navButtonForeground;

  static final light = AppSemanticColors(
    chordHighlight: const Hsl(210, 100, 45).color,
    lyricText: const Hsl(215, 25, 25).color,
    measureLine: const Hsl(210, 20, 80).color,
    sheetBackground: const Hsl(45, 100, 99).color,
    navButton: const Hsl(189, 100, 50).color,
    navButtonForeground: const Hsl(220, 14, 11).color,
  );

  static final dark = AppSemanticColors(
    chordHighlight: const Hsl(210, 100, 60).color,
    lyricText: const Hsl(0, 0, 75).color,
    measureLine: const Hsl(0, 0, 25).color,
    sheetBackground: const Hsl(0, 0, 10).color,
    navButton: const Hsl(189, 100, 50).color,
    navButtonForeground: const Hsl(220, 14, 11).color,
  );

  @override
  AppSemanticColors copyWith({
    Color? chordHighlight,
    Color? lyricText,
    Color? measureLine,
    Color? sheetBackground,
    Color? navButton,
    Color? navButtonForeground,
  }) {
    return AppSemanticColors(
      chordHighlight: chordHighlight ?? this.chordHighlight,
      lyricText: lyricText ?? this.lyricText,
      measureLine: measureLine ?? this.measureLine,
      sheetBackground: sheetBackground ?? this.sheetBackground,
      navButton: navButton ?? this.navButton,
      navButtonForeground: navButtonForeground ?? this.navButtonForeground,
    );
  }

  @override
  AppSemanticColors lerp(ThemeExtension<AppSemanticColors>? other, double t) {
    if (other is! AppSemanticColors) return this;
    return AppSemanticColors(
      chordHighlight: Color.lerp(chordHighlight, other.chordHighlight, t)!,
      lyricText: Color.lerp(lyricText, other.lyricText, t)!,
      measureLine: Color.lerp(measureLine, other.measureLine, t)!,
      sheetBackground: Color.lerp(sheetBackground, other.sheetBackground, t)!,
      navButton: Color.lerp(navButton, other.navButton, t)!,
      navButtonForeground:
          Color.lerp(navButtonForeground, other.navButtonForeground, t)!,
    );
  }
}

extension AppThemeX on BuildContext {
  ThemeData get theme => Theme.of(this);
  ColorScheme get colors => Theme.of(this).colorScheme;
  AppSemanticColors get semantic =>
      Theme.of(this).extension<AppSemanticColors>() ?? AppSemanticColors.dark;
  TextTheme get text => Theme.of(this).textTheme;
}

class AppThemes {
  AppThemes._();

  static const double radius = 8; // --radius: 0.5rem

  static ThemeData dark() => _build(Brightness.dark);
  static ThemeData light() => _build(Brightness.light);

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;

    // CSS tokens from src/index.css (:root / .dark), all HSL.
    final background = isDark ? const Hsl(0, 0, 3) : const Hsl(210, 20, 98);
    final foreground = isDark ? const Hsl(0, 0, 95) : const Hsl(215, 25, 15);
    final card = isDark ? const Hsl(0, 0, 8) : const Hsl(0, 0, 100);
    final primary = isDark ? const Hsl(210, 100, 55) : const Hsl(210, 100, 45);
    final secondary = isDark ? const Hsl(0, 0, 15) : const Hsl(210, 10, 94);
    final secondaryFg = isDark ? const Hsl(0, 0, 85) : const Hsl(215, 25, 25);
    final muted = isDark ? const Hsl(0, 0, 15) : const Hsl(210, 10, 94);
    final mutedFg = isDark ? const Hsl(0, 0, 65) : const Hsl(215, 15, 55);
    final accent = isDark ? const Hsl(40, 85, 60) : const Hsl(40, 85, 65);
    final accentFg = isDark ? const Hsl(0, 0, 100) : const Hsl(215, 25, 15);
    final destructive = isDark ? const Hsl(0, 75, 55) : const Hsl(0, 84, 60);
    final border = isDark ? const Hsl(0, 0, 18) : const Hsl(210, 15, 88);

    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: primary.color,
      onPrimary: Colors.white,
      secondary: secondary.color,
      onSecondary: secondaryFg.color,
      error: destructive.color,
      onError: Colors.white,
      surface: card.color,
      onSurface: foreground.color,
      surfaceContainerLowest: background.color,
      surfaceContainerLow: card.color,
      surfaceContainer: card.color,
      outline: border.color,
      outlineVariant: border.color,
    );

    // Montserrat is bundled as an asset font (pubspec), matching the web
    // app's UI typography without runtime downloads.
    final textTheme = ThemeData(brightness: brightness)
        .textTheme
        .apply(
          bodyColor: foreground.color,
          displayColor: foreground.color,
        );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: background.color,
      canvasColor: background.color,
      fontFamily: 'Montserrat',
      textTheme: textTheme,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      cardTheme: CardThemeData(
        color: card.color,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: border.color),
        ),
        margin: EdgeInsets.zero,
      ),
      dividerTheme: DividerThemeData(color: border.color, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? const Hsl(0, 0, 12).color : Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius - 2),
          borderSide: BorderSide(color: border.color),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius - 2),
          borderSide: BorderSide(color: border.color),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius - 2),
          borderSide: BorderSide(color: primary.color, width: 1.5),
        ),
        hintStyle: TextStyle(color: mutedFg.color),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary.color,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius - 2),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          textStyle: const TextStyle(fontWeight: FontWeight.w500),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: foreground.color,
          side: BorderSide(color: border.color),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius - 2),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary.color,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: card.color,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: border.color),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: card.color,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: card.color,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius - 2),
          side: BorderSide(color: border.color),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: isDark ? const Hsl(0, 0, 20).color : const Hsl(215, 25, 20).color,
          borderRadius: BorderRadius.circular(6),
        ),
        textStyle: TextStyle(color: isDark ? const Hsl(0, 0, 90).color : Colors.white),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: background.color,
        indicatorColor: Colors.transparent,
        height: 80,
        labelTextStyle: WidgetStateProperty.all(
          TextStyle(color: mutedFg.color, fontSize: 0),
        ),
      ),
      extensions: [isDark ? AppSemanticColors.dark : AppSemanticColors.light],
    );
  }
}
