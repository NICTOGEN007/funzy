import 'package:flutter/material.dart';

import '../../ui/theme.dart';
import 'pieces.dart';

const chessLight = Color(0xFFEADFFF);
const chessDark = Color(0xFF8062D6);

/// Pixel centre of square [sq]; [flipped] turns the board for black.
Offset chessSquareCenter(int sq, double side, bool flipped) {
  final cell = side / 8;
  var r = sq ~/ 8, c = sq % 8;
  if (flipped) {
    r = 7 - r;
    c = 7 - c;
  }
  return Offset((c + 0.5) * cell, (r + 0.5) * cell);
}

int? chessSquareAt(Offset p, double side, bool flipped) {
  final cell = side / 8;
  var c = (p.dx / cell).floor(), r = (p.dy / cell).floor();
  if (r < 0 || r > 7 || c < 0 || c > 7) return null;
  if (flipped) {
    r = 7 - r;
    c = 7 - c;
  }
  return r * 8 + c;
}

class ChessPainter extends CustomPainter {
  ChessPainter({
    required this.board,
    required this.flipped,
    required this.selected,
    required this.targets,
    required this.last,
    required this.checkSquare,
    required this.t,
    required this.previous,
  });

  final List<String> board;
  final List<String>? previous;
  final bool flipped;
  final int? selected;
  final Set<int> targets;
  final Map? last;

  /// The king's square when it is in check.
  final int? checkSquare;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.width;
    final cell = side / 8;
    canvas.clipRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(cell * 0.4)),
    );
    Rect rect(int sq) => Rect.fromCenter(
      center: chessSquareCenter(sq, side, flipped),
      width: cell,
      height: cell,
    );

    for (var sq = 0; sq < 64; sq++) {
      final r = sq ~/ 8, c = sq % 8;
      canvas.drawRect(
        rect(sq),
        Paint()..color = (r + c).isOdd ? chessDark : chessLight,
      );
    }
    for (final sq in [last?['from'] as int?, last?['to'] as int?]) {
      if (sq != null) {
        canvas.drawRect(
          rect(sq),
          Paint()..color = FunzyColors.gold.withValues(alpha: 0.4),
        );
      }
    }
    if (selected != null) {
      canvas.drawRect(
        rect(selected!),
        Paint()..color = FunzyColors.primary.withValues(alpha: 0.6),
      );
    }
    if (checkSquare != null) {
      canvas.drawCircle(
        chessSquareCenter(checkSquare!, side, flipped),
        cell * 0.55,
        Paint()
          ..shader =
              RadialGradient(
                colors: [
                  Colors.red.withValues(alpha: 0.85),
                  Colors.red.withValues(alpha: 0),
                ],
              ).createShader(
                Rect.fromCircle(
                  center: chessSquareCenter(checkSquare!, side, flipped),
                  radius: cell * 0.55,
                ),
              ),
      );
    }

    // Coordinates in the corners of the edge squares.
    final labelStyle = funzyDisplay(size: cell * 0.2);
    for (var i = 0; i < 8; i++) {
      final fileSq = flipped ? (0 * 8 + (7 - i)) : (7 * 8 + i); // bottom edge
      final rankSq = flipped ? (i * 8 + 7) : (i * 8); // left edge
      _label(
        canvas,
        String.fromCharCode(97 + fileSq % 8),
        rect(fileSq).bottomRight.translate(-cell * 0.06, -cell * 0.04),
        labelStyle,
        fileSq,
        alignRight: true,
      );
      _label(
        canvas,
        '${8 - rankSq ~/ 8}',
        rect(rankSq).topLeft.translate(cell * 0.06, cell * 0.03),
        labelStyle,
        rankSq,
      );
    }

    final lastFrom = last?['from'] as int?;
    final lastTo = last?['to'] as int?;
    // A piece taken on the last move shrinks away.
    if (last?['capture'] == true &&
        lastTo != null &&
        previous != null &&
        t < 1) {
      final taken = previous![lastTo];
      if (taken.isNotEmpty) {
        final r = rect(lastTo);
        paintChessPiece(
          canvas,
          taken,
          Rect.fromCenter(
            center: r.center,
            width: cell * 0.9 * (1 - t),
            height: cell * 0.9 * (1 - t),
          ),
          alpha: 1 - t,
        );
      }
    }
    for (var sq = 0; sq < 64; sq++) {
      final p = board[sq];
      if (p.isEmpty) continue;
      var c = chessSquareCenter(sq, side, flipped);
      if (sq == lastTo && lastFrom != null && t < 1) {
        c = Offset.lerp(
          chessSquareCenter(lastFrom, side, flipped),
          c,
          Curves.easeInOut.transform(t),
        )!;
      }
      final box = Rect.fromCenter(
        center: c,
        width: cell * 0.96,
        height: cell * 0.96,
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: c.translate(0, cell * 0.33),
          width: cell * 0.55,
          height: cell * 0.14,
        ),
        Paint()..color = Colors.black.withValues(alpha: 0.18),
      );
      paintChessPiece(canvas, p, box);
    }

    for (final sq in targets) {
      final c = chessSquareCenter(sq, side, flipped);
      if (board[sq].isNotEmpty ||
          (selected != null &&
              board[selected!].toUpperCase() == 'P' &&
              sq % 8 != selected! % 8)) {
        canvas.drawCircle(
          c,
          cell * 0.46,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = cell * 0.09
            ..color = FunzyColors.primary.withValues(alpha: 0.95),
        );
      } else {
        canvas.drawCircle(
          c,
          cell * 0.14,
          Paint()..color = FunzyColors.primary.withValues(alpha: 0.95),
        );
      }
    }
  }

  void _label(
    Canvas canvas,
    String s,
    Offset at,
    TextStyle style,
    int sq, {
    bool alignRight = false,
  }) {
    final dark = ((sq ~/ 8) + (sq % 8)).isOdd;
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: style.copyWith(
          color: (dark ? chessLight : chessDark).withValues(alpha: 0.9),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, alignRight ? at.translate(-tp.width, -tp.height) : at);
  }

  @override
  bool shouldRepaint(ChessPainter old) => true;
}
