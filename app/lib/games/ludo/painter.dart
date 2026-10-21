import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:funzy_games/funzy_games.dart';

const ludoSeatColors = <Color>[
  Color(0xFFFF4D5E), // red
  Color(0xFF2ED47A), // green
  Color(0xFFFFC72C), // yellow
  Color(0xFF3D8BFF), // blue
];

Color ludoColor(int seat) => ludoSeatColors[seat % ludoSeatColors.length];

const _boardBg = Color(0xFFF7F2E8);
const _ink = Color(0xFF2B1850);

/// Pixel centre of a token drawn at progress [rel] (which may be fractional
/// while it hops from one square to the next).
Offset ludoTokenPosition(int seat, int token, double rel, double cell) {
  final base = rel.floorToDouble();
  // Ease each step so a token settles on a square before leaving the next.
  final frac = Curves.easeInOut.transform(rel - base);
  final (ax, ay) = LudoBoard.cellOf(seat, token, base.toInt());
  var x = ax, y = ay;
  if (frac > 0) {
    final (bx, by) = LudoBoard.cellOf(seat, token, base.toInt() + 1);
    x = ax + (bx - ax) * frac;
    y = ay + (by - ay) * frac;
  }
  return Offset((x + 0.5) * cell, (y + 0.5) * cell);
}

class LudoPainter extends CustomPainter {
  LudoPainter({
    required this.seats,
    required this.tokens,
    required this.movable,
    required this.pulse,
    required this.turnSeat,
  });

  /// Seats taking part (the others are drawn faded and empty).
  final List<int> seats;

  /// Progress of each token, by seat; fractional values mean mid-hop.
  final Map<int, List<double>> tokens;

  /// `(seat, token)` pairs the local player may tap right now.
  final Set<(int, int)> movable;

  /// 0..1 looping, drives the rings round tappable tokens.
  final double pulse;

  final int? turnSeat;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / 15;
    Rect cellRect(int x, int y, [double pad = 0]) => Rect.fromLTWH(
      x * cell + pad,
      y * cell + pad,
      cell - 2 * pad,
      cell - 2 * pad,
    );

