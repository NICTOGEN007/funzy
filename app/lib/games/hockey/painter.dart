import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:funzy_games/funzy_games.dart';

import '../../ui/theme.dart';

/// Team 0 is pink and team 1 is cyan on every screen, so "the pink team"
/// means the same thing to everyone at the table.
Color hockeyTeamColor(int team) =>
    team == 0 ? FunzyColors.markX : FunzyColors.markO;

String hockeyTeamName(int team) => team == 0 ? 'Pink' : 'Cyan';

class HockeyMallet {
  HockeyMallet(this.id, this.team, this.x, this.y, this.mine);
  final String id;
  final int team;
  final double x, y;
  final bool mine;
}

/// Everything the painter needs for one frame, in the viewer's table
/// coordinates (own goal at the bottom). The view updates it every frame
/// and the painter repaints off it without rebuilding any widgets.
/// A spark thrown off a collision, in table coordinates.
class HockeySpark {
  HockeySpark(
    this.x,
    this.y,
    this.vx,
    this.vy,
    this.color,
    this.size,
    this.life,
  );
  double x, y, vx, vy;
  final Color color;
  final double size; // table widths
  final double life; // seconds
  double age = 0;
}

/// A shockwave ring spreading from a collision.
class HockeyRing {
  HockeyRing(
    this.x,
    this.y,
    this.color,
    this.reach,
    this.life, {
    this.delay = 0,
  });
  final double x, y;
  final Color color;
  final double reach; // table widths at the end
  final double life;
  double delay; // seconds before it starts (for a ripple of rings)
  double age = 0;
}

/// A rail lighting up where the puck touched it.
class HockeyRailFlash {
  HockeyRailFlash(this.x, this.y, this.color, this.power);
  final double x, y;
  final Color color;
  final double power;
  double age = 0;
  static const life = 0.4;
}

class HockeyScene extends ChangeNotifier {
  bool doubles = false;
  int myTeam = 0;

  /// Where this player's mallet may go: x0, x1, y0, y1.
  List<double>? zone;
  double puckX = 0.5, puckY = HockeyTable.height / 2;
  bool puckVisible = true;
  final trail = <Offset>[];
  List<HockeyMallet> mallets = const [];
  List<int> score = const [0, 0];

  // Collision effects, all in table coordinates and driven by the view.
  final sparks = <HockeySpark>[];
  final rings = <HockeyRing>[];
  final railFlashes = <HockeyRailFlash>[];

  /// The puck flares for a moment after being hit: 1 then fading to 0.
  double puckFlash = 0;

  /// Screen shake, in table widths, applied to the whole table.
  double shakeX = 0, shakeY = 0;

  /// Goal flash: 1 right after a goal, fading to 0.
  double flash = 0;
  Color flashColor = Colors.white;
  bool flashAtTop = true;

  void repaint() => notifyListeners();
}

/// Draws the table. The canvas is exactly the table: `size.width` is one
/// table width, so table coordinates scale by it.
class HockeyPainter extends CustomPainter {
  HockeyPainter(this.scene) : super(repaint: scene);

  final HockeyScene scene;

  static const _h = HockeyTable.height;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final doubles = scene.doubles;
    final mine = hockeyTeamColor(scene.myTeam);
    final theirs = hockeyTeamColor(1 - scene.myTeam);
    Offset at(double x, double y) => Offset(x * s, y * s);
    canvas.save();
    canvas.translate(scene.shakeX * s, scene.shakeY * s);

