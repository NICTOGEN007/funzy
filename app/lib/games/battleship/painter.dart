import 'package:flutter/material.dart';
import 'package:funzy_games/funzy_games.dart';

import '../../ui/theme.dart';

const bsWater = Color(0xFF1B4F9C);
const bsWaterDeep = Color(0xFF163F7E);
const bsShip = Color(0xFFB9C6DE);
const bsShipEdge = Color(0xFF6C7FA6);
const bsHit = Color(0xFFFF4D5E);

const _n = BattleshipBoard.size;

/// Cell under [p] on a board of side [side], or null.
int? bsCellAt(Offset p, double side) {
  final cell = side / _n;
  final c = (p.dx / cell).floor(), r = (p.dy / cell).floor();
  if (r < 0 || r >= _n || c < 0 || c >= _n) return null;
  return r * _n + c;
}

Offset bsCellCenter(int cellIndex, double side) {
  final cell = side / _n;
  return Offset((cellIndex % _n + 0.5) * cell, (cellIndex ~/ _n + 0.5) * cell);
}

/// One 10x10 grid of water. Used for both your own fleet (ships visible, the
/// enemy's shots marked) and the enemy's waters (only your shots, plus any
/// ship you have sunk).
class BattleshipPainter extends CustomPainter {
  BattleshipPainter({
    this.ships = const [],
    this.sunk = const [],
    this.hits = const {},
    this.misses = const {},
    this.selected,
    this.preview = const [],
    this.previewValid = true,
    this.pulse = 0,
    this.lastShot,
  });

  /// Ships drawn as solid hulls (your own fleet, or everything at game end).
  final List<List<int>> ships;

  /// Ships already sunk, outlined in red.
  final List<List<int>> sunk;
  final Set<int> hits;
  final Set<int> misses;

  /// The target the player has lined up.
  final int? selected;

  /// Cells of a ship being placed, and whether the spot is legal.
  final List<int> preview;
  final bool previewValid;
  final double pulse;
  final int? lastShot;

  Rect _hull(List<int> cells, double cell) {
    final a = cells.first, b = cells.last;
    final r0 = a ~/ _n, c0 = a % _n, r1 = b ~/ _n, c1 = b % _n;
    return Rect.fromLTRB(
      c0 * cell,
      r0 * cell,
      (c1 + 1) * cell,
      (r1 + 1) * cell,
    ).deflate(cell * 0.1);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.width;
    final cell = side / _n;
    final frame = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(cell * 0.45),
    );
    canvas.clipRRect(frame);
    canvas.drawRRect(frame, Paint()..color = bsWater);
    for (var r = 0; r < _n; r++) {
      for (var c = 0; c < _n; c++) {
        if ((r + c).isOdd) {
          canvas.drawRect(
            Rect.fromLTWH(c * cell, r * cell, cell, cell),
            Paint()..color = bsWaterDeep.withValues(alpha: 0.55),
          );
        }
      }
    }

    for (final s in ships) {
      final rr = RRect.fromRectAndRadius(
        _hull(s, cell),
        Radius.circular(cell * 0.38),
      );
      canvas.drawRRect(rr, Paint()..color = bsShip);
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = cell * 0.08
          ..color = bsShipEdge,
      );
    }

    if (preview.isNotEmpty) {
      final color = previewValid ? FunzyColors.primary : bsHit;
      final rr = RRect.fromRectAndRadius(
        _hull(preview, cell),
        Radius.circular(cell * 0.38),
      );
      canvas.drawRRect(rr, Paint()..color = color.withValues(alpha: 0.55));
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = cell * 0.08
          ..color = color,
      );
    }

    for (final s in sunk) {
      final rr = RRect.fromRectAndRadius(
        _hull(s, cell),
        Radius.circular(cell * 0.38),
      );
      canvas.drawRRect(rr, Paint()..color = const Color(0xFF3A2346));
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = cell * 0.09
          ..color = bsHit,
      );
    }

    for (final m in misses) {
      canvas.drawCircle(
        bsCellCenter(m, side),
        cell * 0.13,
        Paint()..color = Colors.white.withValues(alpha: 0.85),
      );
    }
    for (final h in hits) {
      final c = bsCellCenter(h, side);
      canvas.drawCircle(c, cell * 0.28, Paint()..color = bsHit);
      canvas.drawCircle(
        c,
        cell * 0.28,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = cell * 0.06
          ..color = Colors.white.withValues(alpha: 0.9),
      );
      canvas.drawCircle(
        c.translate(-cell * 0.08, -cell * 0.09),
        cell * 0.07,
        Paint()..color = Colors.white70,
      );
    }
    if (lastShot != null) {
      canvas.drawCircle(
        bsCellCenter(lastShot!, side),
        cell * (0.4 + 0.1 * pulse),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = cell * 0.07
          ..color = FunzyColors.gold.withValues(alpha: 0.9 - 0.4 * pulse),
      );
    }
    if (selected != null) {
      final c = bsCellCenter(selected!, side);
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = cell * 0.09
        ..strokeCap = StrokeCap.round
        ..color = FunzyColors.primary;
      canvas.drawCircle(c, cell * (0.34 + 0.05 * pulse), p);
      for (final d in const [
        Offset(1, 0),
        Offset(-1, 0),
        Offset(0, 1),
        Offset(0, -1),
      ]) {
        canvas.drawLine(c + d * cell * 0.4, c + d * cell * 0.62, p);
      }
    }
  }

  @override
  bool shouldRepaint(BattleshipPainter old) => true;
}
