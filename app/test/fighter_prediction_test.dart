import 'package:flutter_test/flutter_test.dart';
import 'package:funzy/games/fighter/prediction.dart';
import 'package:funzy_games/funzy_games.dart';

void main() {
  group('velocity', () {
    test('forward is faster than backing off; both follow the style', () {
      final fwd = LocalPrediction.velocity(
        left: false,
        right: true,
        crouchOrBlock: false,
        face: 1,
      );
      final back = LocalPrediction.velocity(
        left: true,
        right: false,
        crouchOrBlock: false,
        face: 1,
      );
      expect(fwd, FighterTuning.walkForward);
      expect(back, -FighterTuning.walkBack);
      expect(
        LocalPrediction.velocity(
          left: false,
          right: true,
          crouchOrBlock: false,
          face: 1,
          speed: 1.2,
        ),
        closeTo(FighterTuning.walkForward * 1.2, 1e-9),
      );
    });

    test('facing left flips which way is forward', () {
      expect(
        LocalPrediction.velocity(
          left: true,
          right: false,
          crouchOrBlock: false,
          face: -1,
        ),
        -FighterTuning.walkForward,
      );
    });

    test('crouching, blocking, both or neither directions: no movement', () {
      expect(
        LocalPrediction.velocity(
          left: false,
          right: true,
          crouchOrBlock: true,
          face: 1,
        ),
        0,
      );
      expect(
        LocalPrediction.velocity(
          left: true,
          right: true,
          crouchOrBlock: false,
          face: 1,
        ),
        0,
      );
      expect(
        LocalPrediction.velocity(
          left: false,
          right: false,
          crouchOrBlock: false,
          face: 1,
        ),
        0,
      );
    });
  });

  group('advance', () {
    double run(
      double seconds, {
      required double Function(double t) authAt,
      required double Function(double t) velAt,
      double start = 1.0,
    }) {
      var x = start;
      const dt = 1 / 60;
      for (var t = 0.0; t < seconds; t += dt) {
        x = LocalPrediction.advance(
          drawn: x,
          authoritative: authAt(t),
          velocity: velAt(t),
          dt: dt,
        );
      }
      return x;
    }

    test('you start moving immediately, before the host has moved at all', () {
      // The host only reacts after 150 ms; the drawn fighter must not wait.
      final x = run(
        0.1,
        authAt: (_) => 1.0,
        velAt: (_) => FighterTuning.walkForward,
      );
      expect(x, greaterThan(1.05));
    });

    test('and ends up where the host says once it has caught up', () {
      // The host starts walking 150 ms late; after a couple of seconds the
      // drawn fighter is within a hair of it.
      double auth(double t) => t < 0.15 ? 0.3 : 0.3 + (t - 0.15) * 0.95;
      final x = run(2.0, authAt: auth, velAt: (_) => FighterTuning.walkForward);
      expect(x, closeTo(auth(2.0), 0.03));
    });

    test('a wrong guess (the host never let you move) is corrected', () {
      final x = run(1.0, authAt: (_) => 1.0, velAt: (t) => t < 0.2 ? 0.95 : 0);
      expect(x, closeTo(1.0, 0.01));
    });

    test('never leaves the arena', () {
      final right = run(3, authAt: (_) => 2.29, velAt: (_) => 0.95, start: 2.2);
      expect(
        right,
        lessThanOrEqualTo(FighterStage.width - FighterStage.bodyHalf),
      );
      final left = run(3, authAt: (_) => 0.11, velAt: (_) => -0.95, start: 0.3);
      expect(left, greaterThanOrEqualTo(FighterStage.bodyHalf));
    });

    test('cannot walk through a grounded opponent', () {
      var x = 1.0;
      for (var i = 0; i < 180; i++) {
        x = LocalPrediction.advance(
          drawn: x,
          authoritative: 1.0,
          velocity: 0.95,
          dt: 1 / 60,
          opponentX: 1.4,
        );
      }
      expect(x, lessThanOrEqualTo(1.4 - FighterTuning.minGap + 1e-9));
    });

    test('but can pass one who is in the air', () {
      var x = 1.0;
      for (var i = 0; i < 120; i++) {
        x = LocalPrediction.advance(
          drawn: x,
          authoritative: x,
          velocity: 0.95,
          dt: 1 / 60,
          opponentX: 1.2,
          opponentOnGround: false,
        );
      }
      expect(x, greaterThan(1.5));
    });
  });

  test(
    'the pose follows the held keys while you are free, not while stunned',
    () {
      String? pose(
        String auth, {
        bool l = false,
        bool r = false,
        bool d = false,
        bool b = false,
      }) => LocalPrediction.poseState(
        auth: auth,
        left: l,
        right: r,
        down: d,
        block: b,
      );
      expect(pose('idle', r: true), 'walk');
      expect(pose('walk'), 'idle', reason: 'released: stand at once');
      expect(pose('idle', d: true), 'crouch');
      expect(pose('idle', b: true, d: true), 'block');
      expect(pose('stun', r: true), isNull);
      expect(pose('attack', b: true), isNull);
      expect(pose('jump', d: true), isNull);
    },
  );

  test('buttons map to the move they would start', () {
    FighterStyle style(String id) => fighterStyles[fighterStyleIndex(id)];
    String? move(
      String b, {
      bool d = false,
      String s = 'blaze',
      double m = 0,
    }) => LocalPrediction.moveFor(b, down: d, style: style(s), meter: m);
    expect(move('punch'), 'jab');
    expect(move('punch', d: true), 'uppercut');
    expect(move('kick'), 'kick');
    expect(move('kick', d: true), 'sweep');
    expect(move('grab'), 'throw');
    expect(move('jump'), isNull);
    expect(move('special', m: 49), isNull, reason: 'not enough meter');
    expect(move('special', m: 50), 'fireball');
    expect(move('special', s: 'shade', m: 40), 'shadowStrike');
    expect(move('special', s: 'volt', m: 35), 'bolt');
  });

  test('a predicted jump matches the host: up, then back to the floor', () {
    expect(LocalPrediction.jumpHeight(0), 0);
    expect(LocalPrediction.jumpHeight(0.1), greaterThan(0.2));
    expect(
      LocalPrediction.jumpHeight(0.3),
      closeTo(0.47, 0.02),
      reason: 'apex',
    );
    expect(LocalPrediction.jumpHeight(0.7), 0);
    expect(
      LocalPrediction.jumpHeight(0.3, jump: 1.1),
      greaterThan(LocalPrediction.jumpHeight(0.3)),
    );
  });
}
