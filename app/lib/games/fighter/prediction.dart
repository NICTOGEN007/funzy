import 'dart:math' as math;

import 'package:funzy_games/funzy_games.dart';

/// Guesses what the host is about to do with the local player's own input, so
/// your fighter reacts at once instead of a round trip later (which, over the
/// internet, is your ping). It only covers movement, crouch/block poses, jumps
/// and the start of an attack. Hits, damage and blocks stay the host's call, and
/// every frame the drawn fighter is eased back toward the host's version, so a
/// wrong guess corrects itself within a moment.
abstract final class LocalPrediction {
  /// The states in which the host lets the held keys steer you.
  static bool isFree(String state) =>
      const {'idle', 'walk', 'crouch', 'block'}.contains(state);

  /// How strongly the drawn fighter is pulled back to the host's position.
  static const pull = 8.0;

  /// A guess is shown for at most this long before the host's word is final.
  static const maxLead = 0.25;

  /// Ground speed (signed, units per second) for what is held.
  static double velocity({
    required bool left,
    required bool right,
    required bool crouchOrBlock,
    required int face,
    double speed = 1,
  }) {
    final dir = (right ? 1 : 0) - (left ? 1 : 0);
    if (dir == 0 || crouchOrBlock) return 0;
    final base = dir == face
        ? FighterTuning.walkForward
        : FighterTuning.walkBack;
    return dir * base * speed;
  }

  /// One frame of the local fighter's drawn x: carried along at the predicted
  /// speed, pulled toward the host's [authoritative] x, kept inside the arena
  /// and (on the ground) out of the opponent.
  static double advance({
    required double drawn,
    required double authoritative,
    required double velocity,
    required double dt,
    double? opponentX,
    bool opponentOnGround = true,
  }) {
    var x = drawn + velocity * dt;
    x += (authoritative - x) * (1 - math.exp(-dt * pull));
    if (opponentX != null && opponentOnGround) {
      // Stay on the side of the opponent the host has us on.
      if (authoritative <= opponentX) {
        x = math.min(x, opponentX - FighterTuning.minGap);
      } else {
        x = math.max(x, opponentX + FighterTuning.minGap);
      }
    }
    return x.clamp(
      FighterStage.bodyHalf,
      FighterStage.width - FighterStage.bodyHalf,
    );
  }

  /// The pose state to show for the held keys while the host is in [auth]
  /// (null: nothing to predict, use the host's).
  static String? poseState({
    required String auth,
    required bool left,
    required bool right,
    required bool down,
    required bool block,
  }) {
    if (!isFree(auth)) return null;
    if (block) return 'block';
    if (down) return 'crouch';
    if (left != right) return 'walk';
    return 'idle';
  }

  /// The move a button would start from standing, or null when it is not an
  /// attack (or the special can't be afforded).
  static String? moveFor(
    String button, {
    required bool down,
    required FighterStyle style,
    required double meter,
  }) => switch (button) {
    'punch' => down ? 'uppercut' : 'jab',
    'kick' => down ? 'sweep' : 'kick',
    'grab' => 'throw',
    'special' when meter >= style.specialCost => style.special,
    _ => null,
  };

  /// Height of a jump [t] seconds after take-off.
  static double jumpHeight(double t, {double jump = 1}) => math.max(
    0,
    FighterTuning.jumpSpeed * jump * t - 0.5 * FighterTuning.gravity * t * t,
  );
}
