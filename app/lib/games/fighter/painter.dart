import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:funzy_games/funzy_games.dart';

import '../../ui/theme.dart';
import 'camera.dart';

Color fighterColor(int seat) =>
    seat == 0 ? FunzyColors.markX : FunzyColors.markO;

/// A style's colour; [alt] shifts the hue for a second fighter of the same
/// style so the two can be told apart.
Color styleColor(int style, {bool alt = false}) {
  final base = Color(
    fighterStyles[style.clamp(0, fighterStyles.length - 1)].color,
  );
  if (!alt) return base;
  final hsl = HSLColor.fromColor(base);
  return hsl.withHue((hsl.hue + 180) % 360).toColor();
}

/// A puff of dust kicked up by a landing or a dash.
class Dust {
  Dust(this.x, this.y, this.vx, this.vy, this.life, this.size);
  double x, y;
  final double vx, vy, life, size;
  double age = 0;
}

/// A fading copy of a fighter left behind by a dash or a lunge.
class Ghost {
  Ghost(this.draw);
  final FighterDraw draw;
  double age = 0;
}

/// A shot in flight.
class Projectile {
  const Projectile(this.x, this.y, this.kind, this.dir);
  final double x, y;
  final String kind; // fireball | bolt | shockwave
  final int dir;
}

/// One fighter as it should be drawn this frame.
class FighterDraw {
  FighterDraw({
    required this.seat,
    required this.x,
    required this.y,
    required this.face,
    required this.state,
    required this.move,
    required this.t,
    required this.vx,
    required this.crouch,
    this.style = 0,
    this.color,
  });

  final int seat;
  final int style; // index into fighterStyles
  final Color? color; // overrides the style's colour (two of the same style)
  final double x, y;
  final int face;
  final String state, move;
  final double t; // seconds into [state]
  final double vx;
  final bool crouch;
}

/// A burst of sparks where a blow landed.
class Spark {
  Spark(this.x, this.y, this.kind, this.power);
  final double x, y;
  final String kind; // hit | block | ko
  final double power;
  double age = 0;
}

/// Everything the painter needs for one frame; the view updates it every
/// frame and the painter repaints off it without rebuilding widgets.
class FighterScene extends ChangeNotifier {
  List<FighterDraw> fighters = const [];
  List<Projectile> fireballs = const [];
  final sparks = <Spark>[];
  final dust = <Dust>[];
  final ghosts = <Ghost>[];
  double flash = 0; // 0..1, a white flash over everything
  double clock = 0; // seconds, drives idle breathing and background pulses
  double shake = 0; // 0..1
  final cam = FighterCamera();

  // The skyline never changes, so it is recorded once per size.
  ui.Picture? _skyline;
  Size? _skylineSize;

  ui.Picture skyline(Size size) {
    if (_skyline != null && _skylineSize == size) return _skyline!;
    _skyline?.dispose();
    _skylineSize = size;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final w = size.width, h = size.height;
    // Drawn with the floor at y = 0, towers rising to negative y, and wider
    // than the screen so it can scroll behind the fight.
    final rng = math.Random(7);
    var x = -w * 0.4;
    while (x < w * 1.6) {
      final bw = w * (0.05 + rng.nextDouble() * 0.06);
      final bh = h * (0.18 + rng.nextDouble() * 0.3);
      canvas.drawRect(
        Rect.fromLTWH(x, -bh, bw, bh),
        Paint()..color = const Color(0xFF120A22),
      );
      for (var wy = -bh + h * 0.03; wy < -h * 0.03; wy += h * 0.045) {
        for (var wx = x + bw * 0.15; wx < x + bw * 0.85; wx += bw * 0.25) {
          if (rng.nextDouble() < 0.35) {
            canvas.drawRect(
              Rect.fromLTWH(wx, wy, bw * 0.1, h * 0.02),
              Paint()
                ..color =
                    (rng.nextBool() ? FunzyColors.markO : FunzyColors.gold)
                        .withValues(alpha: 0.5),
            );
          }
        }
      }
      x += bw + w * 0.004;
    }
    return _skyline = recorder.endRecording();
  }

  void repaint() => notifyListeners();

  @override
  void dispose() {
    _skyline?.dispose();
    super.dispose();
  }
}

