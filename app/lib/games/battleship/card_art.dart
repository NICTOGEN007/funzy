import 'package:flutter/material.dart';

import 'painter.dart';

/// Artwork for Battleship's lobby card: a patch of water, a ship, a crosshair
/// that settles on it and a hit marker. [t] loops 0..1.
class BattleshipArt extends CustomPainter {
  BattleshipArt(this.t) : super(repaint: t);

  final Animation<double> t;

  static const ink = Color(0xFF06403A);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final n = 6;
    final cell = w * 0.76 / n;
    final left = (w - cell * n) / 2;
    final top = h - cell * n - w * 0.09;
    Offset centre(int r, int c) =>
        Offset(left + (c + 0.5) * cell, top + (r + 0.5) * cell);

    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left, top, cell * n, cell * n),
        Radius.circular(cell * 0.45),
      ),
    );
    canvas.drawRect(
      Rect.fromLTWH(left, top, cell * n, cell * n),
      Paint()..color = bsWater,
    );
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        if ((r + c).isOdd) {
          canvas.drawRect(
            Rect.fromLTWH(left + c * cell, top + r * cell, cell, cell),
            Paint()..color = bsWaterDeep.withValues(alpha: 0.55),
          );
        }
      }
    }
    canvas.restore();

    // A three-cell ship across row 3.
    final hull = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        left + cell * 1.1,
        top + cell * 3.1,
        cell * 2.8,
        cell * 0.8,
      ),
      Radius.circular(cell * 0.38),
    );
    canvas.drawRRect(hull, Paint()..color = bsShip);
    canvas.drawRRect(
      hull,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = cell * 0.08
        ..color = bsShipEdge,
    );

    final u = t.value;
    final fade = u > 0.9 ? 1 - (u - 0.9) / 0.1 : 1.0;
    // An early miss.
    if (u > 0.15) {
      canvas.drawCircle(
        centre(1, 4),
        cell * 0.13,
        Paint()..color = Colors.white.withValues(alpha: 0.85 * fade),
      );
    }
    // The crosshair drifts onto (3, 2), then the hit blooms.
    final k = Curves.easeInOut.transform(((u - 0.2) / 0.3).clamp(0.0, 1.0));
    final at = Offset.lerp(centre(1, 4), centre(3, 2), k)!;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = cell * 0.09
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: fade);
    if (u < 0.78) {
      canvas.drawCircle(at, cell * 0.34, ring);
      for (final d in const [
        Offset(1, 0),
        Offset(-1, 0),
        Offset(0, 1),
        Offset(0, -1),
      ]) {
        canvas.drawLine(at + d * cell * 0.4, at + d * cell * 0.62, ring);
      }
    }
    if (u > 0.52) {
      final b = ((u - 0.52) / 0.12).clamp(0.0, 1.0);
      final c = centre(3, 2);
      canvas.drawCircle(
        c,
        cell * (0.18 + 0.2 * Curves.easeOutBack.transform(b)),
        Paint()..color = bsHit.withValues(alpha: fade),
      );
      canvas.drawCircle(
        c,
        cell * (0.2 + 0.5 * b),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = cell * 0.06
          ..color = Colors.white.withValues(alpha: (1 - b) * fade),
      );
      canvas.drawCircle(
        c.translate(-cell * 0.07, -cell * 0.08),
        cell * 0.06,
        Paint()..color = Colors.white70,
      );
    }
  }

  @override
  bool shouldRepaint(BattleshipArt old) => old.t != t;
}
