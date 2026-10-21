import 'dart:math';

import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';
import 'package:test/test.dart';

const _h = HockeyTable.height;

List<PlayerInfo> _players(int n) => [
      for (var i = 1; i <= n; i++) PlayerInfo(id: 'p$i', name: 'P$i'),
    ];

HockeyLogic _game(int n, {Map<String, dynamic> options = const {}}) =>
    HockeyLogic(_players(n), 1, options);

/// Advances the simulation in 30 Hz ticks, like the host's loop.
void _run(HockeyLogic g, double seconds) {
  final ticks = (seconds * 30).round();
  for (var i = 0; i < ticks; i++) {
    g.tick(const Duration(microseconds: 33333));
  }
}

HockeyLogic _playing(int n, {Map<String, dynamic> options = const {}}) {
  final g = _game(n, options: options);
  _run(g, 3.2);
  expect(g.phase, 'play');
  return g;
}

void _move(HockeyLogic g, String id, double x, double y) =>
    g.onAction(id, {'type': 'move', 'x': x, 'y': y});

Map<String, dynamic> _mallet(Map<String, dynamic> state, String id) =>
    (state['mallets'] as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((m) => m['id'] == id);

void main() {
  group('seats', () {
    test('default to join order', () {
      expect(HockeySeats.resolve(['a', 'b', 'c', 'd'], null).ids,
          ['a', 'b', 'c', 'd']);
    });

    test('ignore strangers and repeats, and seat anyone missing', () {
      final s =
          HockeySeats.resolve(['a', 'b', 'c', 'd'], ['d', 'zed', 'd', 'a']);
      expect(s.ids, ['d', 'a', 'b', 'c']);
    });

    test('teams and roles follow the seat order', () {
      const doubles = HockeySeats(['a', 'b', 'c', 'd']);
      expect([for (var i = 0; i < 4; i++) doubles.teamOf(i)], [0, 0, 1, 1]);
      expect([for (var i = 0; i < 4; i++) doubles.isDefender(i)],
          [true, false, true, false]);
      const single = HockeySeats(['a', 'b']);
      expect([single.teamOf(0), single.teamOf(1)], [0, 1]);
      expect(single.isDefender(0), isFalse);
      expect(doubles.swapped(1, 2), ['a', 'c', 'b', 'd']);
    });
  });

  test('only two or four players can start a match', () {
    const def = GlowHockey();
    expect([for (var n = 1; n <= 5; n++) def.acceptsPlayerCount(n)],
        [false, true, false, true, false]);
    expect(def.playerCountHint, '2 or 4 players');
    expect(def.syncMode, SyncMode.realtime);
  });

  group('collision events (sparks and sounds on the screens)', () {
    List<Map> events(HockeyLogic g, String id, String kind) =>
        (g.stateFor(id)['events'] as List)
            .cast<Map>()
            .where((e) => e['k'] == kind)
            .toList();

    test('a rail hit says where: the side rail, at the puck\'s height', () {
      final g = _playing(2);
      g.launchPuck(0.3, 0.9, vx: -2, vy: 0);
      _run(g, 0.3);
      final e = events(g, 'p1', 'wall');
      expect(e, hasLength(1));
      expect(e.single['x'], closeTo(0, 0.001));
      expect(e.single['y'], closeTo(0.9, 0.05));
      expect(e.single['v'], greaterThan(0.1));
      // Team 1 sees the table turned round: the same hit is on the right.
      final other = events(g, 'p2', 'wall').single;
      expect(other['x'], closeTo(1, 0.001));
      expect(other['y'], closeTo(_h - e.single['y'], 0.001));
    });

    test('an end rail hit is on the end line', () {
      final g = _playing(2);
      g.launchPuck(0.15, 0.3, vx: 0, vy: -2);
      _run(g, 0.3);
      final e = events(g, 'p1', 'wall').single;
      expect(e['x'], closeTo(0.15, 0.05));
      expect(e['y'], closeTo(0, 0.001));
    });

    test('a goal post is its own kind of hit, at the post', () {
      final g = _playing(2);
      // Just inside the left post of the top goal, heading straight at it.
      g.launchPuck(0.32, 0.25, vx: 0, vy: -2.5);
      _run(g, 0.3);
      expect(events(g, 'p1', 'wall'), isEmpty);
      final e = events(g, 'p1', 'post').single;
      expect(e['x'], closeTo(0.31, 0.001));
      expect(e['y'], closeTo(0, 0.001));
    });

    test('a mallet hit is on the mallet\'s rim, tagged with its team', () {
      final g = _playing(2);
      // Team 0's mallet starts at (0.5, h - 0.25); drop the puck on it.
      g.launchPuck(0.5, _h - 0.65, vx: 0, vy: 1.5);
      _run(g, 0.5);
      final e = events(g, 'p1', 'hit').first;
      expect(e['team'], 0);
      expect(e['x'], closeTo(0.5, 0.03));
      expect(e['y'], closeTo(_h - 0.25 - 0.065, 0.03));
    });

    test('a goal says which end, in each player\'s own view', () {
      final g = _playing(2);
      g.launchPuck(0.38, 0.3, vx: 0, vy: -3); // past the mallet in the middle
      _run(g, 0.5);
      final mine = events(g, 'p1', 'goal').single;
      expect(mine['team'], 0);
      expect(mine['x'], closeTo(0.38, 0.02));
      expect(mine['y'], closeTo(0, 0.001));
      final theirs = events(g, 'p2', 'goal').single;
      expect(theirs['x'], closeTo(0.62, 0.02));
      expect(theirs['y'], closeTo(_h, 0.001));
    });

    test('slamming a mallet into the edge of its area gives one bump', () {
      final g = _playing(2);
      _move(g, 'p1', 0.0, _h - 0.25); // far left: the mallet hits its limit
      _run(g, 0.6);
      final bumps = events(g, 'p1', 'bump');
      expect(bumps, hasLength(1));
      expect(bumps.single['team'], 0);
      expect(bumps.single['v'], greaterThan(0.5));
      expect(bumps.single['x'], closeTo(0.065, 0.01));
      // Still pressed against the edge: no repeats.
      _run(g, 0.5);
      expect(events(g, 'p1', 'bump'), hasLength(1));
    });

    test('a mallet at rest makes no sound', () {
      final g = _playing(2);
      _run(g, 2);
      expect(events(g, 'p1', 'bump'), isEmpty);
    });

    test('team-mates colliding in doubles bump each other', () {
      final g = _playing(4);
      // p1 (defender) and p2 (attacker) both head for the same spot where
      // their zones overlap.
      _move(g, 'p1', 0.5, _h * 0.75);
      _move(g, 'p2', 0.5, _h * 0.75);
      _run(g, 1.0);
      final bumps = events(g, 'p1', 'bump');
      expect(bumps, isNotEmpty);
      expect(bumps.first['team'], 0);
    });
  });

  group('rules', () {
    test('starts with a countdown, then play', () {
      final g = _game(2);
      expect(g.phase, 'countdown');
      expect(g.stateFor('p1')['left'], closeTo(3, 0.01));
      _run(g, 1.5);
      expect(g.phase, 'countdown');
      _run(g, 1.8);
      expect(g.phase, 'play');
    });

    test('the puck waits still during the countdown', () {
      final g = _game(2);
      final before = g.puck;
      _run(g, 1);
      expect((g.puck.x, g.puck.y), (before.x, before.y));
    });

    test('a puck bounces off the side wall and loses a little speed', () {
      final g = _playing(2);
      g.launchPuck(0.9, _h / 2, vx: 2, vy: 0);
      _run(g, 0.3);
      expect(g.puck.vx, lessThan(0));
      expect(g.puck.vx.abs(), lessThan(2));
      expect(g.puck.x, lessThanOrEqualTo(1 - HockeyTable.puckRadius));
    });

    test('a puck bounces off the end wall beside the goal', () {
      final g = _playing(2);
      g.launchPuck(0.1, 0.3, vx: 0, vy: -2);
      _run(g, 0.4);
      expect(g.puck.vy, greaterThan(0));
      expect(g.score, [0, 0]);
    });

    test('a swinging mallet adds its speed to the puck', () {
      // Puck rolling slowly onto a parked mallet just bounces back.
      final parked = _playing(2);
      parked.launchPuck(0.5, _h - 0.6, vx: 0, vy: 1);
      _run(parked, 0.6);
      expect(parked.puck.vy, lessThan(0));
      expect(parked.puck.vy.abs(), lessThan(1));

      // The same puck at rest, struck by a mallet on the move, flies off.
      final swung = _playing(2);
      swung.launchPuck(0.5, _h - 0.5);
      _move(swung, 'p1', 0.5, _h - 0.9);
      _run(swung, 0.15);
      expect(swung.puck.vy, lessThan(-1.5));
    });

    test('the fastest puck cannot tunnel through a mallet', () {
      final g = _playing(2);
      // Mallet parked in the goal mouth, puck fired straight at it.
      g.launchPuck(0.5, _h / 2 + 0.4, vx: 0, vy: 9); // capped on first tick
      _move(g, 'p1', 0.5, _h - 0.3);
      for (var i = 0; i < 90; i++) {
        _run(g, 1 / 30);
        if (g.puck.vy < 0) break;
      }
      expect(g.puck.vy, lessThan(0), reason: 'bounced back, not through');
      expect(g.score, [0, 0]);
    });

    test('the puck is capped at its top speed', () {
      final g = _playing(2);
      g.launchPuck(0.5, _h / 2, vx: 20, vy: 20);
      _run(g, 1 / 30);
      final p = g.puck;
      expect(p.vx * p.vx + p.vy * p.vy, lessThan(3.5 * 3.5));
    });

    test('a puck into the top goal scores for team 0 and serves to team 1', () {
      final g = _playing(2);
      g.launchPuck(0.38, 0.3, vx: 0, vy: -3);
      _run(g, 0.5);
      expect(g.score, [1, 0]);
      expect(g.phase, 'goal');
      final events = (g.stateFor('p1')['events'] as List).cast<Map>();
      expect(events.where((e) => e['k'] == 'goal'), hasLength(1));

      _run(g, 1.7); // goal pause
      expect(g.phase, 'countdown');
      // Team 1 conceded, so the puck is on their (top) half.
      expect(g.puck.y, lessThan(_h / 2));
      _run(g, 1.2);
      expect(g.phase, 'play');
    });

    test('a puck into the bottom goal scores for team 1', () {
      final g = _playing(2);
      g.launchPuck(0.38, _h - 0.3, vx: 0, vy: 3);
      _run(g, 0.5);
      expect(g.score, [0, 1]);
      _run(g, 1.7);
      expect(g.puck.y, greaterThan(_h / 2));
    });

    test('the goal posts deflect a puck that clips them', () {
      final g = _playing(2);
      final edge = 0.5 - HockeyTable.goalWidth(false) / 2;
      // Heading for the wall just outside the post.
      g.launchPuck(edge - 0.02, 0.4, vx: 0, vy: -2);
      _run(g, 0.4);
      expect(g.score, [0, 0]);
      expect(g.puck.vy, greaterThan(0));
    });

    test('first to the target ends the match with the winning team', () {
      final g = _playing(2, options: {'pointsToWin': 2});
      expect(g.target, 2);
      for (var i = 0; i < 2; i++) {
        _run(g, 0.1);
        g.launchPuck(0.38, 0.3, vx: 0, vy: -3);
        _run(g, 0.5);
        if (i == 0) _run(g, 3); // pause and countdown
      }
      expect(g.score, [2, 0]);
      expect(g.result!.winners, ['p1']);
      expect(g.result!.reason, 'score');
      expect(g.phase, 'over');
    });

    test('a bad target falls back to the default', () {
      expect(_game(2, options: {'pointsToWin': 0}).target, 7);
      expect(_game(2, options: {'pointsToWin': 'x'}).target, 7);
      expect(_game(2, options: {'pointsToWin': 10}).target, 10);
    });

    test('a puck nobody can move gets served again', () {
      final g = _playing(2);
      g.launchPuck(0.5, _h * 0.7);
      _run(g, 7.5);
      expect(g.phase, anyOf('countdown', 'play'));
      final s = g.stateFor('p1');
      expect(s['phase'] == 'countdown' || s['phase'] == 'play', isTrue);
      expect(g.puck.y, isNot(closeTo(_h * 0.7, 0.01)));
    });
  });

  group('mallets', () {
    test('move towards the finger no faster than the speed limit', () {
      final g = _playing(2);
      _move(g, 'p1', 0.5, _h - 0.25);
      _run(g, 0.2);
      final from = _mallet(g.stateFor('p1'), 'p1')['p'] as List;
      _move(g, 'p1', 0.1, _h * 0.55);
      _run(g, 0.1);
      final to = _mallet(g.stateFor('p1'), 'p1')['p'] as List;
      final moved = sqrt(pow(to[0] - from[0], 2) + pow(to[1] - from[1], 2));
      expect(moved, inInclusiveRange(0.3, 0.46)); // 0.1 s at 4.2 units/s
    });

    test('stay in their own half', () {
      final g = _playing(2);
      _move(g, 'p1', 0.5, 0.2); // into the opponent's half
      _run(g, 3);
      final p = _mallet(g.stateFor('p1'), 'p1')['p'] as List;
      expect(p[1], greaterThanOrEqualTo(_h / 2));
      _move(g, 'p2', 0.5, 0.2);
      expect(_mallet(g.stateFor('p2'), 'p2')['p'][1], greaterThan(_h / 2),
          reason: 'p2 sees their own half at the bottom too');
    });

    test('reject nonsense input', () {
      final g = _playing(2);
      expect(() => g.onAction('p1', {'type': 'dance'}),
          throwsA(isA<InvalidActionException>()));
      expect(() => g.onAction('p1', {'type': 'move', 'x': 'a', 'y': 1}),
          throwsA(isA<InvalidActionException>()));
      expect(() => g.onAction('p1', {'type': 'move', 'x': double.nan, 'y': 1}),
          throwsA(isA<InvalidActionException>()));
      expect(() => g.onAction('ghost', {'type': 'move', 'x': 0, 'y': 1}),
          throwsA(isA<InvalidActionException>()));
    });

    test('a mallet pinning the puck against the wall does not tunnel it', () {
      final g = _playing(2);
      g.launchPuck(0.5, _h - 0.5);
      _move(g, 'p1', 0.5, _h - 0.5);
      // Squeeze the puck into the bottom-side wall area.
      g.launchPuck(0.97, _h - 0.5);
      _move(g, 'p1', 1.0, _h - 0.5);
      _run(g, 1);
      final p = g.puck;
      expect(p.x, lessThanOrEqualTo(1 - HockeyTable.puckRadius + 1e-9));
    });
  });

  group('views', () {
    test('each player sees their own goal at the bottom', () {
      final g = _game(2);
      final a = _mallet(g.stateFor('p1'), 'p1')['p'] as List;
      final b = _mallet(g.stateFor('p2'), 'p2')['p'] as List;
      expect(a[1], greaterThan(_h / 2));
      expect(b[1], greaterThan(_h / 2));
      // The same puck sits on opposite sides for the two views.
      final pa = g.stateFor('p1')['puck'] as List;
      final pb = g.stateFor('p2')['puck'] as List;
      expect(pa[1] + pb[1], closeTo(_h, 0.001));
      expect(pa[0] + pb[0], closeTo(1, 0.001));
    });

    test('team and score stay global', () {
      final g = _playing(2);
      g.launchPuck(0.38, 0.3, vx: 0, vy: -3);
      _run(g, 0.5);
      expect(g.stateFor('p1')['score'], [1, 0]);
      expect(g.stateFor('p2')['score'], [1, 0]);
      expect(g.stateFor('p1')['myTeam'], 0);
      expect(g.stateFor('p2')['myTeam'], 1);
    });

    test('a finger move in the view lands in the right place on the table', () {
      final g = _playing(2);
      _move(g, 'p2', 0.2, _h - 0.3); // p2's view: bottom-left
      _run(g, 3);
      final p = _mallet(g.stateFor('p2'), 'p2')['p'] as List;
      expect(p[0], closeTo(0.2, 0.01));
      expect(p[1], closeTo(_h - 0.3, 0.01));
      // The other player sees it rotated: top-right.
      final seen = _mallet(g.stateFor('p1'), 'p2')['p'] as List;
      expect(seen[0], closeTo(0.8, 0.01));
      expect(seen[1], closeTo(0.3, 0.01));
    });

    test('each player is told their own zone in their own view', () {
      final g = _game(4);
      final defender = g.stateFor('p1')['zone'] as List;
      final attacker = g.stateFor('p2')['zone'] as List;
      expect(defender[2], closeTo(_h * 0.66, 0.001));
      expect(defender[3], closeTo(_h - 0.055, 0.001));
      expect(attacker[3], closeTo(_h * 0.84, 0.001));
      // Team 1 sees the same shape with their goal at the bottom.
      final other = g.stateFor('p3')['zone'] as List;
      expect(other[2], closeTo(_h * 0.66, 0.001));
      expect(other[3], closeTo(_h - 0.055, 0.001));
    });

    test('state is small enough to send 30 times a second', () {
      final g = _playing(4);
      expect(Envelope('snapshot', data: g.stateFor('p1')).encode().length,
          lessThan(900));
    });
  });

  group('doubles', () {
    test('four players make two teams of two', () {
      final g = _game(4);
      expect(g.doubles, isTrue);
      expect(g.stateFor('p1')['mallets'], hasLength(4));
      final teams = [
        for (final m in g.stateFor('p1')['mallets'] as List) m['team']
      ];
      expect(teams, [0, 0, 1, 1]);
    });

    test('the host can rearrange seats', () {
      final g = _game(4, options: {
        'seats': ['p1', 'p3', 'p2', 'p4']
      });
      final teams = {
        for (final m in g.stateFor('p1')['mallets'] as List) m['id']: m['team']
      };
      expect(teams, {'p1': 0, 'p3': 0, 'p2': 1, 'p4': 1});
    });

    test('defender and attacker keep to their zones', () {
      final g = _playing(4);
      _move(g, 'p1', 0.5, _h / 2 + 0.1); // defender wants to push up
      _move(g, 'p2', 0.5, _h - 0.1); // attacker wants to drop back
      _run(g, 4);
      final d = _mallet(g.stateFor('p1'), 'p1')['p'] as List;
      final a = _mallet(g.stateFor('p1'), 'p2')['p'] as List;
      expect(d[1], greaterThanOrEqualTo(_h * 0.66 - 1e-6));
      expect(a[1], lessThanOrEqualTo(_h * 0.84 + 1e-6));
      expect(a[1], greaterThan(_h / 2));
    });

    test('teammates cannot sit on top of each other', () {
      final g = _playing(4);
      _move(g, 'p1', 0.5, _h * 0.75);
      _move(g, 'p2', 0.5, _h * 0.75);
      _run(g, 3);
      final d = _mallet(g.stateFor('p1'), 'p1')['p'] as List;
      final a = _mallet(g.stateFor('p1'), 'p2')['p'] as List;
      final dist =
          ((d[0] - a[0]) * (d[0] - a[0]) + (d[1] - a[1]) * (d[1] - a[1]));
      final min = 2 * HockeyTable.malletRadius(true);
      expect(dist, greaterThanOrEqualTo(min * min * 0.95));
    });

    test('goals are wider than in 1v1', () {
      expect(HockeyTable.goalWidth(true),
          greaterThan(HockeyTable.goalWidth(false)));
      expect(HockeyTable.malletRadius(true),
          lessThan(HockeyTable.malletRadius(false)));
    });

    test('a lone survivor gets the whole half', () {
      final g = _playing(4);
      g.onPlayerLeft('p1'); // the defender goes
      expect(g.result, isNull);
      _move(g, 'p2', 0.5, _h - 0.1);
      _run(g, 4);
      final a = _mallet(g.stateFor('p2'), 'p2')['p'] as List;
      expect(a[1], greaterThan(_h * 0.84), reason: 'can now defend too');
    });

    test('a team with nobody left forfeits to the other', () {
      final g = _playing(4);
      g.onPlayerLeft('p3');
      expect(g.result, isNull);
      g.onPlayerLeft('p4');
      expect(g.result!.winners, ['p1', 'p2']);
      expect(g.result!.reason, 'opponent_left');
    });

    test('in 1v1 the player who stays wins', () {
      final g = _playing(2);
      g.onPlayerLeft('p1');
      expect(g.result!.winners, ['p2']);
    });
  });
}