// ---- poses -----------------------------------------------------------------
//
// A pose is eleven joints in the fighter's own frame: x forward, y up, origin
// between the feet, standing height about 0.62.

typedef Pose = List<Offset>;

const _head = 0, _neck = 1, _hip = 2, _fe = 3, _fh = 4, _be = 5, _bh = 6;
const _fk = 7, _ff = 8, _bk = 9, _bf = 10;

Pose _p(List<double> v) => [
  for (var i = 0; i < v.length; i += 2) Offset(v[i], v[i + 1]),
];

Pose _with(Pose base, Map<int, Offset> over) {
  final out = [...base];
  over.forEach((i, o) => out[i] = o);
  return out;
}

Pose _lerp(Pose a, Pose b, double t) => [
  for (var i = 0; i < a.length; i++) Offset.lerp(a[i], b[i], t)!,
];

final _idle = _p([
  0, .58, 0, .5, 0, .3, // head neck hip
  .09, .40, .17, .47, // front arm
  0, .37, .1, .44, // back arm
  .07, .15, .12, 0, // front leg
  -.05, .15, -.1, 0, // back leg
]);
final _crouch = _p([
  .05,
  .40,
  .03,
  .33,
  0,
  .19,
  .12,
  .30,
  .2,
  .36,
  .05,
  .28,
  .13,
  .34,
  .14,
  .13,
  .15,
  0,
  -.06,
  .12,
  -.14,
  0,
]);
final _block = _with(_idle, {
  _fe: const Offset(.11, .52),
  _fh: const Offset(.13, .64),
  _be: const Offset(.05, .5),
  _bh: const Offset(.1, .62),
});
final _blockCrouch = _with(_crouch, {
  _fe: const Offset(.12, .42),
  _fh: const Offset(.13, .54),
  _be: const Offset(.06, .4),
  _bh: const Offset(.11, .52),
});
final _jump = _with(_idle, {
  _fe: const Offset(.1, .5),
  _fh: const Offset(.2, .55),
  _fk: const Offset(.14, .22),
  _ff: const Offset(.1, .1),
  _bk: const Offset(-.04, .2),
  _bf: const Offset(-.12, .12),
});
final _hurt = _with(_idle, {
  _head: const Offset(-.1, .55),
  _neck: const Offset(-.05, .49),
  _fe: const Offset(.02, .44),
  _fh: const Offset(.08, .52),
  _be: const Offset(-.08, .4),
  _bh: const Offset(-.16, .46),
  _fk: const Offset(.05, .15),
  _ff: const Offset(.14, 0),
  _bk: const Offset(-.07, .15),
  _bf: const Offset(-.15, 0),
});
final _lying = _p([
  -.42,
  .06,
  -.28,
  .07,
  -.06,
  .07,
  -.22,
  .08,
  -.34,
  .02,
  -.2,
  .03,
  -.3,
  0,
  .12,
  .1,
  .25,
  .03,
  .1,
  .05,
  .22,
  0,
]);

