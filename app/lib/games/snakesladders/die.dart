import 'package:flutter/material.dart';

import '../../ui/theme.dart';

/// A six-sided die face. Pure drawing; the owner animates it.
class DieFace extends StatelessWidget {
  const DieFace({
    super.key,
    required this.face,
    this.size = 64,
    this.glow = 0,
    this.color = Colors.white,
  });

  /// 1..6, or null for a blank die before the first roll.
  final int? face;
  final double size;

  /// 0..1 halo strength (pulses while it's your turn, flares while rolling).
  final double glow;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(size * 0.22),
        boxShadow: [
          BoxShadow(
            color: FunzyColors.primary.withValues(alpha: 0.15 + 0.55 * glow),
            blurRadius: 6 + 22 * glow,
            spreadRadius: 4 * glow,
          ),
          const BoxShadow(
            color: Colors.black54,
            blurRadius: 6,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: CustomPaint(painter: _PipsPainter(face)),
    );
  }
}

class _PipsPainter extends CustomPainter {
  _PipsPainter(this.face);

  final int? face;

  // Pip positions on a 3x3 grid, as (column, row).
  static const _pips = {
    1: [(1, 1)],
    2: [(0, 0), (2, 2)],
    3: [(0, 0), (1, 1), (2, 2)],
    4: [(0, 0), (2, 0), (0, 2), (2, 2)],
    5: [(0, 0), (2, 0), (1, 1), (0, 2), (2, 2)],
    6: [(0, 0), (2, 0), (0, 1), (2, 1), (0, 2), (2, 2)],
  };

  @override
  void paint(Canvas canvas, Size size) {
    final pips = _pips[face];
    if (pips == null) return;
    final paint = Paint()..color = FunzyColors.onAccent;
    final pad = size.width * 0.22;
    final step = (size.width - pad * 2) / 2;
    for (final (col, row) in pips) {
      canvas.drawCircle(
        Offset(pad + col * step, pad + row * step),
        size.width * 0.085,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_PipsPainter old) => old.face != face;
}
