import 'package:flutter/material.dart';

/// "Arcade Black": flat near-black surfaces with a neon lime accent.
abstract final class FunzyColors {
  static const bg = Color(0xFF0E0E10);
  static const surface = Color(0xFF1A1A1E);
  static const surfaceHigh = Color(0xFF26262C);
  static const primary = Color(0xFFC6F432);

  /// Text and icons that sit on top of [primary] and the other bright fills.
  static const onAccent = Color(0xFF0E0E10);
  static const markX = Color(0xFFFF3D8B);
  static const markO = Color(0xFF22D3EE);
  static const gold = Color(0xFFFFC857);
  static const textMuted = Color(0xFF9A9AA5);

  static const _players = [
    Color(0xFFFF3D8B),
    Color(0xFF22D3EE),
    Color(0xFFC6F432),
    Color(0xFFFF9F43),
    Color(0xFFB388FF),
    Color(0xFFFFE066),
  ];

  /// Stable colour for the n-th player in a room.
  static Color player(int index) => _players[index % _players.length];
}

/// Chunky rounded face for titles, buttons and banners. It has one weight, so
/// always pair it with the normal [FontWeight] (asking for bold smudges it).
const funzyDisplayFont = 'LilitaOne';

TextStyle funzyDisplay({
  double size = 20,
  Color? color,
  double? letterSpacing,
  double? height,
}) => TextStyle(
  fontFamily: funzyDisplayFont,
  fontSize: size,
  fontWeight: FontWeight.w400,
  color: color,
  letterSpacing: letterSpacing,
  height: height,
);

/// Corner radius of cards and inputs; buttons and chips are fully round.
const funzyCardRadius = 28.0;

ThemeData funzyTheme() {
  const scheme = ColorScheme.dark(
    primary: FunzyColors.primary,
    onPrimary: FunzyColors.onAccent,
    secondary: FunzyColors.markO,
    onSecondary: FunzyColors.onAccent,
    tertiary: FunzyColors.markX,
    surface: FunzyColors.surface,
    onSurface: Colors.white,
    surfaceContainerHighest: FunzyColors.surfaceHigh,
    error: Color(0xFFFF6B6B),
  );
  const radius = BorderRadius.all(Radius.circular(funzyCardRadius));
  const pill = StadiumBorder();
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: FunzyColors.bg,
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      titleTextStyle: funzyDisplay(size: 24, letterSpacing: 0.3),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: ZoomPageTransitionsBuilder(),
        TargetPlatform.linux: ZoomPageTransitionsBuilder(),
      },
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: FunzyColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: radius),
      titleTextStyle: funzyDisplay(size: 26),
    ),
    chipTheme: const ChipThemeData(
      shape: pill,
      side: BorderSide.none,
      backgroundColor: FunzyColors.surfaceHigh,
      padding: EdgeInsets.symmetric(horizontal: 6, vertical: 8),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(58),
        shape: pill,
        textStyle: funzyDisplay(size: 20, letterSpacing: 0.4),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: pill,
        textStyle: funzyDisplay(size: 17, letterSpacing: 0.3),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(58),
        shape: pill,
        side: const BorderSide(color: FunzyColors.surfaceHigh, width: 3),
        textStyle: funzyDisplay(size: 20, letterSpacing: 0.4),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: FunzyColors.surface,
      border: const OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide.none,
      ),
      focusedBorder: const OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: FunzyColors.primary, width: 2),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(22)),
      ),
    ),
  );
}