    final outline = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(cell * 0.9),
    );
    canvas.clipRRect(outline); // yards are square-ish; keep the corners round
    canvas.drawRRect(outline, Paint()..color = _boardBg);

    // Yards.
    for (var s = 0; s < 4; s++) {
      final active = seats.contains(s);
      final color = ludoColor(s).withValues(alpha: active ? 1 : 0.25);
      final ox = (s == 1 || s == 2) ? 9 : 0, oy = (s >= 2) ? 9 : 0;
      final yard = RRect.fromRectAndRadius(
        Rect.fromLTWH(ox * cell, oy * cell, 6 * cell, 6 * cell),
        Radius.circular(cell * (ox == 0 && oy == 0 ? 0.9 : 0.5)),
      );
      canvas.drawRRect(yard, Paint()..color = color);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH((ox + 1) * cell, (oy + 1) * cell, 4 * cell, 4 * cell),
          Radius.circular(cell * 0.8),
        ),
        Paint()..color = Colors.white.withValues(alpha: 0.9),
      );
      for (final (x, y) in LudoBoard.yards[s]) {
        canvas.drawCircle(
          Offset((x + 0.5) * cell, (y + 0.5) * cell),
          cell * 0.42,
          Paint()..color = color.withValues(alpha: active ? 0.35 : 0.2),
        );
      }
    }

    // Ring.
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = cell * 0.04
      ..color = _ink.withValues(alpha: 0.18);
    for (var i = 0; i < LudoBoard.ringLength; i++) {
      final (x, y) = LudoBoard.ring[i];
      final entrySeat = i % LudoBoard.seatSpacing == 0
          ? i ~/ LudoBoard.seatSpacing
          : null;
      final rr = RRect.fromRectAndRadius(
        cellRect(x, y, cell * 0.04),
        Radius.circular(cell * 0.2),
      );
      canvas.drawRRect(
        rr,
        Paint()
          ..color = entrySeat == null
              ? Colors.white
              : ludoColor(entrySeat)
                    .withValues(alpha: seats.contains(entrySeat) ? 0.95 : 0.35),
      );
      canvas.drawRRect(rr, edge);
      if (i % LudoBoard.seatSpacing == 8) {
        _star(
          canvas,
          Offset((x + 0.5) * cell, (y + 0.5) * cell),
          cell * 0.3,
          _ink.withValues(alpha: 0.35),
        );
      }
    }

    // Home columns.
    for (var s = 0; s < 4; s++) {
      final color = ludoColor(s)
          .withValues(alpha: seats.contains(s) ? 0.9 : 0.3);
      for (final (x, y) in LudoBoard.homeColumns[s]) {
        final rr = RRect.fromRectAndRadius(
          cellRect(x, y, cell * 0.04),
          Radius.circular(cell * 0.2),
        );
        canvas.drawRRect(rr, Paint()..color = color);
        canvas.drawRRect(rr, edge);
      }
    }

    // Centre: four triangles meeting in the middle.
    final c0 = Offset(6 * cell, 6 * cell), c1 = Offset(9 * cell, 6 * cell);
    final c2 = Offset(9 * cell, 9 * cell), c3 = Offset(6 * cell, 9 * cell);
    final mid = Offset(7.5 * cell, 7.5 * cell);
    final corners = [
      [c0, c3], // seat 0 (left)
      [c0, c1], // seat 1 (top)
      [c1, c2], // seat 2 (right)
      [c3, c2], // seat 3 (bottom)
    ];
    for (var s = 0; s < 4; s++) {
      canvas.drawPath(
        Path()
          ..moveTo(mid.dx, mid.dy)
          ..lineTo(corners[s][0].dx, corners[s][0].dy)
          ..lineTo(corners[s][1].dx, corners[s][1].dy)
          ..close(),
        Paint()
          ..color = ludoColor(s).withValues(alpha: seats.contains(s) ? 1 : 0.3),
      );
    }

    // Tokens, grouped so stacked ones fan out instead of hiding each other.
    final placed = <(int, int, Offset, double)>[]; // seat, token, pos, rel
    for (final s in seats) {
      final rels = tokens[s];
      if (rels == null) continue;
      for (var t = 0; t < rels.length; t++) {
        placed.add((s, t, ludoTokenPosition(s, t, rels[t], cell), rels[t]));
      }
    }
    final stackSize = <String, int>{};
    String keyOf(Offset o) =>
        '${(o.dx / cell * 4).round()}:${(o.dy / cell * 4).round()}';
    for (final p in placed) {
      stackSize.update(keyOf(p.$3), (n) => n + 1, ifAbsent: () => 1);
    }
    final seen = <String, int>{};
    // Draw the moving or tappable tokens last so they stay on top.
    placed.sort((a, b) {
      int weight((int, int, Offset, double) p) =>
          (movable.contains((p.$1, p.$2)) ? 2 : 0) +
          (p.$4 != p.$4.roundToDouble() ? 1 : 0);
      return weight(a).compareTo(weight(b));
    });
    for (final (s, t, pos, rel) in placed) {
      final key = keyOf(pos);
      final n = stackSize[key]!;
      final k = seen.update(key, (v) => v + 1, ifAbsent: () => 0);
      var at = pos;
      final atHome = rel >= LudoBoard.home;
      if (n > 1) {
        final a = 2 * math.pi * k / n + 0.6;
        at =
            pos +
            Offset(math.cos(a), math.sin(a)) * cell * (atHome ? 0.3 : 0.17);
      }
      final frac = rel - rel.floorToDouble();
      final hop = frac == 0 ? 0.0 : math.sin(frac * math.pi) * cell * 0.3;
      _token(
        canvas,
        at.translate(0, -hop),
        cell *
            (atHome
                ? 0.24
                : n > 1
                ? 0.3
                : 0.36),
        ludoColor(s),
        shadowLift: hop,
        movable: movable.contains((s, t)),
        isTurn: s == turnSeat,
      );
    }
  }

  void _token(
    Canvas canvas,
    Offset c,
    double r,
    Color color, {
    required double shadowLift,
    required bool movable,
    required bool isTurn,
  }) {
    // Shadow stays on the board while the token hops above it.
    canvas.drawOval(
      Rect.fromCenter(
        center: c.translate(0, shadowLift + r * 0.7),
        width: r * 1.7,
        height: r * 0.6,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.2),
    );
    if (movable) {
      final k = 0.5 - 0.5 * math.cos(pulse * 2 * math.pi);
      canvas.drawCircle(
        c,
        r * (1.25 + 0.35 * k),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.28
          ..color = _ink.withValues(alpha: 0.9 - 0.5 * k),
      );
    }
    canvas.drawCircle(c, r * 1.08, Paint()..color = Colors.white);
    canvas.drawCircle(c, r, Paint()..color = color);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.14
        ..color = Colors.black.withValues(alpha: 0.2),
    );
    canvas.drawCircle(
      c.translate(-r * 0.3, -r * 0.34),
      r * 0.26,
      Paint()..color = Colors.white.withValues(alpha: 0.55),
    );
  }

  void _star(Canvas canvas, Offset c, double r, Color color) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final a = -math.pi / 2 + i * math.pi / 5;
      final rad = i.isEven ? r : r * 0.45;
      final p = c + Offset(math.cos(a), math.sin(a)) * rad;
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path..close(), Paint()..color = color);
  }

  @override
  bool shouldRepaint(LudoPainter old) => true;
}
