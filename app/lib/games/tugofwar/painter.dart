import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../ui/theme.dart';

const tugTeamColors = <Color>[FunzyColors.markX, FunzyColors.markO];
const _mud = Color(0xFF4B3426);
const _rope = Color(0xFFD9B77E);

/// Where the flag on the rope sits for a rope position in -1..1 (positive =
/// towards the right-hand side of the screen).
double tugFlagX(double width, double pos) => width / 2 + pos * width * 0.34;

/// The rope scene: two lines of stick people leaning back on a rope with a
/// flag, a mud pit in the middle and a finish line at each end.
class TugPainter extends CustomPainter {
  TugPainter({
    required this.pos,
    required this.leftColor,
    required this.rightColor,
    required this.leftCount,
    required this.rightCount,
    required this.leftEffort,
    required this.rightEffort,
    required this.time,
  });

  /// -1..1 from the viewer's side: negative means their team is winning.
  final double pos;
  final Color leftColor;
  final Color rightColor;
  final int leftCount;
  final int rightCount;

  /// 0..1 how hard each side has been tapping lately (makes them strain).
  final double leftEffort;
  final double rightEffort;
  final double time;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final ground = h * 0.8;
    final ropeY = h * 0.5;
    final flagX = tugFlagX(w, pos);

    // Ground.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, ground, w, h - ground),
        Radius.circular(h * 0.05),
      ),
      Paint()..color = FunzyColors.surfaceHigh,
    );
    // Mud pit at the centre line.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w / 2, ground + h * 0.04),
        width: w * 0.2,
        height: h * 0.07,
      ),
      Paint()..color = _mud,
    );
    // Finish lines.
    for (final (x, c) in [(w * 0.1, leftColor), (w * 0.9, rightColor)]) {
      final p = Paint()
        ..color = c.withValues(alpha: 0.9)
        ..strokeWidth = w * 0.008
        ..strokeCap = StrokeCap.round;
      for (var y = h * 0.12; y < ground; y += h * 0.07) {
        canvas.drawLine(Offset(x, y), Offset(x, y + h * 0.04), p);
      }
    }

    // Rope: a gentle sag, with a lighter twist drawn over it.
    final sag = Path()
      ..moveTo(0, ropeY)
      ..quadraticBezierTo(w / 2, ropeY + h * 0.035, w, ropeY);
    canvas.drawPath(
      sag,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = h * 0.035
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF8B6A3E),
    );
    canvas.drawPath(
      sag,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = h * 0.02
        ..strokeCap = StrokeCap.round
        ..color = _rope,
    );

    // Flag.
    final flagY = ropeY + h * 0.02;
    canvas.drawLine(
      Offset(flagX, flagY),
      Offset(flagX, flagY - h * 0.17),
      Paint()
        ..strokeWidth = h * 0.012
        ..strokeCap = StrokeCap.round
        ..color = Colors.white,
    );
    final wave = math.sin(time * 6) * h * 0.012;
    canvas.drawPath(
      Path()
        ..moveTo(flagX, flagY - h * 0.17)
        ..quadraticBezierTo(
          flagX + w * 0.03,
          flagY - h * 0.17 + wave,
          flagX + w * 0.06,
          flagY - h * 0.14,
        )
        ..quadraticBezierTo(
          flagX + w * 0.03,
          flagY - h * 0.11 - wave,
          flagX,
          flagY - h * 0.1,
        )
        ..close(),
      Paint()..color = FunzyColors.gold,
    );
    canvas.drawCircle(
      Offset(flagX, flagY),
      h * 0.02,
      Paint()..color = FunzyColors.gold,
    );

    // The two teams, each facing the flag, leaning away from it.
    final gap = math.min(
      w * 0.085,
      (flagX - w * 0.06) / math.max(leftCount, 1) - 4,
    );
    _team(
      canvas,
      size,
      leftCount,
      leftColor,
      -1,
      flagX,
      ground,
      ropeY,
      leftEffort,
      math.min(gap, w * 0.1),
    );
    final gapR = math.min(
      w * 0.085,
      (w * 0.94 - flagX) / math.max(rightCount, 1) - 4,
    );
    _team(
      canvas,
      size,
      rightCount,
      rightColor,
      1,
      flagX,
      ground,
      ropeY,
      rightEffort,
      math.min(gapR, w * 0.1),
    );
  }

  void _team(
    Canvas canvas,
    Size size,
    int count,
    Color color,
    int side,
    double flagX,
    double ground,
    double ropeY,
    double effort,
    double gap,
  ) {
    final h = size.height;
    for (var i = 0; i < count; i++) {
      final fx = flagX + side * (size.width * 0.12 + i * gap);
      final strain =
          (0.5 + 0.5 * effort) * (0.8 + 0.2 * math.sin(time * 9 + i * 1.7));
      final lean = side * (0.28 + 0.2 * strain); // radians, head away from flag
      _person(canvas, Offset(fx, ground), h * 0.4, color, side, lean, ropeY);
    }
  }

  void _person(
    Canvas canvas,
    Offset feet,
    double height,
    Color color,
    int side,
    double lean,
    double ropeY,
  ) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = height * 0.1
      ..color = color;
    final hip = feet.translate(side * height * 0.02, -height * 0.4);
    final dir = Offset(math.sin(lean), -math.cos(lean));
    final shoulder = hip + dir * (height * 0.36);
    final head = shoulder + dir * (height * 0.16);
    // Legs planted wide.
    canvas.drawLine(hip, feet.translate(-side * height * 0.12, 0), p);
    canvas.drawLine(hip, feet.translate(side * height * 0.18, 0), p);
    canvas.drawLine(hip, shoulder, p..strokeWidth = height * 0.12);
    // Arms reach out to the rope.
    final hand = Offset(shoulder.dx - side * height * 0.32, ropeY);
    canvas.drawLine(shoulder, hand, p..strokeWidth = height * 0.07);
    canvas.drawCircle(head, height * 0.09, Paint()..color = color);
    canvas.drawCircle(
      head.translate(-side * height * 0.03, -height * 0.02),
      height * 0.022,
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(TugPainter old) => true;
}
