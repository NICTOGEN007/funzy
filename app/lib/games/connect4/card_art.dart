import 'package:flutter/material.dart';

import '../../ui/theme.dart';
import 'view.dart';

/// Artwork for Connect 4's lobby card: a blue frame, a few discs and one that
/// keeps dropping in. [t] loops 0..1.
class Connect4Art extends CustomPainter {
  Connect4Art(this.t) : super(repaint: t);

  final Animation<double> t;

  static const _cols = 5, _rows = 4;
  // (column, row from the top, is the first player's colour)
  static const _placed = <(int, int, bool)>[
    (1, 3, true),
    (2, 3, false),
    (3, 3, true),
    (2, 2, true),
    (1, 2, false),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final cell = w * 0.8 / _cols;
    final left = (w - cell * _cols) / 2;
    final top = h - cell * _rows - w * 0.08;
    Offset centre(int c, int r) =>
        Offset(left + (c + 0.5) * cell, top + (r + 0.5) * cell);
    Color colour(bool first) =>
        first ? FunzyColors.markX : const Color(0xFFFFC41F);

    final u = t.value;
    final fade = u > 0.9 ? 1 - (u - 0.9) / 0.1 : 1.0;

    // Discs go behind the frame.
    for (final (c, r, first) in _placed) {
      canvas.drawCircle(
        centre(c, r),
        cell * 0.4,
        Paint()..color = colour(first),
      );
    }
    // The dropping one lands in (3, 2) and then glows.
    final fall = ((u - 0.08) / 0.4).clamp(0.0, 1.0);
    if (fall > 0) {
      final target = centre(3, 2);
      final y =
          target.dy -
          (1 - Curves.bounceOut.transform(fall)) * (target.dy - top + cell);
      canvas.drawCircle(
        Offset(target.dx, y),
        cell * 0.4,
        Paint()..color = colour(false).withValues(alpha: fade),
      );
    }

    var frame = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, top, cell * _cols, cell * _rows),
          Radius.circular(cell * 0.35),
        ),
      );
    for (var r = 0; r < _rows; r++) {
      for (var c = 0; c < _cols; c++) {
        frame = Path.combine(
          PathOperation.difference,
          frame,
          Path()..addOval(
            Rect.fromCircle(center: centre(c, r), radius: cell * 0.4),
          ),
        );
      }
    }
    canvas.drawShadow(frame, Colors.black, 4, true);
    canvas.drawPath(frame, Paint()..color = connect4Blue);

    // Four in a row would be the end of it; a gold ring marks the last drop.
    if (u > 0.5 && u < 0.9) {
      final k = ((u - 0.5) / 0.1).clamp(0.0, 1.0);
      canvas.drawCircle(
        centre(3, 2),
        cell * (0.4 + 0.08 * k),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = cell * 0.08
          ..color = Colors.white.withValues(alpha: k),
      );
    }
  }

  @override
  bool shouldRepaint(Connect4Art old) => old.t != t;
}
