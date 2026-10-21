import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../ui/theme.dart';

/// One-shot confetti burst over its parent; ignores touches.
class Confetti extends StatefulWidget {
  const Confetti({super.key});

  @override
  State<Confetti> createState() => _ConfettiState();
}

class _ConfettiState extends State<Confetti>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
  )..forward();

  late final List<_Bit> _bits = () {
    final r = math.Random();
    const palette = [
      FunzyColors.primary,
      FunzyColors.markX,
      FunzyColors.markO,
      FunzyColors.gold,
    ];
    return List.generate(
      70,
      (_) => _Bit(
        x: r.nextDouble(),
        delay: r.nextDouble() * 0.35,
        speed: 0.6 + r.nextDouble() * 0.7,
        drift: (r.nextDouble() - 0.5) * 0.25,
        spin: (r.nextDouble() - 0.5) * 14,
        size: 5 + r.nextDouble() * 6,
        color: palette[r.nextInt(palette.length)],
      ),
    );
  }();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) =>
            CustomPaint(painter: _ConfettiPainter(_bits, _c.value)),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _Bit {
  const _Bit({
    required this.x,
    required this.delay,
    required this.speed,
    required this.drift,
    required this.spin,
    required this.size,
    required this.color,
  });

  final double x, delay, speed, drift, spin, size;
  final Color color;
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.bits, this.t);

  final List<_Bit> bits;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    for (final b in bits) {
      final u = ((t - b.delay) / (1 - b.delay)).clamp(0.0, 1.0);
      if (u <= 0) continue;
      final y = -20 + (size.height + 40) * math.pow(u, 1.4) * b.speed;
      final x =
          size.width * (b.x + b.drift * u) + math.sin(u * 9 + b.spin) * 10;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(u * b.spin);
      final paint = Paint()..color = b.color.withValues(alpha: 1 - u * u);
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset.zero,
          width: b.size,
          height: b.size * 0.55,
        ),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.t != t;
}
