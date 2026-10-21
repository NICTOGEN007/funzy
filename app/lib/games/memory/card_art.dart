import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'view.dart';

/// Artwork for Memory Match's lobby card: four cards, two of which flip over
/// to show a matching pair. [t] loops 0..1.
class MemoryArt extends CustomPainter {
  MemoryArt(this.t) : super(repaint: t);

  final Animation<double> t;

  static const ink = Color(0xFF0F6B4A);
  static const _back = Color(0xFF7C4DFF);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final cw = w * 0.24, ch = cw * 1.28;
    final u = t.value;
    final low = h - w * 0.1 - ch / 2; // bottom row's centre
    final high = low - ch * 1.18;

    // Each card: centre, tilt, which face, when it flips (0..1 of the loop).
    final cards = <(Offset, double, int, double?)>[
      (Offset(w * 0.34, high), -0.12, 0, 0.18),
      (Offset(w * 0.66, high), 0.1, 0, 0.3),
      (Offset(w * 0.34, low), 0.08, 5, null),
      (Offset(w * 0.66, low), -0.1, 6, null),
    ];
    for (final (c, tilt, face, at) in cards) {
      // Flip up at `at`, back down at 0.82.
      var flip = 0.0;
      if (at != null) {
        flip = ((u - at) / 0.1).clamp(0.0, 1.0);
        if (u > 0.82) flip = 1 - ((u - 0.82) / 0.1).clamp(0.0, 1.0);
      }
      final matched = at != null && u > 0.42 && u < 0.82;
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(tilt);
      final squash = (math.cos(flip * math.pi)).abs();
      canvas.scale(squash.clamp(0.02, 1.0), 1);
      final rr = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: cw, height: ch),
        Radius.circular(cw * 0.22),
      );
      canvas.drawRRect(
        rr.shift(Offset(0, ch * 0.04)),
        Paint()..color = Colors.black.withValues(alpha: 0.18),
      );
      if (flip < 0.5) {
        canvas.drawRRect(rr, Paint()..color = _back);
        _text(canvas, '?', cw * 0.6, Colors.white54);
      } else {
        canvas.drawRRect(rr, Paint()..color = Colors.white);
        if (matched) {
          canvas.drawRRect(
            rr,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = cw * 0.08
              ..color = const Color(0xFF2ED47A),
          );
        }
        final (icon, color) = memoryFaces[face];
        _icon(canvas, icon, cw * 0.62, color);
      }
      canvas.restore();
    }
  }

  void _text(Canvas canvas, String s, double size, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          fontSize: size,
          color: color,
          fontWeight: FontWeight.w900,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
  }

  void _icon(Canvas canvas, IconData icon, double size, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontSize: size,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
  }

  @override
  bool shouldRepaint(MemoryArt old) => old.t != t;
}
