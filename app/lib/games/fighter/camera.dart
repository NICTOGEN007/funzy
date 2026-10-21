import 'dart:math' as math;

import 'package:funzy_games/funzy_games.dart';

/// Follows the fight so the fighters stay big on a small screen: it zooms in
/// as they close the distance and rises when one jumps, but never shows
/// beyond the arena walls sideways and never loses a fighter off the top.
///
/// Everything is in world units (see [FighterStage]); [visW] is how much of
/// the arena's width fits across the screen and [lift] how far the camera has
/// risen above the floor.
class FighterCamera {
  /// A standing fighter is this tall, and the head of a jumper is this much
  /// higher than the feet.
  static const fighterHeight = 0.62;

  /// Never zoom in past showing this much height: a standing fighter then
  /// fills at most about two thirds of the screen.
  static const minVisibleHeight = 0.95;

  /// Space kept between the fighters' sides and the edge of the picture.
  static const sidePadding = 0.55;

  /// The most the picture zooms in for a big moment (as a share of its width).
  static const maxPunch = 0.16;

  /// Share of the screen height the top bar (health, clock) may cover.
  static const topMargin = 0.2;

  /// Where the floor sits on the screen when the camera hasn't risen.
  static const groundFraction = 0.84;

  double cx = FighterStage.width / 2;
  double visW = FighterStage.width;
  double lift = 0;

  /// World x at the left edge of the screen.
  double get left => cx - visW / 2;

  /// The framing for fighters standing at [feet] on a screen of [aspect]
  /// (width over height), as `(centre x, visible width, lift)`.
  static (double, double, double) frame(
    List<({double x, double y})> feet,
    double aspect,
  ) {
    if (feet.isEmpty) return (FighterStage.width / 2, FighterStage.width, 0);
    final minX = feet.map((f) => f.x).reduce(math.min);
    final maxX = feet.map((f) => f.x).reduce(math.max);
    final minW = math.min(FighterStage.width, minVisibleHeight * aspect);
    final w = ((maxX - minX) + 2 * sidePadding).clamp(minW, FighterStage.width);
    final c = ((minX + maxX) / 2).clamp(w / 2, FighterStage.width - w / 2);
    final visibleH = w / aspect;
    // The screen's top edge is [groundFraction] of the height above the floor
    // plus [lift]; the highest head must stay below the top margin.
    final top = feet.map((f) => f.y + fighterHeight).reduce(math.max);
    final lift = math.max(0.0, top - (groundFraction - topMargin) * visibleH);
    return (c, w, lift);
  }

  /// Eases toward the framing for [feet]. [snap] jumps straight there.
  void update(
    List<({double x, double y})> feet,
    double aspect,
    double dt, {
    bool snap = false,
    double punch = 0,
    double? focus,
  }) {
    var (c, w, l) = frame(feet, aspect);
    if (punch > 0) {
      // A quick push in toward [focus] for a big moment (a parry, a knockout).
      w = math.max(w * (1 - maxPunch * punch), 0.8 * minVisibleHeight * aspect);
      if (focus != null) c += (focus - c) * 0.5 * punch;
      c = c.clamp(w / 2, FighterStage.width - w / 2);
    }
    final k = snap ? 1.0 : 1 - math.exp(-dt * 5);
    final kl = snap ? 1.0 : 1 - math.exp(-dt * 9);
    visW += (w - visW) * k;
    cx += (c - cx) * k;
    lift += (l - lift) * kl;
    // Easing the width can leave the picture hanging past a wall.
    cx = cx.clamp(visW / 2, FighterStage.width - visW / 2);
  }
}
