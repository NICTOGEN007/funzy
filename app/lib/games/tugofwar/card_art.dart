import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'painter.dart';

/// Artwork for Tug of War's lobby card: two little teams on a rope, the flag
/// swinging from side to side. [t] loops 0..1.
class TugOfWarArt extends CustomPainter {
  TugOfWarArt(this.t) : super(repaint: t);

  final Animation<double> t;

  static const ink = Color(0xFF24400A);

  @override
  void paint(Canvas canvas, Size size) {
    final phase = t.value * 2 * math.pi;
    final w = size.width, h = size.height;
    // The scene is laid out for a wide area; fit it into the lower part.
    final sceneH = w * 0.62;
    canvas.save();
    canvas.translate(0, h - sceneH - w * 0.06);
    // Rope tug: the flag swings roughly +-0.55 of the way to either end.
    final pos = math.sin(phase) * 0.55;
    TugPainter(
      pos: pos,
      leftColor: tugTeamColors[0],
      rightColor: tugTeamColors[1],
      leftCount: 3,
      rightCount: 3,
      leftEffort: 0.5 + 0.5 * math.sin(phase),
      rightEffort: 0.5 - 0.5 * math.sin(phase),
      time: t.value * 20,
    ).paint(canvas, Size(w, sceneH));
    canvas.restore();
  }

  @override
  bool shouldRepaint(TugOfWarArt old) => old.t != t;
}
