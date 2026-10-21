import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../ui/theme.dart';

/// Artwork for Glow Hockey's lobby card: a neon rink, a puck sliding between
/// two mallets and a goal mouth. [t] loops 0..1.
class HockeyArt extends CustomPainter {
  HockeyArt(this.t) : super(repaint: t);

  final Animation<double> t;

  static const _pink = FunzyColors.markX;
  static const _cyan = FunzyColors.markO;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final phase = t.value * 2 * math.pi;
    Offset at(double x, double y) => Offset(x * w, y * h);

    Paint glow(Color c, double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..color = c.withValues(alpha: 0.45)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, width * 1.6);
    Paint line(Color c, double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..color = c;

    // Centre line and circle.
    final centre = at(0.5, 0.64);
    canvas.drawLine(
      at(0, 0.64),
      at(1, 0.64),
      line(Colors.white.withValues(alpha: 0.14), w * 0.012),
    );
    canvas.drawCircle(centre, w * 0.3, glow(_cyan, w * 0.016));
    canvas.drawCircle(centre, w * 0.3, line(_cyan, w * 0.014));
    canvas.drawCircle(
      centre,
      w * 0.014,
      Paint()..color = Colors.white.withValues(alpha: 0.5),
    );

    // The goal mouth at the bottom, a curvy arc.
    final goal = Rect.fromCenter(
      center: at(0.5, 1.02),
      width: w * 0.62,
      height: h * 0.34,
    );
    canvas.drawArc(goal, math.pi, math.pi, false, glow(_pink, w * 0.02));
    canvas.drawArc(goal, math.pi, math.pi, false, line(_pink, w * 0.018));

    // The puck swings left and right with a fading trail.
    Offset puckAt(double ph) =>
        at(0.5 + 0.2 * math.sin(ph), 0.66 + 0.07 * math.sin(2 * ph + 0.6));
    for (var i = 8; i >= 1; i--) {
      final f = 1 - i / 9;
      canvas.drawCircle(
        puckAt(phase - i * 0.11),
        w * 0.04 * (0.4 + 0.6 * f),
        Paint()..color = Colors.white.withValues(alpha: 0.2 * f),
      );
    }
    final puck = puckAt(phase);
    canvas.drawCircle(
      puck,
      w * 0.085,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.3)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.04),
    );
    canvas.drawCircle(puck, w * 0.05, Paint()..color = const Color(0xFF15151A));
    canvas.drawCircle(puck, w * 0.043, line(Colors.white, w * 0.014));

    // Two mallets that lean towards the puck.
    _mallet(canvas, w, at(0.62 + 0.04 * math.sin(phase + 1), 0.87), _pink);
    _mallet(canvas, w, at(0.27 + 0.04 * math.sin(phase + 3), 0.5), _cyan);

    _twinkle(canvas, at(0.14, 0.42), w * 0.035, phase);
    _twinkle(canvas, at(0.88, 0.8), w * 0.028, phase + 2);
  }

  void _mallet(Canvas canvas, double w, Offset c, Color color) {
    final r = w * 0.115;
    canvas.drawCircle(
      c,
      r * 1.4,
      Paint()
        ..color = color.withValues(alpha: 0.4)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.55),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = ui.Gradient.radial(
          c.translate(-r * 0.25, -r * 0.3),
          r * 1.2,
          [Color.lerp(color, Colors.white, 0.55)!, color],
        ),
    );
    canvas.drawCircle(
      c,
      r * 0.52,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.16
        ..color = Colors.black.withValues(alpha: 0.28),
    );
  }

  void _twinkle(Canvas canvas, Offset c, double r, double phase) {
    final k = 0.6 + 0.4 * math.sin(phase * 2);
    final path = Path()
      ..moveTo(c.dx, c.dy - r * k)
      ..quadraticBezierTo(c.dx, c.dy, c.dx + r * k, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy + r * k)
      ..quadraticBezierTo(c.dx, c.dy, c.dx - r * k, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy - r * k);
    canvas.drawPath(
      path,
      Paint()..color = Colors.white.withValues(alpha: 0.85),
    );
  }

  @override
  bool shouldRepaint(HockeyArt old) => old.t != t;
}