    // Surface.
    final table = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, s, _h * s),
      Radius.circular(0.05 * s),
    );
    canvas.drawRRect(
      table,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, _h * s),
          [
            Color.alphaBlend(theirs.withValues(alpha: 0.07), FunzyColors.stage),
            const Color(0xFF0B0B0E),
            Color.alphaBlend(mine.withValues(alpha: 0.07), FunzyColors.stage),
          ],
          const [0, 0.5, 1],
        ),
    );
    canvas.save();
    canvas.clipRRect(table);

    // The part of the table this player's mallet can reach.
    final zone = scene.zone;
    if (doubles && zone != null) {
      final r = HockeyTable.malletRadius(true);
      final rect = Rect.fromLTRB(
        (zone[0] - r) * s,
        (zone[2] - r) * s,
        (zone[1] + r) * s,
        (zone[3] + r) * s,
      );
      canvas.drawRect(rect, Paint()..color = mine.withValues(alpha: 0.07));
      canvas.drawRect(
        rect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.004 * s
          ..color = mine.withValues(alpha: 0.22),
      );
    }

    // Centre line and circle.
    final faint = Paint()
      ..color = Colors.white.withValues(alpha: 0.14)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.006 * s;
    canvas.drawLine(at(0, _h / 2), at(1, _h / 2), faint);
    canvas.drawCircle(at(0.5, _h / 2), 0.17 * s, faint);
    canvas.drawCircle(
      at(0.5, _h / 2),
      0.012 * s,
      Paint()..color = Colors.white.withValues(alpha: 0.2),
    );

    // Scores, large and quiet, so you can read them without looking away.
    _digit(
      canvas,
      s,
      '${scene.score[1 - scene.myTeam]}',
      theirs,
      0.86,
      _h / 2 - 0.2,
    );
    _digit(canvas, s, '${scene.score[scene.myTeam]}', mine, 0.86, _h / 2 + 0.2);

    // Goal flash.
    if (scene.flash > 0) {
      final top = scene.flashAtTop;
      canvas.drawRect(
        Rect.fromLTWH(0, top ? 0 : (_h - 0.7) * s, s, 0.7 * s),
        Paint()
          ..shader = ui.Gradient.linear(
            at(0, top ? 0 : _h),
            at(0, top ? 0.7 : _h - 0.7),
            [
              scene.flashColor.withValues(alpha: 0.55 * scene.flash),
              scene.flashColor.withValues(alpha: 0),
            ],
          ),
      );
    }
    canvas.restore();

    _rails(canvas, s, mine, theirs, doubles);

    // Puck trail, then the puck.
    final pr = HockeyTable.puckRadius * s;
    for (var i = 0; i < scene.trail.length; i++) {
      final f = (i + 1) / scene.trail.length;
      canvas.drawCircle(
        scene.trail[i] * s,
        pr * (0.35 + 0.55 * f),
        Paint()..color = Colors.white.withValues(alpha: 0.18 * f),
      );
    }
    if (scene.puckVisible) {
      final c = at(scene.puckX, scene.puckY);
      // A soft halo from stacked faint discs (no blur filter: this runs every
      // frame on phones).
      canvas.drawCircle(
        c,
        pr * 2.3,
        Paint()..color = Colors.white.withValues(alpha: 0.08),
      );
      canvas.drawCircle(
        c,
        pr * 1.7,
        Paint()..color = Colors.white.withValues(alpha: 0.14),
      );
      if (scene.puckFlash > 0) {
        final f = scene.puckFlash;
        canvas.drawCircle(
          c,
          pr * (1.6 + 1.8 * (1 - f)),
          Paint()..color = Colors.white.withValues(alpha: 0.35 * f),
        );
      }
      canvas.drawCircle(c, pr, Paint()..color = const Color(0xFF15151A));
      canvas.drawCircle(
        c,
        pr * 0.86,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = pr * 0.28
          ..color = Colors.white,
      );
    }

    final mr = HockeyTable.malletRadius(doubles) * s;
    for (final m in scene.mallets) {
      _mallet(canvas, at(m.x, m.y), mr, hockeyTeamColor(m.team), m.mine);
    }
    _effects(canvas, s);
    canvas.restore();
  }

  /// Rail flashes, shockwave rings and sparks, over everything else.
  void _effects(Canvas canvas, double s) {
    for (final f in scene.railFlashes) {
      final u = f.age / HockeyRailFlash.life;
      if (u >= 1) continue;
      final fade = (1 - u) * (1 - u);
      // Along the rail the puck touched: vertical for the sides, else across.
      final vertical = f.x < 0.01 || f.x > 0.99;
      final reach = 0.12 + 0.12 * f.power;
      final a = vertical
          ? Offset(f.x * s, (f.y - reach) * s)
          : Offset((f.x - reach) * s, f.y * s);
      final b = vertical
          ? Offset(f.x * s, (f.y + reach) * s)
          : Offset((f.x + reach) * s, f.y * s);
      canvas.drawLine(
        a,
        b,
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 0.034 * s
          ..color = f.color.withValues(alpha: 0.22 * fade),
      );
      canvas.drawLine(
        a,
        b,
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 0.013 * s
          ..color = Colors.white.withValues(alpha: 0.9 * fade),
      );
    }
    for (final r in scene.rings) {
      final u = (r.age - r.delay) / r.life;
      if (u <= 0 || u >= 1) continue;
      final eased = 1 - (1 - u) * (1 - u);
      canvas.drawCircle(
        Offset(r.x * s, r.y * s),
        r.reach * s * eased,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.014 * s * (1 - u) + 1
          ..color = r.color.withValues(alpha: 0.9 * (1 - u)),
      );
    }
    // Sparks are short bright streaks along their direction of travel.
    final streak = Paint()
      ..strokeCap = StrokeCap.round
      ..blendMode = BlendMode.plus;
    for (final p in scene.sparks) {
      final u = p.age / p.life;
      if (u >= 1) continue;
      final tail = Offset(p.vx, p.vy) * 0.022;
      canvas.drawLine(
        Offset(p.x * s, p.y * s),
        Offset((p.x - tail.dx) * s, (p.y - tail.dy) * s),
        streak
          ..strokeWidth = p.size * s * (1 - 0.6 * u)
          ..color = p.color.withValues(alpha: 1 - u),
      );
    }
  }

  void _digit(
    Canvas canvas,
    double s,
    String text,
    Color color,
    double x,
    double y,
  ) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color.withValues(alpha: 0.3),
          fontSize: 0.2 * s,
          fontWeight: FontWeight.w900,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(x * s - tp.width / 2, y * s - tp.height / 2));
  }

  void _glowLine(Canvas canvas, Offset a, Offset b, Color color, double w) {
    for (final (width, alpha) in [(w * 4.2, 0.1), (w * 2.6, 0.16)]) {
      canvas.drawLine(
        a,
        b,
        Paint()
          ..color = color.withValues(alpha: alpha)
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round,
      );
    }
    canvas.drawLine(
      a,
      b,
      Paint()
        ..color = color
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round,
    );
  }

  void _rails(Canvas canvas, double s, Color mine, Color theirs, bool doubles) {
    final w = 0.011 * s;
    final half = HockeyTable.goalWidth(doubles) / 2;
    final left = (0.5 - half) * s, right = (0.5 + half) * s;
    final bottom = _h * s;

    // Side rails fade from their colour to ours.
    final side = Paint()
      ..strokeWidth = w
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(0, bottom),
        [
          theirs,
          theirs.withValues(alpha: 0.25),
          mine.withValues(alpha: 0.25),
          mine,
        ],
        const [0, 0.3, 0.7, 1],
      );
    canvas.drawLine(Offset.zero, Offset(0, bottom), side);
    canvas.drawLine(Offset(s, 0), Offset(s, bottom), side);

    // End rails stop at the goal mouths.
    _glowLine(canvas, Offset.zero, Offset(left, 0), theirs, w);
    _glowLine(canvas, Offset(right, 0), Offset(s, 0), theirs, w);
    _glowLine(canvas, Offset(0, bottom), Offset(left, bottom), mine, w);
    _glowLine(canvas, Offset(right, bottom), Offset(s, bottom), mine, w);

    // The goals themselves: a bright mouth with posts.
    for (final (y, color) in [(0.0, theirs), (bottom, mine)]) {
      canvas.drawLine(
        Offset(left, y),
        Offset(right, y),
        Paint()
          ..color = color.withValues(alpha: 0.55)
          ..strokeWidth = w * 0.7,
      );
      for (final x in [left, right]) {
        canvas.drawCircle(Offset(x, y), w * 1.1, Paint()..color = color);
      }
    }
  }

  void _mallet(Canvas canvas, Offset c, double r, Color color, bool mine) {
    canvas.drawCircle(
      c,
      r * 1.5,
      Paint()..color = color.withValues(alpha: 0.1),
    );
    canvas.drawCircle(
      c,
      r * 1.25,
      Paint()..color = color.withValues(alpha: 0.2),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = ui.Gradient.radial(
          c.translate(-r * 0.25, -r * 0.3),
          r * 1.2,
          [Color.lerp(color, Colors.white, 0.55)!, color],
        ),
    );
    canvas.drawCircle(
      c,
      r * 0.52,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.16
        ..color = Colors.black.withValues(alpha: 0.28),
    );
    if (mine) {
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.5, r * 0.09)
          ..color = Colors.white.withValues(alpha: 0.85),
      );
    }
  }

  @override
  bool shouldRepaint(HockeyPainter old) => old.scene != scene;
}
