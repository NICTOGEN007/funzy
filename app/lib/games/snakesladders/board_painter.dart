import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:funzy_games/funzy_games.dart';

import '../../ui/theme.dart';

/// Pixel centre of [square] on a board of side [side]. Square 0 (not yet on
/// the board) is the start strip under the first row; [slot] spreads waiting
/// pieces along it.
Offset squareCenter(int square, double side, {int slot = 0}) {
  final c = side / 10;
  if (square <= 0) return Offset(c * 0.6 + slot * c * 0.55, side + c * 0.5);
  final (col, row) = squareToCell(square);
  return Offset(col * c + c / 2, (9 - row) * c + c / 2);
}

/// The 10x10 grid with numbers, ladders and snakes, plus the start strip.
class BoardPainter extends CustomPainter {
  const BoardPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.width;
    final c = side / 10;

    // Squares.
    for (var n = 1; n <= boardSize; n++) {
      final (col, row) = squareToCell(n);
      final rect = Rect.fromLTWH(col * c, (9 - row) * c, c, c).deflate(0.5);
      final alt = (col + row).isEven;
      final paint = Paint()
        ..color = n == boardSize
            ? FunzyColors.gold.withValues(alpha: 0.35)
            : (alt ? FunzyColors.surface : FunzyColors.surfaceHigh);
      canvas.drawRect(rect, paint);
      _text(
        canvas,
        '$n',
        Offset(col * c + 3, (9 - row) * c + 2),
        fontSize: math.max(7, c * 0.24),
        color: FunzyColors.textMuted.withValues(alpha: 0.75),
      );
    }

    // Start strip.
    final strip = Rect.fromLTWH(0, side, side, c);
    canvas.drawRect(strip, Paint()..color = FunzyColors.surface);
    _text(
      canvas,
      'START',
      Offset(side - c * 1.6, side + c * 0.32),
      fontSize: math.max(8, c * 0.3),
      color: FunzyColors.textMuted,
      bold: true,
    );

    ladders.forEach((a, b) => _ladder(canvas, a, b, side));
    snakes.forEach((head, tail) => _snake(canvas, head, tail, side));
  }

  void _ladder(Canvas canvas, int from, int to, double side) {
    final c = side / 10;
    final a = squareCenter(from, side);
    final b = squareCenter(to, side);
    final dir = b - a;
    final len = dir.distance;
    final unit = dir / len;
    final normal = Offset(-unit.dy, unit.dx) * (c * 0.14);
    final rail = Paint()
      ..color = FunzyColors.primary.withValues(alpha: 0.9)
      ..strokeWidth = math.max(2, c * 0.07)
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(a + normal, b + normal, rail);
    canvas.drawLine(a - normal, b - normal, rail);
    final rungs = math.max(2, (len / (c * 0.38)).floor());
    for (var i = 1; i < rungs; i++) {
      final p = a + dir * (i / rungs);
      canvas.drawLine(p + normal, p - normal, rail);
    }
  }

  void _snake(Canvas canvas, int head, int tail, double side) {
    final c = side / 10;
    final h = squareCenter(head, side);
    final t = squareCenter(tail, side);
    final dir = t - h;
    final len = dir.distance;
    final unit = dir / len;
    final normal = Offset(-unit.dy, unit.dx);
    final waves = math.max(2, (len / (c * 2.2)).round());

    final path = Path();
    const steps = 48;
    for (var i = 0; i <= steps; i++) {
      final u = i / steps;
      final wobble =
          math.sin(u * math.pi * waves) *
          c *
          0.28 *
          math.sin(u * math.pi).clamp(0.25, 1);
      final p = h + dir * u + normal * wobble;
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    final body = Paint()
      ..color = FunzyColors.markX.withValues(alpha: 0.9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(3, c * 0.2)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, body);
    canvas.drawPath(
      path,
      Paint()
        ..color = FunzyColors.bg.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, c * 0.05)
        ..strokeCap = StrokeCap.round,
    );
    // Head and eyes.
    canvas.drawCircle(h, c * 0.17, Paint()..color = FunzyColors.markX);
    final eye = Paint()..color = Colors.white;
    canvas.drawCircle(h + normal * c * 0.07 - unit * c * 0.04, c * 0.045, eye);
    canvas.drawCircle(h - normal * c * 0.07 - unit * c * 0.04, c * 0.045, eye);
  }

  void _text(
    Canvas canvas,
    String text,
    Offset at, {
    required double fontSize,
    required Color color,
    bool bold = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          color: color,
          fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at);
  }

  @override
  bool shouldRepaint(BoardPainter old) => false;
}
