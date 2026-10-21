import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'theme.dart';

/// Paints a lump of modelling clay lit from the top left: a violet cast
/// shadow below, a white bounce of light above, a soft gradient fill, and
/// inside the edge a highlight (top left) and a shade (bottom right).
///
/// [inset] turns it inside out into a dent pushed into the table. [shadows]
/// and [fill] can be switched off to lay only the inner shading over a fill
/// that something else paints (e.g. a Material button).
class ClayPainter extends CustomPainter {
  const ClayPainter({
    this.color = FunzyColors.surface,
    this.radius = funzyCardRadius,
    this.depth = 8,
    this.inset = false,
    this.shadows = true,
    this.fill = true,
    this.ring,
  });

  final Color color;

  /// Corner radius; anything past half the short side makes a pill or circle.
  final double radius;

  /// How far the clay stands out; shadows and shading scale with it.
  final double depth;
  final bool inset;
  final bool shadows;
  final bool fill;

  /// An outline in a candy colour (a selected card, say).
  final Color? ring;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final r = math.min(radius, size.shortestSide / 2);
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(r));
    final d = depth;

    if (shadows && !inset) {
      canvas.save();
      if (!fill) {
        // Something else paints the fill: keep the shadows off it.
        canvas.clipPath(
          Path()
            ..fillType = PathFillType.evenOdd
            ..addRect(rect.inflate(d * 8))
            ..addRRect(rrect),
        );
      }
      canvas.drawRRect(
        rrect.shift(Offset(d * 0.5, d * 0.95)),
        Paint()
          ..color = FunzyColors.shadow.withValues(alpha: 0.32)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, d * 0.9),
      );
      canvas.drawRRect(
        rrect.shift(Offset(-d * 0.55, -d * 0.6)),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.9)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, d * 0.7),
      );
      canvas.restore();
    }

    if (fill) {
      canvas.drawRRect(
        rrect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: inset
                ? [_shade(color, -0.05), _shade(color, 0.04)]
                : [_shade(color, 0.08), _shade(color, -0.05)],
          ).createShader(rect),
      );
    }

    // Inner shading: the area outside the shape, shifted and blurred, shows
    // up as a soft band just inside the edge it was shifted away from.
    canvas.save();
    canvas.clipRRect(rrect);
    final big = rect.inflate(d * 8);
    Path outside(Offset by) => Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(big)
      ..addRRect(rrect.shift(by));
    final light = Colors.white.withValues(alpha: inset ? 0.7 : 0.8);
    final dark = FunzyColors.shadow.withValues(alpha: inset ? 0.3 : 0.2);
    canvas.drawPath(
      outside(Offset(d * 0.55, d * 0.55)),
      Paint()
        ..color = inset ? dark : light
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, d * 0.5),
    );
    canvas.drawPath(
      outside(Offset(-d * 0.7, -d * 0.7)),
      Paint()
        ..color = inset ? light : dark
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, d * 0.65),
    );
    canvas.restore();

    if (ring != null) {
      canvas.drawRRect(
        rrect.deflate(1.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = ring!,
      );
    }
  }

  static Color _shade(Color c, double amount) => amount >= 0
      ? Color.lerp(c, Colors.white, amount)!
      : Color.lerp(c, FunzyColors.shadow, -amount)!;

  @override
  bool shouldRepaint(ClayPainter old) =>
      old.color != color ||
      old.radius != radius ||
      old.depth != depth ||
      old.inset != inset ||
      old.shadows != shadows ||
      old.fill != fill ||
      old.ring != ring;
}

/// A lump of clay around [child]. Give [color] for a candy fill; [inset]
/// pushes it into the table instead (text fields, tracks, wells).
class Clay extends StatelessWidget {
  const Clay({
    super.key,
    this.child,
    this.color = FunzyColors.surface,
    this.radius = funzyCardRadius,
    this.depth = 8,
    this.inset = false,
    this.padding,
    this.width,
    this.height,
    this.ring,
  });

  /// A round lump (an avatar, a pad button).
  const Clay.circle({
    super.key,
    this.child,
    this.color = FunzyColors.surface,
    this.depth = 5,
    this.inset = false,
    double? size,
    this.ring,
  }) : radius = 999,
       padding = null,
       width = size,
       height = size;

  final Widget? child;
  final Color color;
  final double radius;
  final double depth;
  final bool inset;
  final EdgeInsetsGeometry? padding;
  final double? width;
  final double? height;
  final Color? ring;

  @override
  Widget build(BuildContext context) {
    Widget content = CustomPaint(
      painter: ClayPainter(
        color: color,
        radius: radius,
        depth: depth,
        inset: inset,
        ring: ring,
      ),
      child: padding == null || child == null
          ? child
          : Padding(padding: padding!, child: child),
    );
    if (width != null || height != null) {
      content = SizedBox(width: width, height: height, child: content);
    }
    return content;
  }
}

/// A text field pushed into the clay. Use [clayFieldDecoration] for the field
/// inside so the theme's own filled box doesn't paint over the dent.
class ClayWell extends StatelessWidget {
  const ClayWell({super.key, required this.child, this.height});

  final Widget child;
  final double? height;

  @override
  Widget build(BuildContext context) => Clay(
    inset: true,
    color: FunzyColors.surfaceHigh,
    radius: funzyCardRadius,
    depth: 6,
    height: height,
    padding: const EdgeInsets.symmetric(horizontal: 18),
    child: child,
  );
}

/// Decoration for a field sitting in a [ClayWell] (or a card): no box, no
/// outline, the surrounding clay does the work.
InputDecoration clayFieldDecoration({String? hintText, String? labelText}) =>
    InputDecoration(
      hintText: hintText,
      labelText: labelText,
      filled: false,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      errorBorder: InputBorder.none,
      focusedErrorBorder: InputBorder.none,
    );
