import 'package:flutter/material.dart';

import '../../ui/theme.dart';

/// Artwork for Dots & Boxes' lobby card: a grid of dots whose lines draw
/// themselves and fill boxes in. [t] loops 0..1.
class DotsBoxesArt extends CustomPainter {
  DotsBoxesArt(this.t) : super(repaint: t);

  final Animation<double> t;

  static const _n = 3; // boxes per side
  static const ink = Color(0xFF7A1E5C);
  static const _blue = Color(0xFF1E90E6);

  // Lines in the order they appear: (isHorizontal, row, col, colour, start).
  static const _lines = <(bool, int, int, bool)>[
    (true, 0, 0, true),
    (false, 0, 0, false),
    (true, 1, 0, true),
    (false, 0, 1, false),
    (true, 0, 1, true),
    (false, 1, 1, false),
    (true, 1, 1, true),
    (false, 1, 2, false),
    (true, 2, 1, true),
    (true, 2, 2, false),
    (false, 1, 3, true),
    (true, 1, 2, false),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final step = w * 0.66 / _n;
    final left = (w - step * _n) / 2;
    final top = h - step * _n - w * 0.1;
    Offset dot(int r, int c) => Offset(left + c * step, top + r * step);

    final u = t.value;
    final fade = u > 0.9 ? 1 - (u - 0.9) / 0.1 : 1.0;

    // Two boxes get claimed once their sides are in.
    for (final (r, c, colour, at) in const [
      (0, 0, FunzyColors.markX, 0.34),
      (0, 1, _blue, 0.5),
    ]) {
      final k = Curves.easeOutBack.transform(((u - at) / 0.12).clamp(0.0, 1.0));
      if (k == 0) continue;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset.lerp(dot(r, c), dot(r + 1, c + 1), 0.5)!,
            width: step * 0.82 * k,
            height: step * 0.82 * k,
          ),
          Radius.circular(step * 0.2),
        ),
        Paint()..color = colour.withValues(alpha: 0.55 * fade),
      );
    }

    for (final (i, (horizontal, r, c, first)) in _lines.indexed) {
      final k = Curves.easeOut.transform(
        ((u - 0.04 - i * 0.034) / 0.05).clamp(0.0, 1.0),
      );
      if (k == 0) continue;
      final a = dot(r, c);
      final b = horizontal ? dot(r, c + 1) : dot(r + 1, c);
      canvas.drawLine(
        a,
        Offset.lerp(a, b, k)!,
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = step * 0.15
          ..color = (first ? FunzyColors.markX : _blue).withValues(alpha: fade),
      );
    }

    for (var r = 0; r <= _n; r++) {
      for (var c = 0; c <= _n; c++) {
        canvas.drawCircle(dot(r, c), step * 0.12, Paint()..color = ink);
      }
    }
  }

  @override
  bool shouldRepaint(DotsBoxesArt old) => old.t != t;
}
