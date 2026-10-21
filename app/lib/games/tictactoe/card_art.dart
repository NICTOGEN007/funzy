import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../ui/theme.dart';

/// Artwork for Tic-Tac-Toe's lobby card: marks pop onto a fat board one by one
/// until a diagonal wins, then the board clears. [t] loops 0..1.
class TicTacToeArt extends CustomPainter {
  TicTacToeArt(this.t) : super(repaint: t);

  final Animation<double> t;

  static const ink = Color(0xFF3B2D4F);
  static const _o = Color(0xFF1E90E6);

  // Which mark goes where, in the order they appear: (column, row, isX).
  static const _moves = <(int, int, bool)>[
    (0, 0, true),
    (1, 0, false),
    (1, 1, true),
    (2, 1, false),
    (2, 2, true),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final side = w * 0.74;
    final left = (w - side) / 2;
    final top = h - side - w * 0.07;
    final cell = side / 3;
    Offset centre(int c, int r) =>
        Offset(left + (c + 0.5) * cell, top + (r + 0.5) * cell);

    // Fat rounded grid lines.
    final grid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.036
      ..strokeCap = StrokeCap.round
      ..color = ink;
    for (var i = 1; i <= 2; i++) {
      canvas.drawLine(
        Offset(left + i * cell, top + cell * 0.08),
        Offset(left + i * cell, top + side - cell * 0.08),
        grid,
      );
      canvas.drawLine(
        Offset(left + cell * 0.08, top + i * cell),
        Offset(left + side - cell * 0.08, top + i * cell),
        grid,
      );
    }

    // Timeline over one loop: marks at 0.05 .. 0.45, win line 0.5 .. 0.62,
    // hold, then everything fades out at the end.
    final u = t.value;
    final fade = u > 0.9 ? 1 - (u - 0.9) / 0.1 : 1.0;
    for (final (i, (c, r, isX)) in _moves.indexed) {
      final start = 0.05 + i * 0.1;
      final k = ((u - start) / 0.09).clamp(0.0, 1.0);
      if (k == 0) continue;
      final scale = Curves.easeOutBack.transform(k);
      _mark(canvas, centre(c, r), cell * 0.3 * scale, isX, fade);
    }

    final winK = ((u - 0.5) / 0.12).clamp(0.0, 1.0);
    if (winK > 0) {
      final a = centre(0, 0), b = centre(2, 2);
      final end = Offset.lerp(a, b, Curves.easeInOut.transform(winK))!;
      canvas.drawLine(
        a,
        end,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.05
          ..strokeCap = StrokeCap.round
          ..color = FunzyColors.gold.withValues(alpha: 0.5 * fade)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.03),
      );
      canvas.drawLine(
        a,
        end,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.022
          ..strokeCap = StrokeCap.round
          ..color = FunzyColors.gold.withValues(alpha: fade),
      );
    }
  }

  void _mark(Canvas canvas, Offset c, double r, bool isX, double alpha) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.62
      ..strokeCap = StrokeCap.round
      ..color = (isX ? FunzyColors.markX : _o).withValues(alpha: alpha);
    if (isX) {
      canvas.drawLine(c + Offset(-r, -r), c + Offset(r, r), paint);
      canvas.drawLine(c + Offset(r, -r), c + Offset(-r, r), paint);
    } else {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        0,
        2 * math.pi,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(TicTacToeArt old) => old.t != t;
}
