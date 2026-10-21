import 'package:flutter/material.dart';

import 'painter.dart';
import 'pieces.dart';

/// Artwork for Chess' lobby card: a few board squares with a knight and a
/// king, the knight hopping in. [t] loops 0..1.
class ChessArt extends CustomPainter {
  ChessArt(this.t) : super(repaint: t);

  final Animation<double> t;

  static const ink = Color(0xFFEDE4FF);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final cell = w * 0.8 / 4;
    final left = (w - cell * 4) / 2;
    final top = h - cell * 4 - w * 0.09;
    Rect sq(int r, int c) =>
        Rect.fromLTWH(left + c * cell, top + r * cell, cell, cell);

    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left, top, cell * 4, cell * 4),
        Radius.circular(cell * 0.35),
      ),
    );
    for (var r = 0; r < 4; r++) {
      for (var c = 0; c < 4; c++) {
        canvas.drawRect(
          sq(r, c),
          Paint()..color = (r + c).isOdd ? chessDark : chessLight,
        );
      }
    }
    canvas.restore();

    final u = t.value;
    paintChessPiece(canvas, 'k', sq(0, 1).deflate(cell * 0.02));
    paintChessPiece(canvas, 'P', sq(3, 3).deflate(cell * 0.02));
    // The white knight hops from (3,0) to (1,2) and the king glows red.
    final hop = Curves.easeInOut.transform(((u - 0.1) / 0.35).clamp(0.0, 1.0));
    final from = sq(3, 0).center, to = sq(1, 2).center;
    var c = Offset.lerp(from, to, hop)!;
    c = c.translate(0, -(1 - (2 * hop - 1) * (2 * hop - 1)) * cell * 0.5);
    final fade = u > 0.9 ? 1 - (u - 0.9) / 0.1 : 1.0;
    if (u > 0.5) {
      final k = ((u - 0.5) / 0.1).clamp(0.0, 1.0);
      final kc = sq(0, 1).center;
      canvas.drawCircle(
        kc,
        cell * (0.4 + 0.2 * k),
        Paint()
          ..shader = RadialGradient(
            colors: [
              Colors.red.withValues(alpha: 0.7 * k * fade),
              Colors.red.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: kc, radius: cell * 0.6)),
      );
    }
    paintChessPiece(canvas, 'k', sq(0, 1).deflate(cell * 0.02), alpha: 1);
    paintChessPiece(
      canvas,
      'N',
      Rect.fromCenter(center: c, width: cell * 0.96, height: cell * 0.96),
      alpha: fade,
    );
  }

  @override
  bool shouldRepaint(ChessArt old) => old.t != t;
}
