import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:funzy_games/funzy_games.dart';

import '../../ui/theme.dart';

const checkersLight = Color(0xFFEFE7FF);
const checkersDark = Color(0xFF6B47C9);
const checkersFirst = FunzyColors.markX;
const checkersSecond = FunzyColors.markO;

/// Pixel centre of square [sq] on a board of side [side]. When [flipped] the
/// board is turned half way round so the second player sits at the bottom.
Offset checkersSquareCenter(int sq, double side, bool flipped) {
  final cell = side / 8;
  var r = sq ~/ 8, c = sq % 8;
  if (flipped) {
    r = 7 - r;
    c = 7 - c;
  }
  return Offset((c + 0.5) * cell, (r + 0.5) * cell);
}

/// The square under [p], or null outside the board.
int? checkersSquareAt(Offset p, double side, bool flipped) {
  final cell = side / 8;
  var c = (p.dx / cell).floor(), r = (p.dy / cell).floor();
  if (r < 0 || r > 7 || c < 0 || c > 7) return null;
  if (flipped) {
    r = 7 - r;
    c = 7 - c;
  }
  return r * 8 + c;
}

class CheckersPainter extends CustomPainter {
  CheckersPainter({
    required this.board,
    required this.previous,
    required this.flipped,
    required this.selected,
    required this.movable,
    required this.targets,
    required this.last,
    required this.t,
  });

  final List<int> board;

  /// The board before the last move, so a captured piece can fade out.
  final List<int>? previous;
  final bool flipped;
  final int? selected;
  final Set<int> movable;
  final Set<int> targets;
  final Map? last;

  /// 0..1 progress of the last move's animation.
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.width;
    final cell = side / 8;
    final clip = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(cell * 0.45),
    );
    canvas.clipRRect(clip);

    for (var sq = 0; sq < 64; sq++) {
      final r = sq ~/ 8, c = sq % 8;
      final centre = checkersSquareCenter(sq, side, flipped);
      canvas.drawRect(
        Rect.fromCenter(center: centre, width: cell, height: cell),
        Paint()..color = (r + c).isOdd ? checkersDark : checkersLight,
      );
    }

    final lastFrom = last?['from'] as int?;
    final lastTo = last?['to'] as int?;
    for (final sq in [lastFrom, lastTo]) {
      if (sq == null) continue;
      canvas.drawRect(
        Rect.fromCenter(
          center: checkersSquareCenter(sq, side, flipped),
          width: cell,
          height: cell,
        ),
        Paint()..color = FunzyColors.gold.withValues(alpha: 0.3),
      );
    }
    if (selected != null) {
      canvas.drawRect(
        Rect.fromCenter(
          center: checkersSquareCenter(selected!, side, flipped),
          width: cell,
          height: cell,
        ),
        Paint()..color = FunzyColors.primary.withValues(alpha: 0.55),
      );
    }

    // A piece that was just captured fades out where it stood.
    final captured = last?['captured'] as int?;
    if (captured != null && previous != null && t < 1) {
      _piece(
        canvas,
        checkersSquareCenter(captured, side, flipped),
        cell,
        previous![captured],
        scale: 1 - t,
        alpha: 1 - t,
      );
    }

    for (var sq = 0; sq < 64; sq++) {
      final p = board[sq];
      if (p == 0) continue;
      var centre = checkersSquareCenter(sq, side, flipped);
      var lift = 0.0;
      if (sq == lastTo && lastFrom != null && t < 1) {
        final from = checkersSquareCenter(lastFrom, side, flipped);
        final k = Curves.easeInOut.transform(t);
        centre = Offset.lerp(from, centre, k)!;
        lift = math.sin(k * math.pi) * cell * 0.12;
      }
      _piece(
        canvas,
        centre.translate(0, -lift),
        cell,
        p,
        ring: movable.contains(sq),
        shadowLift: lift,
      );
    }

    for (final sq in targets) {
      final c = checkersSquareCenter(sq, side, flipped);
      canvas.drawCircle(
        c,
        cell * 0.17,
        Paint()..color = FunzyColors.primary.withValues(alpha: 0.9),
      );
    }
  }

  void _piece(
    Canvas canvas,
    Offset c,
    double cell,
    int p, {
    bool ring = false,
    double scale = 1,
    double alpha = 1,
    double shadowLift = 0,
  }) {
    final r = cell * 0.385 * scale;
    final color = Checker.isFirst(p) ? checkersFirst : checkersSecond;
    canvas.drawOval(
      Rect.fromCenter(
        center: c.translate(0, r * 0.85 + shadowLift),
        width: r * 1.9,
        height: r * 0.6,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.25 * alpha),
    );
    if (ring) {
      canvas.drawCircle(
        c,
        r * 1.14,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.14
          ..color = Colors.white.withValues(alpha: 0.85),
      );
    }
    // Stacked-disc look: a darker lower disc, the face, then an inner ring.
    canvas.drawCircle(
      c.translate(0, r * 0.16),
      r,
      Paint()
        ..color = Color.lerp(
          color,
          Colors.black,
          0.35,
        )!.withValues(alpha: alpha),
    );
    canvas.drawCircle(c, r, Paint()..color = color.withValues(alpha: alpha));
    canvas.drawCircle(
      c,
      r * 0.68,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.12
        ..color = Colors.white.withValues(alpha: 0.35 * alpha),
    );
    if (Checker.isKing(p)) _crown(canvas, c, r, alpha);
  }

  void _crown(Canvas canvas, Offset c, double r, double alpha) {
    final w = r * 0.9, h = r * 0.62;
    final path = Path()
      ..moveTo(c.dx - w / 2, c.dy + h / 2)
      ..lineTo(c.dx - w / 2, c.dy - h / 4)
      ..lineTo(c.dx - w / 4, c.dy + h / 12)
      ..lineTo(c.dx, c.dy - h / 2)
      ..lineTo(c.dx + w / 4, c.dy + h / 12)
      ..lineTo(c.dx + w / 2, c.dy - h / 4)
      ..lineTo(c.dx + w / 2, c.dy + h / 2)
      ..close();
    canvas.drawPath(
      path,
      Paint()..color = FunzyColors.gold.withValues(alpha: alpha),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = r * 0.07
        ..color = const Color(0xFF3B2D4F).withValues(alpha: 0.6 * alpha),
    );
  }

  @override
  bool shouldRepaint(CheckersPainter old) => true;
}