/// The attack's own pose overrides: fully extended.
Pose _attackPose(String move) => switch (move) {
  'jab' => _with(_idle, {
    _fe: const Offset(.26, .5),
    _fh: const Offset(.44, .52),
    _head: const Offset(.04, .58),
    _neck: const Offset(.03, .5),
  }),
  'cross' => _with(_idle, {
    _be: const Offset(.3, .48),
    _bh: const Offset(.5, .5),
    _neck: const Offset(.05, .5),
    _head: const Offset(.06, .58),
    _hip: const Offset(-.02, .3),
  }),
  'haymaker' => _with(_idle, {
    _fe: const Offset(.32, .62),
    _fh: const Offset(.54, .56),
    _be: const Offset(-.05, .5),
    _bh: const Offset(-.1, .6),
    _neck: const Offset(.1, .48),
    _head: const Offset(.14, .55),
    _hip: const Offset(-.01, .29),
    _ff: const Offset(.2, 0),
    _bf: const Offset(-.14, 0),
  }),
  'kick' => _with(_idle, {
    _ff: const Offset(.52, .38),
    _fk: const Offset(.3, .32),
    _neck: const Offset(-.04, .5),
    _head: const Offset(-.05, .58),
    _bh: const Offset(-.08, .5),
    _be: const Offset(-.06, .42),
  }),
  'roundhouse' => _with(_idle, {
    _ff: const Offset(.62, .56),
    _fk: const Offset(.34, .42),
    _neck: const Offset(-.09, .49),
    _head: const Offset(-.1, .56),
    _bh: const Offset(-.16, .52),
    _be: const Offset(-.1, .42),
    _fh: const Offset(.12, .6),
  }),
  'uppercut' => _with(_crouch, {
    _fe: const Offset(.2, .62),
    _fh: const Offset(.3, .94),
    _hip: const Offset(0, .26),
    _neck: const Offset(.04, .45),
    _head: const Offset(.07, .53),
  }),
  'sweep' => _with(_crouch, {
    _ff: const Offset(.66, .04),
    _fk: const Offset(.36, .1),
    _neck: const Offset(-.04, .32),
    _head: const Offset(-.03, .39),
    _bh: const Offset(-.12, .3),
    _be: const Offset(-.06, .28),
  }),
  'airPunch' => _with(_jump, {
    _fe: const Offset(.26, .5),
    _fh: const Offset(.46, .45),
  }),
  'airKick' => _with(_jump, {
    _ff: const Offset(.5, .12),
    _fk: const Offset(.3, .22),
    _neck: const Offset(-.03, .49),
  }),
  'fireball' => _with(_idle, {
    _fe: const Offset(.28, .46),
    _fh: const Offset(.38, .44),
    _be: const Offset(.24, .42),
    _bh: const Offset(.34, .42),
    _neck: const Offset(.05, .48),
    _head: const Offset(.08, .56),
    _ff: const Offset(.18, 0),
    _bf: const Offset(-.16, 0),
  }),
  'bolt' => _with(_idle, {
    _fe: const Offset(.26, .5),
    _fh: const Offset(.4, .54),
    _be: const Offset(.2, .44),
    _bh: const Offset(.32, .48),
    _neck: const Offset(.04, .49),
    _head: const Offset(.06, .57),
    _ff: const Offset(.16, 0),
    _bf: const Offset(-.15, 0),
  }),
  // Slamming both fists into the floor.
  'shockwave' => _with(_crouch, {
    _fe: const Offset(.2, .22),
    _fh: const Offset(.32, .06),
    _be: const Offset(.16, .2),
    _bh: const Offset(.28, .05),
    _neck: const Offset(.1, .34),
    _head: const Offset(.13, .4),
  }),
  // Low and long, blade out front.
  'shadowStrike' => _with(_crouch, {
    _fe: const Offset(.34, .3),
    _fh: const Offset(.58, .32),
    _be: const Offset(-.1, .3),
    _bh: const Offset(-.2, .26),
    _neck: const Offset(.14, .34),
    _head: const Offset(.2, .38),
    _ff: const Offset(.3, 0),
    _bf: const Offset(-.22, 0),
  }),
  // Both hands out front, reaching to grab.
  'throw' => _with(_idle, {
    _fe: const Offset(.3, .46),
    _fh: const Offset(.46, .44),
    _be: const Offset(.27, .4),
    _bh: const Offset(.43, .38),
    _neck: const Offset(.06, .48),
    _head: const Offset(.09, .56),
    _ff: const Offset(.2, 0),
    _bf: const Offset(-.16, 0),
  }),
  _ => _idle,
};

Pose _basePose(String move) => switch (move) {
  'uppercut' || 'sweep' || 'shockwave' || 'shadowStrike' => _crouch,
  'airPunch' || 'airKick' => _jump,
  _ => _idle,
};

/// How far through its swing an attack is: 0 in stance, 1 at full extension.
double _extension(FighterMove m, double t) {
  if (t < m.startup) return t / m.startup;
  if (t < m.startup + m.active || m.recovery <= 0) return 1;
  return math.max(0, 1 - (t - m.startup - m.active) / m.recovery);
}

Pose _walk(double t, double dir, Pose base) {
  final ph = t * 9 * dir;
  final s = math.sin(ph), c = math.cos(ph);
  return _with(base, {
    _ff: Offset(.08 + .11 * s, .02 + .06 * math.max(0, c)),
    _fk: Offset(.07 + .06 * s, .15 + .04 * math.max(0, c)),
    _bf: Offset(-.08 - .11 * s, .02 + .06 * math.max(0, -c)),
    _bk: Offset(-.05 - .06 * s, .15 + .04 * math.max(0, -c)),
  });
}

