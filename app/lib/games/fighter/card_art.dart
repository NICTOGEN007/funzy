import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../ui/theme.dart';

/// Artwork for Funzy Fighters' lobby card: two chunky stick fighters, one
/// landing a flying kick in a comic starburst. [t] loops 0..1.
class FighterArt extends CustomPainter {
  FighterArt(this.t) : super(repaint: t);

  final Animation<double> t;

  static const ink = Color(0xFF2B1850);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final phase = t.value * 2 * math.pi;
    // Work in a square of side [w] sitting at the bottom of the card.
    final top = h - w * 1.02;
    Offset at(double x, double y) => Offset(x * w, top + y * w);

    // Starburst behind the hit, pulsing.
    final hit = at(0.62, 0.55);
    final pulse = 1 + 0.07 * math.sin(phase * 2);
    final burst = Path();
    const spikes = 14;
    for (var i = 0; i < spikes * 2; i++) {
      final a = i * math.pi / spikes + 0.2;
      final r = w * (i.isEven ? 0.4 : 0.24) * pulse;
      final pt = hit + Offset(math.cos(a), math.sin(a)) * r;
      i == 0 ? burst.moveTo(pt.dx, pt.dy) : burst.lineTo(pt.dx, pt.dy);
    }
    burst.close();
    canvas.drawPath(
      burst,
      Paint()..color = Colors.white.withValues(alpha: 0.9),
    );
    canvas.drawCircle(
      hit,
      w * 0.17 * pulse,
      Paint()..color = const Color(0xFFFF9F43),
    );
    canvas.drawCircle(hit, w * 0.1 * pulse, Paint()..color = Colors.white);

    // Fighters bob out of step with each other.
    final bobA = math.sin(phase) * w * 0.012;
    final bobB = math.sin(phase + math.pi) * w * 0.012;
    _fighter(
      canvas,
      w,
      origin: Offset(0, top + bobA),
      band: FunzyColors.markX,
      head: const Offset(0.22, 0.3),
      shoulder: const Offset(0.25, 0.4),
      hip: const Offset(0.22, 0.64),
      limbs: const [
        [Offset(0.25, 0.4), Offset(0.12, 0.5), Offset(0.14, 0.38)], // back arm
        [
          Offset(0.25, 0.4),
          Offset(0.38, 0.46),
          Offset(0.44, 0.36),
        ], // front arm
        [Offset(0.22, 0.64), Offset(0.44, 0.64), Offset(0.62, 0.55)], // kick
        [Offset(0.22, 0.64), Offset(0.2, 0.8), Offset(0.17, 0.96)], // standing
      ],
    );
    _fighter(
      canvas,
      w,
      origin: Offset(0, top + bobB),
      band: FunzyColors.markO,
      head: const Offset(0.82, 0.3),
      shoulder: const Offset(0.8, 0.4),
      hip: const Offset(0.84, 0.64),
      limbs: const [
        [Offset(0.8, 0.4), Offset(0.7, 0.36), Offset(0.66, 0.26)],
        [Offset(0.8, 0.4), Offset(0.92, 0.48), Offset(0.96, 0.38)],
        [Offset(0.84, 0.64), Offset(0.76, 0.8), Offset(0.72, 0.96)],
        [Offset(0.84, 0.64), Offset(0.92, 0.8), Offset(0.97, 0.94)],
      ],
    );

    // Comic sound effect.
    canvas.save();
    canvas.translate(w * 0.5, top + w * 0.17);
    canvas.rotate(-0.12 + 0.03 * math.sin(phase));
    final text = TextPainter(
      text: TextSpan(
        text: 'POW!',
        style: funzyDisplay(size: w * 0.2, letterSpacing: 1),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final topLeft = Offset(-text.width / 2, -text.height / 2);
    final outline = TextPainter(
      text: TextSpan(
        text: 'POW!',
        style: funzyDisplay(size: w * 0.2, letterSpacing: 1).copyWith(
          foreground: Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * 0.045
            ..strokeJoin = StrokeJoin.round
            ..color = ink,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    outline.paint(canvas, topLeft);
    TextPainter(
        text: TextSpan(
          text: 'POW!',
          style: funzyDisplay(
            size: w * 0.2,
            letterSpacing: 1,
            color: const Color(0xFFFF5A36),
          ),
        ),
        textDirection: TextDirection.ltr,
      )
      ..layout()
      ..paint(canvas, topLeft);
    canvas.restore();
  }

  void _fighter(
    Canvas canvas,
    double w, {
    required Offset origin,
    required Color band,
    required Offset head,
    required Offset shoulder,
    required Offset hip,
    required List<List<Offset>> limbs,
  }) {
    Offset p(Offset o) => origin + o * w;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.068
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = ink;
    canvas.drawLine(p(shoulder), p(hip), stroke);
    for (final limb in limbs) {
      final path = Path()..moveTo(p(limb[0]).dx, p(limb[0]).dy);
      for (final j in limb.skip(1)) {
        path.lineTo(p(j).dx, p(j).dy);
      }
      canvas.drawPath(path, stroke);
    }
    final c = p(head);
    canvas.drawCircle(c, w * 0.085, Paint()..color = ink);
    // Headband.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: c.translate(0, -w * 0.02),
          width: w * 0.18,
          height: w * 0.034,
        ),
        Radius.circular(w * 0.02),
      ),
      Paint()..color = band,
    );
  }

  @override
  bool shouldRepaint(FighterArt old) => old.t != t;
}
