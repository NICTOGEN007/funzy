import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../ui/theme.dart';

/// Artwork for Snakes & Ladders' lobby card: a tilted pastel board with a
/// ladder, a swaying snake, a pawn and a hopping die. [t] loops 0..1.
class SnakesLaddersArt extends CustomPainter {
  SnakesLaddersArt(this.t) : super(repaint: t);

  final Animation<double> t;

  static const _cells = [
    Color(0xFFFFE0EC),
    Color(0xFFE1F6D8),
    Color(0xFFFFF3C4),
    Color(0xFFD8E8FF),
  ];
  static const _green = Color(0xFF2FBF6B);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final phase = t.value * 2 * math.pi;
    final s = w * 0.7; // board side

    canvas.save();
    canvas.translate(w * 0.5, h - s * 0.5 - w * 0.07);
    canvas.rotate(-0.1);

    // Board.
    final board = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: s, height: s),
      Radius.circular(s * 0.12),
    );
    canvas.drawRRect(
      board.shift(Offset(0, s * 0.03)),
      Paint()
        ..color = const Color(0xFF1E6FD9).withValues(alpha: 0.25)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.05),
    );
    canvas.drawRRect(board, Paint()..color = Colors.white);
    final cell = s * 0.88 / 4;
    for (var r = 0; r < 4; r++) {
      for (var c = 0; c < 4; c++) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              -s * 0.44 + c * cell + cell * 0.04,
              -s * 0.44 + r * cell + cell * 0.04,
              cell * 0.92,
              cell * 0.92,
            ),
            Radius.circular(cell * 0.3),
          ),
          Paint()..color = _cells[(r + c * 2) % 4],
        );
      }
    }

    _ladder(canvas, s);
    _snake(canvas, s, phase);

    // A pawn bobbing on a square.
    final bob = math.sin(phase * 2).abs() * s * 0.03;
    final pawn = Offset(s * 0.19, s * 0.25 - bob);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(pawn.dx, s * 0.25 + cell * 0.32),
        width: cell * 0.6,
        height: cell * 0.16,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.12),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: pawn.translate(0, cell * 0.12),
          width: cell * 0.46,
          height: cell * 0.5,
        ),
        Radius.circular(cell * 0.23),
      ),
      Paint()..color = FunzyColors.markX,
    );
    canvas.drawCircle(
      pawn.translate(0, -cell * 0.18),
      cell * 0.2,
      Paint()..color = FunzyColors.markX,
    );
    canvas.drawCircle(
      pawn.translate(-cell * 0.06, -cell * 0.24),
      cell * 0.06,
      Paint()..color = Colors.white.withValues(alpha: 0.6),
    );
    canvas.restore();

    _die(
      canvas,
      Offset(w * 0.84, h - s - w * 0.02 - math.sin(phase).abs() * w * 0.05),
      w * 0.17,
      phase,
    );
  }

  void _ladder(Canvas canvas, double s) {
    final a = Offset(-s * 0.28, s * 0.4), b = Offset(-s * 0.02, -s * 0.4);
    final d = b - a;
    final n = Offset(-d.dy, d.dx) / d.distance;
    final off = n * (s * 0.07);
    final rail = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.04
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFFB8702E);
    for (var i = 1; i < 7; i++) {
      final p = Offset.lerp(a, b, i / 7)!;
      canvas.drawLine(
        p - off,
        p + off,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.032
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFFF0A95B),
      );
    }
    canvas.drawLine(a - off, b - off, rail);
    canvas.drawLine(a + off, b + off, rail);
  }

  void _snake(Canvas canvas, double s, double phase) {
    final sway = math.sin(phase) * s * 0.03;
    final path = Path()
      ..moveTo(s * 0.3, -s * 0.38)
      ..cubicTo(
        s * 0.06 + sway,
        -s * 0.3,
        s * 0.4 - sway,
        -s * 0.12,
        s * 0.22,
        s * 0.0,
      )
      ..cubicTo(
        s * 0.04 + sway,
        s * 0.12,
        s * 0.38 - sway,
        s * 0.2,
        s * 0.3,
        s * 0.38,
      );
    final width = s * 0.12;
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..color = _green,
    );
    // Stripes along the body.
    final metric = path.computeMetrics().first;
    for (var d = width * 0.6; d < metric.length - width; d += width * 1.1) {
      final tan = metric.getTangentForOffset(d)!;
      final nrm = Offset(-tan.vector.dy, tan.vector.dx) / tan.vector.distance;
      canvas.drawLine(
        tan.position - nrm * (width * 0.36),
        tan.position + nrm * (width * 0.36),
        Paint()
          ..strokeWidth = width * 0.3
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFFFFD84D),
      );
    }
    // Head at the top end, tongue out.
    final head = metric.getTangentForOffset(0)!;
    final dir = -head.vector / head.vector.distance;
    final side = Offset(-dir.dy, dir.dx);
    final c = head.position;
    canvas.drawLine(
      c + dir * (width * 0.5),
      c + dir * (width * 0.95),
      Paint()
        ..strokeWidth = width * 0.12
        ..strokeCap = StrokeCap.round
        ..color = FunzyColors.markX,
    );
    canvas.drawCircle(
      c,
      width * 0.64,
      Paint()..color = const Color(0xFF45D47F),
    );
    for (final sign in [-1.0, 1.0]) {
      final eye = c + dir * (width * 0.12) + side * (sign * width * 0.28);
      canvas.drawCircle(eye, width * 0.19, Paint()..color = Colors.white);
      canvas.drawCircle(
        eye + dir * (width * 0.05),
        width * 0.09,
        Paint()..color = const Color(0xFF16324F),
      );
    }
  }

  void _die(Canvas canvas, Offset c, double size, double phase) {
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(0.35 * math.sin(phase));
    final box = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: size, height: size),
      Radius.circular(size * 0.28),
    );
    canvas.drawRRect(
      box.shift(Offset(0, size * 0.08)),
      Paint()..color = const Color(0xFF1E6FD9).withValues(alpha: 0.3),
    );
    canvas.drawRRect(
      box,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, -size / 2),
          Offset(0, size / 2),
          [Colors.white, const Color(0xFFE3EEFB)],
        ),
    );
    final pip = Paint()..color = const Color(0xFF16324F);
    for (final o in const [
      Offset(-0.22, -0.22),
      Offset(0.22, -0.22),
      Offset(0, 0),
      Offset(-0.22, 0.22),
      Offset(0.22, 0.22),
    ]) {
      canvas.drawCircle(o * size, size * 0.075, pip);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(SnakesLaddersArt old) => old.t != t;
}