/// The pose and the tilt (radians, counter-clockwise in the fighter's frame)
/// for [f] right now.
(Pose, double) poseFor(FighterDraw f, double clock) {
  final m = fighterMoves[f.move];
  switch (f.state) {
    case 'attack' when m != null:
      final e = _extension(m, f.t);
      final eased = e * e * (3 - 2 * e);
      return (_lerp(_basePose(m.id), _attackPose(m.id), eased), 0);
    case 'walk':
      final dir = f.vx == 0 ? 1.0 : (f.vx.sign == f.face ? 1.0 : -1.0);
      return (_walk(f.t, dir, _idle), 0);
    case 'dash':
      // Leaning into a forward dash, away from it on a back-dash.
      final forward = f.vx == 0 || f.vx.sign == f.face;
      return (
        f.y > 0.01 ? _jump : _walk(f.t * 2.4, forward ? 1.0 : -1.0, _idle),
        forward ? -0.3 : 0.22,
      );
    case 'crouch':
      return (_crouch, 0);
    case 'block':
      return (f.crouch ? _blockCrouch : _block, 0);
    case 'stun':
      final blocked = f.crouch ? _blockCrouch : _block;
      final shake = math.sin(f.t * 70) * 0.012;
      // Block-stun (shield up) and hit-stun (recoil) are told apart by the
      // view setting `move` to "block".
      return f.move == 'block'
          ? (blocked.map((o) => o.translate(-0.015 + shake, 0)).toList(), 0)
          : (_hurt, 0.12 * math.exp(-f.t * 8));
    case 'jump':
      return (_jump, 0);
    case 'land':
      return (_crouch, 0);
    case 'launched':
      return (_hurt, math.min(1.45, f.t * 6));
    case 'down' || 'ko':
      return (_lying, 0);
    case 'getup':
      return (_lerp(_lying, _crouch, (f.t / 0.3).clamp(0, 1)), 0);
    default:
      final bob = math.sin(clock * 5 + f.seat) * 0.008;
      return (
        [
          for (final (i, o) in _idle.indexed)
            i == _head || i == _neck || i == _fh || i == _bh
                ? o.translate(0, bob)
                : o,
        ],
        0,
      );
  }
}

// ---- painter ---------------------------------------------------------------

class FighterPainter extends CustomPainter {
  FighterPainter(this.scene) : super(repaint: scene);

  final FighterScene scene;

