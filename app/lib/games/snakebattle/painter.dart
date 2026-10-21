import 'dart:math' as math;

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

/// The arena floor: board, grid lines and rim. It never changes, so the view
/// puts it in its own layer and it is rasterised once per size.
class SnakeBoardPainter extends CustomPainter {
  const SnakeBoardPainter();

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
    canvas.restore();
    canvas.drawRRect(
      board,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.5, 0.1 * k)
        ..color = FunzyColors.primary.withValues(alpha: 0.55),
    );
  }

  @override
  bool shouldRepaint(SnakeBoardPainter old) => false;
}

/// Draws the snakes, apples and effects over the floor. The canvas is exactly
/// the arena: `size.width` is [SnakeArena.cols] cells.
///
/// This runs every frame on phones, so it avoids anything expensive: no blur
/// filters (the glow is a couple of wider, fainter strokes), no shaders built
/// per frame, and the [Paint]s are reused rather than allocated.
class SnakePainter extends CustomPainter {
  SnakePainter(this.scene) : super(repaint: scene);

  final SnakeScene scene;

  final _fill = Paint();
  final _line = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  TextPainter? _tag;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / SnakeArena.cols;
    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, size.width, SnakeArena.rows * k),
        Radius.circular(0.6 * k),
      ),
    );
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
  }

  void _apple(Canvas canvas, double k, Offset cell) {
    final c = Offset(cell.dx * k, cell.dy * k);
    final pulse = 1 + 0.12 * math.sin(scene.clock * 6 + cell.dx * 1.7);
    // A soft halo from two stacked, faint discs instead of a blur.
    canvas.drawCircle(
      c,
      0.62 * k * pulse,
      _fill..color = FunzyColors.gold.withValues(alpha: 0.14),
    );
    canvas.drawCircle(
      c,
      0.46 * k * pulse,
      _fill..color = FunzyColors.gold.withValues(alpha: 0.22),
    );
    canvas.drawCircle(c, 0.32 * k * pulse, _fill..color = FunzyColors.gold);
    canvas.drawCircle(
      c.translate(-0.09 * k, -0.1 * k),
      0.11 * k * pulse,
      _fill..color = Colors.white.withValues(alpha: 0.85),
    );
  }

  void _snake(Canvas canvas, double k, SnakeShape s, double alpha) {
    if (s.points.length < 2 || alpha <= 0) return;
    // A snake has a point per cell, but only its corners matter for the
    // shape: keeping straight runs as one segment makes the stroked outline
    // (which the GPU path has to build every frame) several times cheaper.
    final pts = s.points;
    final path = Path()..moveTo(pts.first.dx * k, pts.first.dy * k);
    for (var i = 1; i < pts.length - 1; i++) {
      final a = pts[i] - pts[i - 1], b = pts[i + 1] - pts[i];
      final straight =
          (a.dx * b.dy - a.dy * b.dx).abs() < 1e-6 &&
          a.dx * b.dx + a.dy * b.dy > 0;
      if (!straight) path.lineTo(pts[i].dx * k, pts[i].dy * k);
    }
    path.lineTo(pts.last.dx * k, pts.last.dy * k);
    final w = 0.76 * k;
    void stroke(double width, Color color) {
      canvas.drawPath(
        path,
        _line
          ..strokeWidth = width
          ..color = color,
      );
    }

    // Glow, body and a highlight down the middle.
    stroke(w * 1.55, s.color.withValues(alpha: 0.2 * alpha));
    stroke(w, s.color.withValues(alpha: alpha));
    stroke(
      w * 0.3,
      Color.lerp(s.color, Colors.white, 0.5)!.withValues(alpha: 0.5 * alpha),
    );

    // Head with eyes looking where it is going.
    final head = Offset(s.points.first.dx * k, s.points.first.dy * k);
    canvas.drawCircle(
      head,
      w * 0.62,
      _fill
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
        _line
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
        _fill..color = Colors.white.withValues(alpha: alpha),
      );
      canvas.drawCircle(
        eye + s.heading * (w * 0.05),
        w * 0.08,
        _fill..color = const Color(0xFF0E0E10).withValues(alpha: alpha),
      );
    }
  }

  void _youTag(Canvas canvas, double k, Offset head) {
    // Laid out once per cell size; only the position changes per frame.
    var tp = _tag;
    if (tp == null || tp.text!.style!.fontSize != 0.8 * k) {
      tp = _tag = TextPainter(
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
    }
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
    _fill.color = b.color.withValues(alpha: 1 - u);
    for (var i = 0; i < 14; i++) {
      final angle = i / 14 * 2 * math.pi + (i.isOdd ? 0.2 : 0);
      final reach = (0.9 + (i % 3) * 0.55) * k * math.sqrt(u);
      canvas.drawCircle(
        centre + Offset(math.cos(angle), math.sin(angle)) * reach,
        0.2 * k * (1 - u * 0.7),
        _fill,
      );
    }
  }

  @override
  bool shouldRepaint(SnakePainter old) => old.scene != scene;
}
