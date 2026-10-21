import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'clay.dart';

/// "Clay": a soft lavender world where every surface is a puffy lump of
/// modelling clay, lit from the top left. Candy colours sit on top; deep
/// indigo ink does all the reading.
abstract final class FunzyColors {
  /// The table the clay sits on.
  static const bg = Color(0xFFE8E3F6);

  /// Raised clay (cards, panels): a touch lighter than [bg].
  static const surface = Color(0xFFF4F1FC);

  /// Pressed-in clay (wells, unselected chips, inactive buttons).
  static const surfaceHigh = Color(0xFFD9D2EE);

  /// Text, icons and any marking that sits on the light surfaces and on the
  /// candy fills below.
  static const ink = Color(0xFF2A2350);

  /// Tint of every cast shadow; clay shadows are violet, never grey.
  static const shadow = Color(0xFF5B3FA0);

  static const primary = Color(0xFFA78BFA);

  /// [primary] darkened enough to read as a line or text on the light surfaces.
  static const primaryDeep = Color(0xFF6D4FD6);

  /// Text and icons that sit on top of [primary] and the other candy fills.
  static const onAccent = ink;
  static const markX = Color(0xFFFF7EB0);
  static const markO = Color(0xFF4FD1F5);
  static const gold = Color(0xFFFFC857);
  static const mint = Color(0xFF5EE6A8);
  static const textMuted = Color(0xFF5E5683);

  /// Dark game arenas (rink, fight stage) stay dark: clay in a night room.
  static const stage = Color(0xFF14102A);

  /// Secondary text on the dark arenas.
  static const onStageMuted = Color(0xFFB9B1DC);

  static const _players = [
    Color(0xFFFF7EB0),
    Color(0xFF4FD1F5),
    Color(0xFF9BE15D),
    Color(0xFFFFA257),
    Color(0xFFB49CFF),
    Color(0xFFFFD85E),
  ];

  /// Stable colour for the n-th player in a room.
  static Color player(int index) => _players[index % _players.length];

  /// A candy colour deepened until it reads as text on the light surfaces.
  static Color deep(Color c) {
    final hsl = HSLColor.fromColor(c);
    return hsl
        .withLightness((hsl.lightness * 0.55).clamp(0.0, 0.36))
        .withSaturation((hsl.saturation + 0.1).clamp(0.0, 1.0))
        .toColor();
  }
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
  color: color ?? FunzyColors.ink,
  letterSpacing: letterSpacing,
  height: height,
);

/// Corner radius of cards and inputs; buttons and chips are fully round.
const funzyCardRadius = 28.0;

/// The clay shading laid over a button's own fill: its shadows outside the
/// edge, a highlight on the top left and a shade on the bottom right inside,
/// all flipped (pushed in) while pressed.
Widget _clayButtonBackground(
  BuildContext context,
  Set<WidgetState> states,
  Widget? child,
) {
  return CustomPaint(
    painter: ClayPainter(
      radius: 999,
      depth: 6,
      inset: states.contains(WidgetState.pressed),
      shadows:
          !states.contains(WidgetState.disabled) &&
          !states.contains(WidgetState.pressed),
      fill: false,
    ),
    child: child,
  );
}

/// The slider's handle: a little ball of clay.
class _ClayThumb extends SliderComponentShape {
  const _ClayThumb();

  static const _size = 34.0;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size.square(_size);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    canvas.save();
    canvas.translate(center.dx - _size / 2, center.dy - _size / 2);
    ClayPainter(
      color: sliderTheme.thumbColor ?? FunzyColors.primary,
      radius: _size,
      depth: 5,
    ).paint(canvas, const Size.square(_size));
    canvas.restore();
  }
}

ThemeData funzyTheme() {
  const scheme = ColorScheme.light(
    primary: FunzyColors.primary,
    onPrimary: FunzyColors.onAccent,
    secondary: FunzyColors.markO,
    onSecondary: FunzyColors.onAccent,
    tertiary: FunzyColors.markX,
    surface: FunzyColors.surface,
    onSurface: FunzyColors.ink,
    surfaceContainerHighest: FunzyColors.surfaceHigh,
    error: Color(0xFFD6336C),
  );
  const radius = BorderRadius.all(Radius.circular(funzyCardRadius));
  const pill = StadiumBorder();
  final liftShadow = FunzyColors.shadow.withValues(alpha: 0.55);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: FunzyColors.bg,
    splashFactory: NoSplash.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: FunzyColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      systemOverlayStyle: SystemUiOverlayStyle.dark,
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
      surfaceTintColor: Colors.transparent,
      shadowColor: liftShadow,
      elevation: 14,
      shape: const RoundedRectangleBorder(borderRadius: radius),
      titleTextStyle: funzyDisplay(size: 26),
      contentTextStyle: const TextStyle(
        color: FunzyColors.ink,
        fontSize: 16,
        height: 1.4,
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: FunzyColors.surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: pill,
      side: BorderSide(color: Colors.white.withValues(alpha: 0.9), width: 2),
      backgroundColor: FunzyColors.surface,
      selectedColor: FunzyColors.primary,
      disabledColor: FunzyColors.surfaceHigh,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      pressElevation: 0,
      checkmarkColor: FunzyColors.onAccent,
      labelStyle: const TextStyle(
        color: FunzyColors.ink,
        fontWeight: FontWeight.w800,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(58),
        shape: pill,
        backgroundColor: FunzyColors.primary,
        foregroundColor: FunzyColors.onAccent,
        disabledBackgroundColor: FunzyColors.surfaceHigh,
        disabledForegroundColor: FunzyColors.textMuted.withValues(alpha: 0.6),
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        backgroundBuilder: _clayButtonBackground,
        textStyle: funzyDisplay(size: 20, letterSpacing: 0.4),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: pill,
        foregroundColor: FunzyColors.ink,
        textStyle: funzyDisplay(size: 17, letterSpacing: 0.3),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(58),
        shape: pill,
        backgroundColor: FunzyColors.surface,
        foregroundColor: FunzyColors.ink,
        disabledBackgroundColor: FunzyColors.surfaceHigh,
        disabledForegroundColor: FunzyColors.textMuted.withValues(alpha: 0.6),
        side: BorderSide.none,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        backgroundBuilder: _clayButtonBackground,
        textStyle: funzyDisplay(size: 20, letterSpacing: 0.4),
      ),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 12,
      activeTrackColor: FunzyColors.primaryDeep,
      inactiveTrackColor: FunzyColors.surfaceHigh,
      thumbColor: FunzyColors.primary,
      overlayColor: FunzyColors.primary.withValues(alpha: 0.2),
      disabledActiveTrackColor: FunzyColors.textMuted.withValues(alpha: 0.4),
      disabledInactiveTrackColor: FunzyColors.surfaceHigh,
      disabledThumbColor: FunzyColors.surfaceHigh,
      thumbShape: const _ClayThumb(),
      trackShape: const RoundedRectSliderTrackShape(),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? FunzyColors.primaryDeep
            : FunzyColors.surfaceHigh,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: FunzyColors.ink),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: FunzyColors.surfaceHigh,
      labelStyle: const TextStyle(color: FunzyColors.textMuted),
      hintStyle: TextStyle(color: FunzyColors.textMuted.withValues(alpha: 0.6)),
      border: const OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide.none,
      ),
      focusedBorder: const OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: FunzyColors.primary, width: 3),
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: FunzyColors.primaryDeep,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: FunzyColors.ink,
      contentTextStyle: const TextStyle(
        color: Colors.white,
        fontWeight: FontWeight.w600,
      ),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(22)),
      ),
    ),
  );
}