  @override
  void paint(Canvas canvas, Size size) {
    final cam = scene.cam;
    final s = size.width / cam.visW;
    final ground = size.height * FighterCamera.groundFraction + cam.lift * s;
    final scroll = cam.left * s; // how far the camera has moved right, in px
    final shake = scene.shake;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (shake > 0) {
      canvas.translate(
        math.sin(scene.clock * 97) * shake * s * 0.025,
        math.cos(scene.clock * 83) * shake * s * 0.018,
      );
    }
    _backdrop(canvas, size, ground, scroll);
    canvas.save();
    canvas.translate(-scroll, 0);

    for (final d in scene.dust) {
      final u = (d.age / d.life).clamp(0.0, 1.0);
      canvas.drawCircle(
        Offset(d.x * s, ground - d.y * s),
        d.size * s * (0.6 + u),
        Paint()
          ..color = const Color(0xFFD8CFE8).withValues(alpha: 0.4 * (1 - u)),
      );
    }
    // Afterimages sit behind the fighters.
    for (final g in scene.ghosts) {
      final a = 0.4 * (1 - g.age / 0.25).clamp(0.0, 1.0);
      canvas.save();
      canvas.translate(g.draw.x * s, ground - g.draw.y * s);
      canvas.saveLayer(
        null,
        Paint()..color = Colors.white.withValues(alpha: a),
      );
      paintFigure(canvas, g.draw, s, scene.clock);
      canvas.restore();
      canvas.restore();
    }

    // Shadows, then fighters (the nearer one on top is the one acting).
    for (final f in scene.fighters) {
      final lift = (f.y * 1.4).clamp(0.0, 0.8);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(f.x * s, ground + s * 0.012),
          width: s * 0.3 * (1 - lift * 0.5),
          height: s * 0.05,
        ),
        Paint()..color = Colors.black.withValues(alpha: 0.45 * (1 - lift)),
      );
    }
    final order = [...scene.fighters]
      ..sort(
        (a, b) => (a.state == 'attack' ? 1 : 0) - (b.state == 'attack' ? 1 : 0),
      );
    for (final f in order) {
      _fighter(canvas, f, s, ground);
    }
    for (final b in scene.fireballs) {
      _projectile(canvas, b, s, ground);
    }
    for (final sp in scene.sparks) {
      _spark(canvas, sp, s, ground);
    }
    canvas.restore();
    if (scene.flash > 0) {
      canvas.drawRect(
        Rect.fromLTWH(-60, -60, size.width + 120, size.height + 120),
        Paint()..color = Colors.white.withValues(alpha: scene.flash * 0.45),
      );
    }
    canvas.restore();
  }

  void _backdrop(Canvas canvas, Size size, double ground, double scroll) {
    final w = size.width, h = size.height;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, ground),
          const [Color(0xFF0A0614), Color(0xFF1F0B33), Color(0xFF4A1450)],
          const [0, 0.65, 1],
        ),
    );
    // A big dim sun behind the skyline.
    canvas.drawCircle(
      Offset(w * 0.5 - scroll * 0.08, ground - h * 0.28),
      h * 0.26,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, ground - h * 0.54),
          Offset(0, ground - h * 0.02),
          [const Color(0x33FFC857), const Color(0x33FF3D8B)],
        ),
    );
    // Skyline: scrolls slowly behind the fight for depth.
    canvas.save();
    canvas.translate(-scroll * 0.3, ground);
    canvas.drawPicture(scene.skyline(size));
    canvas.restore();
    // Floor with perspective grid.
    canvas.drawRect(
      Rect.fromLTRB(0, ground, w, h),
      Paint()
        ..shader = ui.Gradient.linear(Offset(0, ground), Offset(0, h), const [
          Color(0xFF1B1230),
          Color(0xFF0B0814),
        ]),
    );
    final grid = Paint()
      ..color = FunzyColors.markO.withValues(alpha: 0.18)
      ..strokeWidth = 1;
    final vp = Offset(w / 2, ground - h * 0.6);
    final spacing = w * 0.14;
    final slide = -scroll % spacing; // the grid slides with the camera
    for (var i = -9; i <= 9; i++) {
      final bx = w / 2 + slide + i * spacing;
      final t = (ground - vp.dy);
      final dx = (bx - vp.dx) * ((h - vp.dy) / t);
      canvas.drawLine(
        Offset(vp.dx + (bx - vp.dx), ground),
        Offset(vp.dx + dx, h),
        grid,
      );
    }
    for (var k = 1; k <= 4; k++) {
      final y = ground + (h - ground) * math.pow(k / 4, 1.7);
      canvas.drawLine(Offset(0, y), Offset(w, y), grid);
    }
    // Horizon glow line.
    final glow = Paint()
      ..color = FunzyColors.markX.withValues(alpha: 0.55)
      ..strokeWidth = 2;
    canvas.drawLine(
      Offset(0, ground),
      Offset(w, ground),
      Paint()
        ..color = FunzyColors.markX.withValues(alpha: 0.35)
        ..strokeWidth = 7
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawLine(Offset(0, ground), Offset(w, ground), glow);
  }

  void _fighter(Canvas canvas, FighterDraw f, double s, double ground) {
    canvas.save();
    canvas.translate(f.x * s, ground - f.y * s);
    paintFigure(canvas, f, s, scene.clock);
    canvas.restore();
  }

  /// Draws one fighter with its feet at the canvas origin; [s] is pixels per
  /// world unit. Shared with the select screen's previews.
  static void paintFigure(
    Canvas canvas,
    FighterDraw f,
    double s,
    double clock,
  ) {
    final (pose, tilt) = poseFor(f, clock);
    final color = f.color ?? styleColor(f.style);
    final flash = f.state == 'stun' && f.move != 'block'
        ? math.max(0.0, 1 - f.t / 0.1)
        : 0.0;
    final tone = Color.lerp(color, Colors.white, flash)!;
    final back = Color.lerp(tone, Colors.black, 0.4)!;
    final thick = f.style == 2 ? 1.3 : 1.0; // the Brute is built heavier

    canvas.save();
    canvas.scale(f.face * s, -s); // fighter frame: x forward, y up
    if (tilt != 0) {
      final hip = pose[_hip];
      canvas.translate(hip.dx, hip.dy);
      canvas.rotate(tilt);
      canvas.translate(-hip.dx, -hip.dy);
    }

    void limb(List<int> joints, Color c, double w) {
      final path = Path()..moveTo(pose[joints[0]].dx, pose[joints[0]].dy);
      for (final j in joints.skip(1)) {
        path.lineTo(pose[j].dx, pose[j].dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = w * 2.4
          ..color = c.withValues(alpha: 0.35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.025),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = w
          ..color = c,
      );
    }

    // Back limbs first so the front ones overlap them.
    limb([_hip, _bk, _bf], back, 0.042 * thick);
    limb([_neck, _be, _bh], back, 0.036 * thick);
    limb([_hip, _neck], tone, 0.07 * thick);
    limb([_hip, _fk, _ff], tone, 0.046 * thick);
    limb([_neck, _fe, _fh], tone, 0.04 * thick);
    // Fists and boots.
    for (final j in [_bh, _fh]) {
      canvas.drawCircle(
        pose[j],
        0.034 * thick,
        Paint()..color = j == _fh ? Colors.white : back,
      );
    }
    for (final j in [_bf, _ff]) {
      canvas.drawCircle(pose[j], 0.03, Paint()..color = j == _ff ? tone : back);
    }
    // Head with a visor stripe so you can tell which way it faces.
    final h = pose[_head];
    final hr = 0.058 * (f.style == 2 ? 1.12 : 1.0);
    canvas.drawCircle(h, hr, Paint()..color = const Color(0xFF10101A));
    canvas.drawCircle(
      h,
      hr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.02
        ..color = tone,
    );
    canvas.drawLine(
      h.translate(0.01, 0.006),
      h.translate(0.055, 0.006),
      Paint()
        ..strokeWidth = 0.014
        ..strokeCap = StrokeCap.round
        ..color = Colors.white,
    );
    _accessory(canvas, f, h, hr, tone, clock);
    canvas.restore();
  }

  /// What makes each fighter recognisable at a glance, drawn in the fighter's
  /// own frame around the head at [h].
  static void _accessory(
    Canvas canvas,
    FighterDraw f,
    Offset h,
    double hr,
    Color tone,
    double clock,
  ) {
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    switch (f.style) {
      case 0: // Blaze: a headband with flames licking up
        canvas.drawLine(
          h.translate(-hr, 0.012),
          h.translate(hr, 0.012),
          line
            ..strokeWidth = 0.014
            ..color = Colors.white,
        );
        for (var i = 0; i < 3; i++) {
          final x = h.dx - hr * 0.7 + i * hr * 0.7;
          final flick = math.sin(clock * 14 + i * 2) * 0.012;
          canvas.drawPath(
            Path()
              ..moveTo(x - 0.012, h.dy + hr * 0.75)
              ..lineTo(x + flick, h.dy + hr + 0.035 + i % 2 * 0.012)
              ..lineTo(x + 0.012, h.dy + hr * 0.75)
              ..close(),
            Paint()..color = const Color(0xFFFFB347),
          );
        }
      case 1: // Shade: a scarf streaming behind
        final wave = math.sin(clock * 9) * 0.02;
        canvas.drawPath(
          Path()
            ..moveTo(h.dx - hr * 0.7, h.dy - 0.01)
            ..quadraticBezierTo(
              h.dx - hr - 0.1,
              h.dy + 0.03 + wave,
              h.dx - hr - 0.2,
              h.dy - 0.01 - wave,
            ),
          line
            ..strokeWidth = 0.02
            ..color = tone,
        );
        canvas.drawPath(
          Path()
            ..moveTo(h.dx - hr * 0.7, h.dy - 0.03)
            ..quadraticBezierTo(
              h.dx - hr - 0.08,
              h.dy - 0.02 - wave,
              h.dx - hr - 0.17,
              h.dy - 0.06 + wave,
            ),
          line
            ..strokeWidth = 0.016
            ..color = Color.lerp(tone, Colors.black, 0.35)!,
        );
      case 2: // Brute: a heavy brow
        canvas.drawLine(
          h.translate(0.0, 0.026),
          h.translate(hr * 0.95, 0.034),
          line
            ..strokeWidth = 0.016
            ..color = Colors.white,
        );
        canvas.drawLine(
          h.translate(-hr * 0.9, 0.02),
          h.translate(-hr * 0.1, 0.03),
          line
            ..strokeWidth = 0.012
            ..color = tone,
        );
      case 3: // Volt: a crackling antenna
        final top = h.translate(0, hr);
        canvas.drawPath(
          Path()
            ..moveTo(top.dx, top.dy)
            ..lineTo(top.dx + 0.02, top.dy + 0.03)
            ..lineTo(top.dx - 0.012, top.dy + 0.045)
            ..lineTo(top.dx + 0.014, top.dy + 0.08),
          line
            ..strokeWidth = 0.014
            ..color = Color.lerp(
              tone,
              Colors.white,
              0.5 + 0.5 * math.sin(clock * 20),
            )!,
        );
    }
  }

  void _projectile(Canvas canvas, Projectile p, double s, double ground) {
    final c = Offset(p.x * s, ground - p.y * s);
    switch (p.kind) {
      case 'bolt':
        // A streak of lightning trailing behind a hot core.
        final tail = c - Offset(p.dir * s * 0.28, 0);
        final path = Path()..moveTo(c.dx, c.dy);
        for (var i = 1; i <= 4; i++) {
          final t = i / 4;
          path.lineTo(
            c.dx + (tail.dx - c.dx) * t,
            c.dy + (i.isOdd ? -1 : 1) * s * 0.025 * (1 - t * 0.5),
          );
        }
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = s * 0.05
            ..strokeJoin = StrokeJoin.round
            ..color = const Color(0x66FFE14D)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.03),
        );
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = s * 0.016
            ..strokeJoin = StrokeJoin.round
            ..color = const Color(0xFFFFF3A0),
        );
        canvas.drawCircle(c, s * 0.04, Paint()..color = Colors.white);
      case 'shockwave':
        // A low wave of dust and light along the floor.
        final r = Rect.fromCenter(
          center: c.translate(-p.dir * s * 0.02, -s * 0.05),
          width: s * 0.22,
          height: s * 0.2,
        );
        canvas.drawArc(
          r,
          p.dir > 0 ? -math.pi / 2 : math.pi / 2,
          math.pi,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = s * 0.05
            ..strokeCap = StrokeCap.round
            ..color = const Color(0x88FF8A3D)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.025),
        );
        canvas.drawArc(
          r,
          p.dir > 0 ? -math.pi / 2 : math.pi / 2,
          math.pi,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = s * 0.018
            ..strokeCap = StrokeCap.round
            ..color = const Color(0xFFFFD9B0),
        );
      default:
        canvas.drawCircle(
          c,
          s * 0.13,
          Paint()
            ..color = FunzyColors.primary.withValues(alpha: 0.4)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.06),
        );
        canvas.drawCircle(c, s * 0.075, Paint()..color = FunzyColors.primary);
        canvas.drawCircle(c, s * 0.04, Paint()..color = Colors.white);
    }
  }

  void _spark(Canvas canvas, Spark sp, double s, double ground) {
    final u = (sp.age / 0.3).clamp(0.0, 1.0);
    final c = Offset(sp.x * s, ground - sp.y * s);
    final color = switch (sp.kind) {
      'block' => FunzyColors.markO,
      'ko' => Colors.white,
      _ => sp.power > 0.7 ? FunzyColors.gold : Colors.white,
    };
    final size = s * (0.1 + 0.12 * sp.power) * (0.4 + u);
    final paint = Paint()
      ..color = color.withValues(alpha: 1 - u)
      ..strokeWidth = math.max(1.5, s * 0.012)
      ..strokeCap = StrokeCap.round;
    if (sp.kind == 'block') {
      canvas.drawCircle(c, size * 0.8, paint..style = PaintingStyle.stroke);
      return;
    }
    const spokes = 9;
    for (var i = 0; i < spokes; i++) {
      final a = i * 2 * math.pi / spokes + sp.x * 7;
      final r0 = size * 0.35, r1 = size * (i.isEven ? 1.0 : 0.65);
      canvas.drawLine(
        c + Offset(math.cos(a), math.sin(a)) * r0,
        c + Offset(math.cos(a), math.sin(a)) * r1,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(FighterPainter old) => old.scene != scene;
}
