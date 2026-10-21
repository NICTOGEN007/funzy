import 'package:flutter/material.dart';

const chessWhiteFill = Color(0xFFFFF6E2);
const chessBlackFill = Color(0xFF2A1B52);
const _outlineOnWhite = Color(0xFF2A1B52);
const _outlineOnBlack = Color(0xFFEDE4FF);

/// Draws chess piece [piece] (`P N B R Q K`, lowercase for black) into
/// [rect]. Shapes are drawn in a unit square so every piece shares a base
/// and reads at small sizes.
void paintChessPiece(
  Canvas canvas,
  String piece,
  Rect rect, {
  double alpha = 1,
}) {
  final white = piece == piece.toUpperCase();
  final fill = (white ? chessWhiteFill : chessBlackFill).withValues(
    alpha: alpha,
  );
  final line = (white ? _outlineOnWhite : _outlineOnBlack).withValues(
    alpha: alpha,
  );
  final fillPaint = Paint()..color = fill;
  final linePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = rect.width * 0.045
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round
    ..color = line;

  canvas.save();
  canvas.translate(rect.left, rect.top);
  canvas.scale(rect.width, rect.height);
  // Strokes are measured in unit space after the scale.
  linePaint.strokeWidth = 0.045;

  void shape(Path p) {
    canvas.drawPath(p, fillPaint);
    canvas.drawPath(p, linePaint);
  }

  Path poly(List<(double, double)> pts) {
    final p = Path()..moveTo(pts.first.$1, pts.first.$2);
    for (final (x, y) in pts.skip(1)) {
      p.lineTo(x, y);
    }
    return p..close();
  }

  Path rr(double l, double t, double r, double b, double rad) =>
      Path()..addRRect(RRect.fromLTRBR(l, t, r, b, Radius.circular(rad)));

  void base() => shape(rr(0.22, 0.76, 0.78, 0.88, 0.04));

  switch (piece.toUpperCase()) {
    case 'P':
      shape(poly([(0.36, 0.76), (0.42, 0.5), (0.58, 0.5), (0.64, 0.76)]));
      shape(
        Path()..addOval(
          Rect.fromCircle(center: const Offset(0.5, 0.35), radius: 0.14),
        ),
      );
      base();
    case 'R':
      shape(poly([(0.3, 0.76), (0.34, 0.34), (0.66, 0.34), (0.7, 0.76)]));
      shape(
        poly([
          (0.28, 0.34), (0.28, 0.16), (0.38, 0.16), (0.38, 0.24), (0.45, 0.24),
          (0.45, 0.16), (0.55, 0.16), (0.55, 0.24), (0.62, 0.24), (0.62, 0.16),
          (0.72, 0.16), (0.72, 0.34), //
        ]),
      );
      base();
    case 'N':
      shape(
        Path()
          ..moveTo(0.28, 0.76)
          ..cubicTo(0.3, 0.55, 0.42, 0.5, 0.4, 0.42)
          ..cubicTo(0.3, 0.46, 0.24, 0.5, 0.2, 0.46)
          ..cubicTo(0.2, 0.38, 0.32, 0.26, 0.42, 0.2)
          ..lineTo(0.44, 0.1)
          ..lineTo(0.52, 0.16)
          ..cubicTo(0.7, 0.2, 0.8, 0.45, 0.74, 0.76)
          ..close(),
      );
      canvas.drawCircle(const Offset(0.44, 0.3), 0.03, Paint()..color = line);
      base();
    case 'B':
      shape(poly([(0.34, 0.76), (0.42, 0.46), (0.58, 0.46), (0.66, 0.76)]));
      shape(
        Path()..addOval(
          Rect.fromCenter(
            center: const Offset(0.5, 0.36),
            width: 0.3,
            height: 0.4,
          ),
        ),
      );
      canvas.drawLine(
        const Offset(0.5, 0.3),
        const Offset(0.56, 0.4),
        linePaint,
      );
      shape(
        Path()..addOval(
          Rect.fromCircle(center: const Offset(0.5, 0.13), radius: 0.055),
        ),
      );
      base();
    case 'Q':
      shape(
        poly([
          (0.3, 0.76),
          (0.24, 0.3),
          (0.38, 0.5),
          (0.5, 0.2),
          (0.62, 0.5),
          (0.76, 0.3),
          (0.7, 0.76),
        ]),
      );
      for (final x in const [0.24, 0.38, 0.5, 0.62, 0.76]) {
        final y = x == 0.5 ? 0.16 : (x == 0.38 || x == 0.62 ? 0.46 : 0.26);
        shape(
          Path()..addOval(Rect.fromCircle(center: Offset(x, y), radius: 0.05)),
        );
      }
      base();
    case 'K':
      shape(poly([(0.3, 0.76), (0.34, 0.4), (0.66, 0.4), (0.7, 0.76)]));
      shape(rr(0.32, 0.34, 0.68, 0.46, 0.04));
      // The cross.
      shape(rr(0.46, 0.08, 0.54, 0.34, 0.02));
      shape(rr(0.4, 0.14, 0.6, 0.22, 0.02));
      base();
  }
  canvas.restore();
}

/// A small piece for captured trays and the promotion chooser.
class ChessPieceIcon extends StatelessWidget {
  const ChessPieceIcon(this.piece, {super.key, this.size = 28});

  final String piece;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _IconPainter(piece)),
  );
}

class _IconPainter extends CustomPainter {
  _IconPainter(this.piece);

  final String piece;

  @override
  void paint(Canvas canvas, Size size) =>
      paintChessPiece(canvas, piece, Offset.zero & size);

  @override
  bool shouldRepaint(_IconPainter old) => old.piece != piece;
}

/// Sort order and value for captured trays.
int chessPieceValue(String p) => switch (p.toUpperCase()) {
  'P' => 1,
  'N' || 'B' => 3,
  'R' => 5,
  'Q' => 9,
  _ => 0,
};
