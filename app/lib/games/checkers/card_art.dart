import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../ui/theme.dart';
import 'painter.dart';

/// Artwork for Checkers' lobby card: a corner of the board where one piece
/// hops over another and is crowned. [t] loops 0..1.
class CheckersArt extends CustomPainter {
  CheckersArt(this.t) : super(repaint: t);

  final Animation<double> t;

  static const ink = Color(0xFF3B2A9E);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final cell = w * 0.8 / 5;
    final left = (w - cell * 5) / 2;
    final top = h - cell * 5 - w * 0.09;
    Offset centre(int r, int c) =>
        Offset(left + (c + 0.5) * cell, top + (r + 0.5) * cell);

    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left, top, cell * 5, cell * 5),
        Radius.circular(cell * 0.4),
      ),
    );
    for (var r = 0; r < 5; r++) {
      for (var c = 0; c < 5; c++) {
        canvas.drawRect(
          Rect.fromCenter(center: centre(r, c), width: cell, height: cell),
          Paint()..color = (r + c).isOdd ? checkersDark : checkersLight,
        );
      }
    }
    canvas.restore();

    void disc(Offset c, Color color, {double scale = 1, bool king = false}) {
      final r = cell * 0.36 * scale;
      if (r <= 0) return;
      canvas.drawCircle(
        c.translate(0, r * 0.18),
        r,
        Paint()..color = Color.lerp(color, Colors.black, 0.35)!,
      );
      canvas.drawCircle(c, r, Paint()..color = color);
      canvas.drawCircle(
        c,
        r * 0.66,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.12
          ..color = Colors.white.withValues(alpha: 0.35),
      );
      if (king) {
        canvas.drawCircle(c, r * 0.3, Paint()..color = FunzyColors.gold);
      }
    }

    // Still pieces.
    disc(centre(4, 0), checkersFirst);
    disc(centre(4, 4), checkersFirst);
    disc(centre(0, 1), checkersSecond);
    disc(centre(0, 3), checkersSecond);
    disc(centre(2, 3), checkersSecond);

    // The pink piece hops (4,2)... start (3,0)->(1,2) over (2,1), then crowns.
    final u = t.value;
    final hop = Curves.easeInOut.transform(((u - 0.12) / 0.35).clamp(0.0, 1.0));
    final from = centre(3, 0), to = centre(1, 2);
    var c = Offset.lerp(from, to, hop)!;
    c = c.translate(0, -math.sin(hop * math.pi) * cell * 0.5);
    final crowned = u > 0.55;
    final fade = u > 0.9 ? 1 - (u - 0.9) / 0.1 : 1.0;
    // The victim shrinks away as the hopper passes over it.
    final victim = u < 0.3 ? 1.0 : (1 - ((u - 0.3) / 0.12).clamp(0.0, 1.0));
    if (victim > 0) disc(centre(2, 1), checkersSecond, scale: victim);
    canvas.saveLayer(
      null,
      Paint()..color = Colors.white.withValues(alpha: fade),
    );
    disc(c, checkersFirst, king: crowned);
    canvas.restore();
  }

  @override
  bool shouldRepaint(CheckersArt old) => old.t != t;
}
