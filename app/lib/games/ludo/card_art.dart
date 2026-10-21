import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'painter.dart';

/// Artwork for Ludo's lobby card: a tilted four-colour board with a token
/// hopping towards the middle and a tumbling die. [t] loops 0..1.
class LudoArt extends CustomPainter {
  LudoArt(this.t) : super(repaint: t);

  final Animation<double> t;

  static const ink = Color(0xFF3A1208);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final s = w * 0.7;
    final phase = t.value * 2 * math.pi;

    canvas.save();
    canvas.translate(w * 0.5, h - s * 0.5 - w * 0.07);
    canvas.rotate(0.1);

    final board = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: s, height: s),
      Radius.circular(s * 0.14),
    );
    canvas.drawRRect(
      board.shift(Offset(0, s * 0.03)),
      Paint()..color = Colors.black.withValues(alpha: 0.2),
    );
    canvas.drawRRect(board, Paint()..color = Colors.white);

    // Four coloured yards, a cross of path between them.
    final q = s * 0.4;
    for (var i = 0; i < 4; i++) {
      final cx = (i == 1 || i == 2 ? 1 : -1) * s * 0.23;
      final cy = (i >= 2 ? 1 : -1) * s * 0.23;
      final yard = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, cy), width: q, height: q),
        Radius.circular(q * 0.28),
      );
      canvas.drawRRect(yard, Paint()..color = ludoColor(i));
      for (final o in const [
        Offset(-0.22, -0.22),
        Offset(0.22, -0.22),
        Offset(-0.22, 0.22),
        Offset(0.22, 0.22),
      ]) {
        canvas.drawCircle(
          Offset(cx, cy) + o * q,
          q * 0.11,
          Paint()..color = Colors.white.withValues(alpha: 0.85),
        );
      }
    }
    final path = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = s * 0.05
      ..color = const Color(0xFFE6DCCB);
    canvas.drawLine(Offset(-s * 0.4, 0), Offset(s * 0.4, 0), path);
    canvas.drawLine(Offset(0, -s * 0.4), Offset(0, s * 0.4), path);
    canvas.drawCircle(Offset.zero, s * 0.07, Paint()..color = ludoColor(2));

    // A token hops in from the left along the path, then waits.
    final hop = (t.value / 0.7).clamp(0.0, 1.0);
    final x = -s * 0.4 + hop * s * 0.33;
    final lift = hop >= 1
        ? 0.0
        : (math.sin(hop * 6 * math.pi)).abs() * s * 0.05;
    final c = Offset(x, -lift);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(x, s * 0.035),
        width: s * 0.1,
        height: s * 0.035,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.18),
    );
    canvas.drawCircle(c, s * 0.058, Paint()..color = Colors.white);
    canvas.drawCircle(c, s * 0.05, Paint()..color = ludoColor(0));
    canvas.restore();

    // The die.
    final size2 = w * 0.17;
    canvas.save();
    canvas.translate(
      w * 0.84,
      h - s - w * 0.03 - math.sin(phase).abs() * w * 0.05,
    );
    canvas.rotate(-0.3 * math.sin(phase));
    final box = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: size2, height: size2),
      Radius.circular(size2 * 0.28),
    );
    canvas.drawRRect(
      box.shift(Offset(0, size2 * 0.08)),
      Paint()..color = Colors.black.withValues(alpha: 0.22),
    );
    canvas.drawRRect(box, Paint()..color = Colors.white);
    final pip = Paint()..color = ink;
    for (final o in const [
      Offset(-0.22, -0.22),
      Offset(0.22, 0.22),
      Offset(0, 0),
      Offset(0.22, -0.22),
      Offset(-0.22, 0.22),
    ]) {
      canvas.drawCircle(o * size2, size2 * 0.075, pip);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(LudoArt old) => old.t != t;
}
