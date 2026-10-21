import 'dart:math';

import 'package:funzy_core/funzy_core.dart';

import '../hockey/logic.dart';
import 'realtime.dart';

/// Glow Hockey. It sees the table from its own side (its goal at the bottom).
/// It guards its goal, and when the puck is in reach it gets behind it and
/// drives it at the other goal. Easy sees the puck late and aims loosely;
/// Hard sees it almost at once, reads the bounces off the walls, and shoots at
/// the corner furthest from the other player's mallet.
class HockeyBot extends RealtimeBrain {
  HockeyBot(super.difficulty, [super.random]);

  @override
  double get reaction => switch (difficulty) {
        Difficulty.easy => 0.28,
        Difficulty.medium => 0.12,
        Difficulty.hard => 0.03,
      };

  /// How far its aim and positioning wander.
  double get _noise => switch (difficulty) {
        Difficulty.easy => 0.09,
        Difficulty.medium => 0.035,
        Difficulty.hard => 0.01,
      };

  /// Puck speed below which it dares to go and hit it.
  double get _hitBelow => switch (difficulty) {
        Difficulty.easy => 1.1,
        Difficulty.medium => 1.8,
        Difficulty.hard => 2.6,
      };

  _Vec? _sent;
  _Vec _wobble = _Vec.zero;
  double _wobbleAt = -9;

  @override
  void reset() {
    super.reset();
    _sent = null;
  }

  @override
  bool wantsToAct(Map<String, dynamic> state, String me) =>
      state['zone'] != null && state['phase'] != 'over';

  @override
  Map<String, dynamic>? decide(Map<String, dynamic> state, String me) {
    final zone = [for (final z in state['zone'] as List) (z as num).toDouble()];
    final (x0, x1, y0, y1) = (zone[0], zone[1], zone[2], zone[3]);
    final t = (state['t'] as num).toDouble();
    final doubles = state['doubles'] == true;
    final mr = HockeyTable.malletRadius(doubles);
    const pr = HockeyTable.puckRadius;

    // Where my mallet is now; what the table looked like a moment ago.
    final mallets = (state['mallets'] as List).cast<Map>();
    final self = mallets.firstWhere((m) => m['id'] == me);
    final mx = ((self['p'] as List)[0] as num).toDouble();
    final my = ((self['p'] as List)[1] as num).toDouble();
    final seen = delayed(state);
    final puck = [for (final v in seen['puck'] as List) (v as num).toDouble()];
    final (px, py, pvx, pvy) = (puck[0], puck[1], puck[2], puck[3]);
    final myTeam = state['myTeam'];

    // A little drift in where it thinks things are, redrawn every so often.
    if (t - _wobbleAt > 0.25) {
      _wobbleAt = t;
      _wobble = _Vec(
        (random.nextDouble() - 0.5) * 2 * _noise,
        (random.nextDouble() - 0.5) * 2 * _noise,
      );
    }

    final defendY = y1 - 0.06;
    var target = _Vec(0.5 + (px - 0.5) * 0.4, defendY);

    final live = state['phase'] == 'play';
    if (live) {
      final speed = sqrt(pvx * pvx + pvy * pvy);
      final reachable = py >= y0 - 0.15 && py <= y1 + 0.02;
      final canHit = reachable && speed < _hitBelow;
      final incoming = pvy > 0.2;

      if (canHit) {
        target = _strike(
          state,
          me,
          myTeam,
          mallets,
          _Vec(mx, my),
          _Vec(px, py),
          mr + pr,
          (x0, x1, y0, y1),
        );
      } else if (incoming) {
        // Meet the puck on the line it is travelling, off the walls and all.
        final steps = max(0, (defendY - py) / pvy);
        final x =
            difficulty == Difficulty.easy ? px : _bounced(px + pvx * steps, pr);
        target = _Vec(x, defendY);
      }
    }

    final aim = _Vec(
      (target.dx + _wobble.dx).clamp(x0, x1),
      (target.dy + _wobble.dy).clamp(y0, y1),
    );
    final last = _sent;
    if (last != null && (aim - last).distance < 0.012) return null;
    _sent = aim;
    return {'type': 'move', 'x': aim.dx, 'y': aim.dy};
  }

  /// [x] folded back into the table as if the puck bounced off the side walls.
  double _bounced(double x, double pr) {
    final lo = pr, hi = 1 - pr, span = hi - lo;
    var v = (x - lo) % (2 * span);
    if (v < 0) v += 2 * span;
    return lo + (v > span ? 2 * span - v : v);
  }

  /// Where to put the mallet to hit the puck towards the other goal: round
  /// the back of it first, then straight through it.
  _Vec _strike(
    Map<String, dynamic> state,
    String me,
    Object? myTeam,
    List<Map> mallets,
    _Vec mallet,
    _Vec puck,
    double touch,
    (double, double, double, double) zone,
  ) {
    // The other goal is at the top; aim at the corner its keeper isn't near.
    var aimX = 0.5;
    if (difficulty != Difficulty.easy) {
      final keepers = [
        for (final m in mallets)
          if (m['team'] != myTeam) (m['p'] as List).first as num,
      ];
      if (keepers.isNotEmpty) {
        final keeperX = keepers.first.toDouble();
        aimX = keeperX < 0.5 ? 0.62 : 0.38;
      }
    }
    aimX += (random.nextDouble() - 0.5) * 2 * _noise;
    final aim = _Vec(aimX, 0.02);
    final toward = aim - puck;
    final dir = toward / toward.distance;

    // Behind the puck, on the far side from where it is going.
    final behind = puck - dir * (touch + 0.03);
    final alongBack =
        (mallet - puck).dx * -dir.dx + (mallet - puck).dy * -dir.dy;
    if (alongBack > touch * 0.8) {
      // Already behind it: go through it.
      return puck + dir * 0.12;
    }
    // Not behind yet: swing wide round the side the mallet is already on.
    final perp = _Vec(-dir.dy, dir.dx);
    final side =
        ((mallet - puck).dx * perp.dx + (mallet - puck).dy * perp.dy) >= 0
            ? 1.0
            : -1.0;
    return behind + perp * side * (touch + 0.07) - dir * 0.04;
  }
}

/// A point or a step on the table (the game package has no Flutter, so no
/// `Offset`).
class _Vec {
  const _Vec(this.dx, this.dy);

  static const zero = _Vec(0, 0);

  final double dx, dy;

  double get distance => sqrt(dx * dx + dy * dy);

  _Vec operator +(_Vec o) => _Vec(dx + o.dx, dy + o.dy);
  _Vec operator -(_Vec o) => _Vec(dx - o.dx, dy - o.dy);
  _Vec operator *(double k) => _Vec(dx * k, dy * k);
  _Vec operator /(double k) => _Vec(dx / k, dy / k);
}
