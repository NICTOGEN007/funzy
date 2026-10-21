import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:funzy_games/funzy_games.dart';

import '../../ui/theme.dart';

/// One snake as it is drawn this frame: a line through cell centres (in cell
/// units), head first.
class SnakeShape {
  SnakeShape({
    required this.points,
    required this.color,
    required this.heading,
    required this.mine,
    this.alpha = 1,
  });

  final List<Offset> points;
  final Color color;

  /// Unit vector the head is facing.
  final Offset heading;
  final bool mine;
  final double alpha;
}

/// A crashed snake fading out where it was.
class SnakeGhost {
  SnakeGhost(this.shape);
  final SnakeShape shape;
  double age = 0;
}

/// Sparks thrown off where a snake crashed.
class SnakeBurst {
  SnakeBurst(this.x, this.y, this.color);
  final double x, y;
  final Color color;
  double age = 0;
}

const snakeGhostSeconds = 0.6;

/// Everything the painter needs for one frame. The view updates it every
/// frame and the painter repaints off it without rebuilding any widgets.
class SnakeScene extends ChangeNotifier {
  List<SnakeShape> snakes = const [];
  final ghosts = <SnakeGhost>[];
  final bursts = <SnakeBurst>[];
  List<Offset> food = const [];

  /// Seconds, only used to make the apples pulse.
  double clock = 0;

  /// Tags your own snake with "YOU" (during the countdown).
  bool youLabel = false;

  void repaint() => notifyListeners();
}

/// Draws the arena. The canvas is exactly the arena: `size.width` is
/// [SnakeArena.cols] cells.
class SnakePainter extends CustomPainter {
  SnakePainter(this.scene) : super(repaint: scene);

  final SnakeScene scene;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / SnakeArena.cols;
    final board = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width, SnakeArena.rows * k),
      Radius.circular(0.6 * k),
    );
    canvas.drawRRect(board, Paint()..color = const Color(0xFF111115));
    canvas.save();
    canvas.clipRRect(board);

    final grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.035)
      ..strokeWidth = math.max(1, 0.04 * k);
    for (var x = 1; x < SnakeArena.cols; x++) {
      canvas.drawLine(
        Offset(x * k, 0),
        Offset(x * k, SnakeArena.rows * k),
        grid,
      );
    }
    for (var y = 1; y < SnakeArena.rows; y++) {
      canvas.drawLine(Offset(0, y * k), Offset(size.width, y * k), grid);
    }

    for (final f in scene.food) {
      _apple(canvas, k, f);
    }
    for (final g in scene.ghosts) {
      final fade = 1 - g.age / snakeGhostSeconds;
      _snake(canvas, k, g.shape, fade * fade * 0.6);
    }
    // Your own snake on top, so you can always find it.
    for (final mine in [false, true]) {
      for (final s in scene.snakes) {
        if (s.mine == mine) _snake(canvas, k, s, s.alpha);
      }
    }
    for (final b in scene.bursts) {
      _burst(canvas, k, b);
    }
    canvas.restore();

    canvas.drawRRect(
      board,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.5, 0.1 * k)
        ..color = FunzyColors.primary.withValues(alpha: 0.55),
    );
  }

  void _apple(Canvas canvas, double k, Offset cell) {
    final c = Offset(cell.dx * k, cell.dy * k);
    final pulse = 1 + 0.12 * math.sin(scene.clock * 6 + cell.dx * 1.7);
    canvas.drawCircle(
      c,
      0.62 * k * pulse,
      Paint()
        ..color = FunzyColors.gold.withValues(alpha: 0.4)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 0.3 * k),
    );
    canvas.drawCircle(
      c,
      0.32 * k * pulse,
      Paint()
        ..shader = ui.Gradient.radial(
          c.translate(-0.08 * k, -0.1 * k),
          0.4 * k,
          [Colors.white, FunzyColors.gold],
          const [0, 0.8],
        ),
    );
  }

  void _snake(Canvas canvas, double k, SnakeShape s, double alpha) {
    if (s.points.length < 2 || alpha <= 0) return;
    final path = Path()..moveTo(s.points.first.dx * k, s.points.first.dy * k);
    for (final p in s.points.skip(1)) {
      path.lineTo(p.dx * k, p.dy * k);
    }
    final w = 0.76 * k;
    Paint stroke(double width, Color color) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;

    canvas.drawPath(
      path,
      stroke(w * 1.5, s.color.withValues(alpha: 0.32 * alpha))
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.45),
    );
    canvas.drawPath(path, stroke(w, s.color.withValues(alpha: alpha)));
    canvas.drawPath(
      path,
      stroke(
        w * 0.3,
        Color.lerp(s.color, Colors.white, 0.5)!.withValues(alpha: 0.5 * alpha),
      ),
    );

    // Head with eyes looking where it is going.
    final head = Offset(s.points.first.dx * k, s.points.first.dy * k);
    canvas.drawCircle(
      head,
      w * 0.62,
      Paint()
        ..color = Color.lerp(
          s.color,
          Colors.white,
          0.25,
        )!.withValues(alpha: alpha),
    );
    if (s.mine) {
      canvas.drawCircle(
        head,
        w * 0.62,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.5, w * 0.12)
          ..color = Colors.white.withValues(alpha: 0.9 * alpha),
      );
    }
    if (s.mine && scene.youLabel) _youTag(canvas, k, head);
    final side = Offset(-s.heading.dy, s.heading.dx);
    for (final sign in [-1.0, 1.0]) {
      final eye = head + s.heading * (w * 0.14) + side * (sign * w * 0.26);
      canvas.drawCircle(
        eye,
        w * 0.17,
        Paint()..color = Colors.white.withValues(alpha: alpha),
      );
      canvas.drawCircle(
        eye + s.heading * (w * 0.05),
        w * 0.08,
        Paint()..color = const Color(0xFF0E0E10).withValues(alpha: alpha),
      );
    }
  }

  void _youTag(Canvas canvas, double k, Offset head) {
    final tp = TextPainter(
      text: TextSpan(
        text: 'YOU',
        style: TextStyle(
          color: Colors.white,
          fontSize: 0.8 * k,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.08 * k,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    // Above the head, or below it when the head is up against the top wall.
    final y = head.dy < 2.2 * k
        ? head.dy + 0.9 * k
        : head.dy - 0.9 * k - tp.height;
    final x = (head.dx - tp.width / 2).clamp(
      0.0,
      SnakeArena.cols * k - tp.width,
    );
    tp.paint(canvas, Offset(x, y));
  }

  void _burst(Canvas canvas, double k, SnakeBurst b) {
    final u = (b.age / snakeGhostSeconds).clamp(0.0, 1.0);
    final centre = Offset(b.x * k, b.y * k);
    for (var i = 0; i < 14; i++) {
      final angle = i / 14 * 2 * math.pi + (i.isOdd ? 0.2 : 0);
      final reach = (0.9 + (i % 3) * 0.55) * k * math.sqrt(u);
      canvas.drawCircle(
        centre + Offset(math.cos(angle), math.sin(angle)) * reach,
        0.2 * k * (1 - u * 0.7),
        Paint()..color = b.color.withValues(alpha: 1 - u),
      );
    }
  }

  @override
  bool shouldRepaint(SnakePainter old) => old.scene != scene;
}
