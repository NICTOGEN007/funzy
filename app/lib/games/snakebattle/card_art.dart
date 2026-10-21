import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../ui/theme.dart';

/// Artwork for Snake Battle's lobby card: three neon snakes weaving round
/// some apples on the dark arena. [t] loops 0..1.
class SnakeBattleArt extends CustomPainter {
  SnakeBattleArt(this.t) : super(repaint: t);

  final Animation<double> t;

  static const _lime = FunzyColors.primary;
  static const _pink = FunzyColors.markX;
  static const _cyan = FunzyColors.markO;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final phase = t.value * 2 * math.pi;

    // Faint arena dots.
    final dot = Paint()..color = Colors.white.withValues(alpha: 0.06);
    for (var x = 0.0; x < w; x += w / 10) {
      for (var y = h * 0.3; y < h; y += w / 10) {
        canvas.drawCircle(Offset(x + w / 20, y), w * 0.008, dot);
      }
    }

    // A point sways a little, each with its own rhythm.
    Offset p(double x, double y, [double shift = 0, double amp = 0.012]) =>
        Offset(
          (x + amp * math.sin(phase + shift)) * w,
          (y + amp * math.cos(phase * 1.0 + shift)) * h,
        );

    final snakes = <(Color, List<Offset>)>[
      (
        _pink,
        [
          p(1.08, 1.0),
          p(0.86, 1.04, 1),
          p(0.7, 0.92, 2),
          p(0.7, 0.8, 3),
          p(0.7, 0.68, 4),
          p(0.92, 0.7, 5),
          p(0.9, 0.58, 6),
        ],
      ),
      (
        _cyan,
        [
          p(-0.08, 0.5),
          p(0.1, 0.46, 2),
          p(0.18, 0.58, 3),
          p(0.28, 0.7, 4),
          p(0.4, 0.62, 5),
          p(0.42, 0.52, 6),
          p(0.3, 0.44, 7),
        ],
      ),
      (
        _lime,
        [
          p(-0.1, 1.04),
          p(0.18, 1.06, 3),
          p(0.34, 0.96, 4),
          p(0.5, 0.86, 5),
          p(0.56, 0.74, 6),
          p(0.5, 0.62, 7),
          p(0.6, 0.5, 8),
        ],
      ),
    ];
    for (final (color, pts) in snakes) {
      _snake(canvas, w, pts, color);
    }

    // Apples.
    for (final (x, y, shift) in [
      (0.14, 0.78, 0.0),
      (0.84, 0.44, 2.0),
      (0.5, 0.97, 4.0),
    ]) {
      final pulse = 1 + 0.12 * math.sin(phase * 2 + shift);
      final c = Offset(x * w, y * h);
      canvas.drawCircle(
        c,
        w * 0.07 * pulse,
        Paint()
          ..color = FunzyColors.gold.withValues(alpha: 0.45)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.03),
      );
      canvas.drawCircle(
        c,
        w * 0.036 * pulse,
        Paint()..color = FunzyColors.gold,
      );
      canvas.drawCircle(
        c.translate(-w * 0.01, -w * 0.012),
        w * 0.011,
        Paint()..color = Colors.white.withValues(alpha: 0.9),
      );
    }
  }

  /// A smooth, thick snake through [pts] (a Catmull-Rom curve), head last.
  void _snake(Canvas canvas, double w, List<Offset> pts, Color color) {
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i < pts.length - 1; i++) {
      final p0 = pts[math.max(0, i - 1)];
      final p1 = pts[i];
      final p2 = pts[i + 1];
      final p3 = pts[math.min(pts.length - 1, i + 2)];
      path.cubicTo(
        p1.dx + (p2.dx - p0.dx) / 6,
        p1.dy + (p2.dy - p0.dy) / 6,
        p2.dx - (p3.dx - p1.dx) / 6,
        p2.dy - (p3.dy - p1.dy) / 6,
        p2.dx,
        p2.dy,
      );
    }
    final width = w * 0.105;
    Paint stroke(double wd, Color c) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = wd
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = c;

    canvas.drawPath(
      path,
      stroke(width * 1.7, color.withValues(alpha: 0.3))
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, width * 0.55),
    );
    canvas.drawPath(path, stroke(width, color));
    canvas.drawPath(
      path,
      stroke(
        width * 0.28,
        Color.lerp(color, Colors.white, 0.55)!.withValues(alpha: 0.6),
      ),
    );

    // Head and eyes, looking along the last stretch of the body.
    final metric = path.computeMetrics().last;
    final end = metric.length;
    final tangent = metric.getTangentForOffset(end)!;
    final head = tangent.position;
    final dir = tangent.vector / tangent.vector.distance;
    final side = Offset(-dir.dy, dir.dx);
    canvas.drawCircle(
      head,
      width * 0.66,
      Paint()..color = Color.lerp(color, Colors.white, 0.2)!,
    );
    for (final sign in [-1.0, 1.0]) {
      final eye = head + dir * (width * 0.16) + side * (sign * width * 0.3);
      canvas.drawCircle(eye, width * 0.2, Paint()..color = Colors.white);
      canvas.drawCircle(
        eye + dir * (width * 0.06),
        width * 0.1,
        Paint()..color = const Color(0xFF1B1030),
      );
    }
  }

  @override
  bool shouldRepaint(SnakeBattleArt old) => old.t != t;
}
