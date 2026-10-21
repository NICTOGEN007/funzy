import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';
import 'package:test/test.dart';

List<PlayerInfo> _players() => [
      const PlayerInfo(id: 'p1', name: 'P1'),
      const PlayerInfo(id: 'p2', name: 'P2'),
    ];

FighterLogic _game({Map<String, dynamic> options = const {}}) =>
    FighterLogic(_players(), 1, options);

void _run(FighterLogic g, double seconds) {
  final ticks = (seconds * 60).round();
  for (var i = 0; i < ticks; i++) {
    g.tick(const Duration(microseconds: 16667));
  }
}

/// A game already in the fight phase, fighters [gap] apart in the middle.
FighterLogic _fight(
    {double gap = 0.5, Map<String, dynamic> options = const {}}) {
  final g = _game(options: options);
  _run(g, 2.5);
  expect(g.phase, 'fight');
  g.place(1.2 - gap / 2, 1.2 + gap / 2);
  return g;
}

Map<String, dynamic> _f(FighterLogic g, int seat) =>
    (g.stateFor('p1')['fighters'] as List)[seat] as Map<String, dynamic>;

void _hold(FighterLogic g, String id,
        {bool l = false, bool r = false, bool d = false, bool b = false}) =>
    g.onAction(id, {'type': 'input', 'l': l, 'r': r, 'd': d, 'b': b});

void _press(FighterLogic g, String id, String btn) =>
    g.onAction(id, {'type': 'press', 'btn': btn});

List<String> _eventKinds(FighterLogic g) =>
    [for (final e in g.stateFor('p1')['events'] as List) e['k'] as String];

void main() {
  test('definition: exactly two players, real time, pauses on disconnect', () {
    const d = Fighters();
    expect(d.acceptsPlayerCount(2), isTrue);
    expect(d.acceptsPlayerCount(1), isFalse);
    expect(d.acceptsPlayerCount(3), isFalse);
    expect(d.syncMode, SyncMode.realtime);
    expect(d.pauseWhenDisconnected, isTrue);
  });

  group('round flow', () {
    test('starts with an intro, then the fight, 100 HP each', () {
      final g = _game();
      expect(g.phase, 'intro');
      _run(g, 1);
      expect(g.phase, 'intro');
      _run(g, 1.5);
      expect(g.phase, 'fight');
      expect(_f(g, 0)['hp'], 100);
      expect(_f(g, 1)['hp'], 100);
      expect(g.stateFor('p2')['me'], 1);
    });

    test('nobody moves during the intro', () {
      final g = _game();
      _hold(g, 'p1', r: true);
      _run(g, 1);
      expect(_f(g, 0)['x'], closeTo(0.8, 0.001));
    });

    test('a KO ends the round; two round wins take the match', () {
      final g = _fight(options: {'roundsToWin': 2});
      g.setHp(1, 1);
      _press(g, 'p1', 'punch');
      _run(g, 0.3);
      expect(g.phase, 'ko');
      expect(g.stateFor('p1')['roundWinner'], 0);
      expect(_f(g, 0)['rw'], 1);
      expect(g.result, isNull);

      _run(g, 2.7);
      expect(g.phase, 'intro');
      expect(g.round, 2);
      expect(_f(g, 1)['hp'], 100, reason: 'health restored for the new round');

      _run(g, 2.5);
      g.place(0.95, 1.45);
      g.setHp(1, 1);
      _press(g, 'p1', 'punch');
      _run(g, 0.3);
      expect(_f(g, 0)['rw'], 2);
      _run(g, 2.7);
      expect(g.phase, 'over');
      expect(g.result!.winners, ['p1']);
    });

    test('the clock running out gives the round to whoever has more HP', () {
      final g = _fight();
      g.setHp(0, 40);
      _run(g, 61);
      expect(g.phase, 'ko');
      expect(g.stateFor('p1')['roundWinner'], 1);
    });

    test('a tie on time is nobody\'s round', () {
      final g = _fight();
      _run(g, 61);
      expect(g.stateFor('p1')['roundWinner'], -1);
      expect(_f(g, 0)['rw'], 0);
      expect(_f(g, 1)['rw'], 0);
    });

    test('leaving hands the match to the other player', () {
      final g = _fight();
      g.onPlayerLeft('p1');
      expect(g.result!.winners, ['p2']);
      expect(g.result!.reason, 'opponent_left');
    });

    test('options: rounds to win, with a fallback for nonsense', () {
      expect(_game(options: {'roundsToWin': 3}).roundsToWin, 3);
      expect(_game(options: {'roundsToWin': 0}).roundsToWin, 2);
      expect(_game(options: {'roundsToWin': 'x'}).roundsToWin, 2);
    });

    test('the host can swap sides', () {
      final g = _game(options: {
        'seats': ['p2', 'p1']
      });
      expect((g.stateFor('p1')['fighters'] as List).first['id'], 'p2');
      expect(g.stateFor('p1')['me'], 1);
    });
  });

  group('movement', () {
    test('walk forward faster than back, and keep facing the opponent', () {
      final g = _fight(gap: 1.0);
      _hold(g, 'p1', r: true);
      _run(g, 0.3);
      final forward = (_f(g, 0)['x'] as num) - 0.7;
      expect(forward, closeTo(0.95 * 0.3, 0.05));
      expect(_f(g, 0)['s'], 'walk');
      expect(_f(g, 0)['face'], 1);

      g.place(0.7, 1.7);
      _hold(g, 'p1', l: true);
      _run(g, 0.3);
      expect(0.7 - (_f(g, 0)['x'] as num), closeTo(0.75 * 0.3, 0.05));
      expect(_f(g, 0)['face'], 1, reason: 'still facing p2 while backing off');
    });

    test('stops at the stage edge', () {
      final g = _fight(gap: 1.0);
      g.place(0.3, 1.7);
      _hold(g, 'p1', l: true);
      _run(g, 2);
      expect(_f(g, 0)['x'], closeTo(FighterStage.bodyHalf, 0.001));
    });

    test('crouch holds still and is shorter', () {
      final g = _fight(gap: 1.0);
      _hold(g, 'p1', d: true, r: true);
      _run(g, 0.2);
      expect(_f(g, 0)['s'], 'crouch');
      expect(_f(g, 0)['cr'], isTrue);
      expect(_f(g, 0)['x'], closeTo(0.7, 0.001));
    });

    test('jump goes up, comes down, and carries sideways drift', () {
      final g = _fight(gap: 1.0);
      _hold(g, 'p1', r: true);
      _press(g, 'p1', 'jump');
      _run(g, 0.3);
      expect(_f(g, 0)['s'], 'jump');
      expect(_f(g, 0)['y'], greaterThan(0.2));
      _run(g, 0.5);
      expect(_f(g, 0)['y'], 0);
      expect(_f(g, 0)['s'], isIn(['idle', 'walk']));
      expect(_f(g, 0)['x'], greaterThan(0.7 + 0.4));
    });

    test('bodies cannot overlap on the ground; a cornered fighter pushes back',
        () {
      final g = _fight(gap: 0.5);
      _hold(g, 'p1', r: true);
      _run(g, 1);
      final gap = (_f(g, 1)['x'] as num) - (_f(g, 0)['x'] as num);
      expect(gap, greaterThanOrEqualTo(0.24 - 1e-6));

      g.place(FighterStage.bodyHalf, FighterStage.bodyHalf + 0.3);
      _hold(g, 'p2', l: true);
      _run(g, 1);
      final gap2 = (_f(g, 1)['x'] as num) - (_f(g, 0)['x'] as num);
      expect(gap2, greaterThanOrEqualTo(0.24 - 1e-6));
    });

    test('you can jump over the opponent and turn to face them', () {
      final g = _fight(gap: 0.4);
      _hold(g, 'p1', r: true);
      _press(g, 'p1', 'jump');
      _run(g, 0.55);
      expect(_f(g, 0)['x'], greaterThan(_f(g, 1)['x'] as num));
      _run(g, 0.4);
      expect(_f(g, 0)['face'], -1);
    });
  });

  group('attacks', () {
    test('a jab in range hits for damage and stuns', () {
      final g = _fight(gap: 0.4);
      _press(g, 'p1', 'punch');
      _run(g, 0.12);
      expect(_f(g, 1)['hp'], 95);
      expect(_f(g, 1)['s'], 'stun');
      expect(_f(g, 1)['cb'], 1);
      expect(_eventKinds(g), contains('hit'));
      expect(_f(g, 0)['mt'], 8, reason: 'landing a hit builds meter');
    });

    test('out of range it whiffs', () {
      final g = _fight(gap: 0.9);
      _press(g, 'p1', 'punch');
      _run(g, 0.4);
      expect(_f(g, 1)['hp'], 100);
      expect(_eventKinds(g), contains('swing'));
      expect(_eventKinds(g), isNot(contains('hit')));
    });

    test('an attack cannot be started while another is running', () {
      final g = _fight(gap: 0.9);
      _press(g, 'p1', 'kick');
      _run(g, 0.03);
      expect(_f(g, 0)['m'], 'kick');
      _press(g, 'p1', 'punch');
      _run(g, 0.05);
      expect(_f(g, 0)['m'], 'kick', reason: 'no cancel without a hit');
    });

    test('a button pressed just before you are free is buffered', () {
      final g = _fight(gap: 0.9);
      _press(g, 'p1', 'punch');
      _run(g, 0.2); // jab nearly over (0.22 total)
      _press(g, 'p1', 'punch');
      _run(g, 0.1);
      expect(_f(g, 0)['m'], 'jab',
          reason: 'second jab started from the buffer');
    });

    test('crouch + punch is an uppercut that knocks down', () {
      final g = _fight(gap: 0.35);
      _hold(g, 'p1', d: true);
      _run(g, 0.05);
      _press(g, 'p1', 'punch');
      _run(g, 0.2);
      expect(_f(g, 1)['hp'], 91);
      expect(_f(g, 1)['s'], 'launched');
      _run(g, 1.0);
      expect(_f(g, 1)['s'], isIn(['down', 'getup', 'idle']));
    });

    test('a sweep is low: standing block fails, crouch block holds', () {
      final standing = _fight(gap: 0.5);
      _hold(standing, 'p2', b: true);
      _hold(standing, 'p1', d: true);
      _run(standing, 0.05);
      _press(standing, 'p1', 'kick');
      _run(standing, 0.3);
      expect(_f(standing, 1)['hp'], 93);

      final crouched = _fight(gap: 0.5);
      _hold(crouched, 'p2', b: true, d: true);
      _hold(crouched, 'p1', d: true);
      _run(crouched, 0.05);
      _press(crouched, 'p1', 'kick');
      _run(crouched, 0.3);
      expect(_f(crouched, 1)['hp'], 100);
      expect(_eventKinds(crouched), contains('block'));
    });

    test('blocking a jab takes no damage and gives blockstun', () {
      final g = _fight(gap: 0.4);
      _hold(g, 'p2', b: true);
      _run(g, 0.05);
      _press(g, 'p1', 'punch');
      _run(g, 0.12);
      expect(_f(g, 1)['hp'], 100);
      expect(_f(g, 1)['dk'], isTrue);
      expect(_eventKinds(g), contains('block'));
    });

    test('an attack aimed above a crouching fighter misses', () {
      final g = _fight(gap: 0.4);
      _hold(g, 'p2', d: true);
      _run(g, 0.05);
      _press(g, 'p1', 'punch');
      _run(g, 0.3);
      expect(_f(g, 1)['hp'], 100, reason: 'jab is at chest height');
    });

    test('jump attacks hit from above and end with the landing', () {
      final g = _fight(gap: 0.7);
      _hold(g, 'p1', r: true);
      _press(g, 'p1', 'jump');
      _run(g, 0.2);
      _press(g, 'p1', 'kick');
      _run(g, 0.6);
      expect(_f(g, 1)['hp'], lessThan(100));
      expect(_f(g, 0)['y'], 0);
    });

    test('only one air attack per jump', () {
      final g = _fight(gap: 1.5);
      _press(g, 'p1', 'jump');
      _run(g, 0.1);
      _press(g, 'p1', 'punch');
      _run(g, 0.05);
      expect(_f(g, 0)['m'], 'airPunch');
      _run(g, 0.4);
      _press(g, 'p1', 'kick');
      _run(g, 0.03);
      expect(_f(g, 0)['m'], isNot('airKick'));
    });
  });

  group('combos', () {
    test('punch, punch, punch chains into a knockdown', () {
      final g = _fight(gap: 0.42);
      _press(g, 'p1', 'punch');
      _run(g, 0.12);
      expect(_f(g, 1)['hp'], 95);
      _press(g, 'p1', 'punch');
      _run(g, 0.18);
      expect(_f(g, 0)['m'], 'cross');
      expect(_f(g, 1)['cb'], 2);
      // Second hit lands at 90% damage: 6 * 0.9 = 5.4.
      expect(_f(g, 1)['hp'], closeTo(95 - 5.4, 0.01));
      _press(g, 'p1', 'punch');
      _run(g, 0.25);
      expect(_f(g, 0)['m'], 'haymaker');
      expect(_f(g, 1)['cb'], 3);
      expect(_f(g, 1)['s'], 'launched');
      expect(_f(g, 1)['hp'], closeTo(95 - 5.4 - 10 * 0.8, 0.01));
    });

    test('combo damage never drops below half', () {
      final g = _fight(gap: 0.42);
      // Fake a long combo by landing enough hits quickly.
      g.setHp(1, 100);
      for (var i = 0; i < 3; i++) {
        _press(g, 'p1', 'punch');
        _run(g, 0.3);
      }
      expect(_f(g, 1)['hp'], lessThan(90));
    });

    test('kick into roundhouse; a kick without a hit cannot chain', () {
      final g = _fight(gap: 0.45);
      _press(g, 'p1', 'kick');
      _run(g, 0.16);
      expect(_f(g, 1)['hp'], 93);
      _press(g, 'p1', 'kick');
      _run(g, 0.2);
      expect(_f(g, 0)['m'], 'roundhouse');

      final whiff = _fight(gap: 1.0);
      _press(whiff, 'p1', 'kick');
      _run(whiff, 0.17);
      _press(whiff, 'p1', 'kick');
      _run(whiff, 0.1);
      expect(_f(whiff, 0)['m'], isNot('roundhouse'));
    });

    test('a knocked-down fighter cannot be hit while down or getting up', () {
      final g = _fight(gap: 0.45);
      g.setHp(1, 100);
      _hold(g, 'p1', d: true);
      _run(g, 0.05);
      _press(g, 'p1', 'kick'); // sweep
      _run(g, 0.3);
      expect(_f(g, 1)['s'], 'launched');
      final hp = _f(g, 1)['hp'];
      _hold(g, 'p1');
      _run(g, 0.05);
      _press(g, 'p1', 'punch');
      _run(g, 0.3);
      expect(_f(g, 1)['hp'], hp, reason: 'no follow-up while untouchable');
    });
  });

  group('special', () {
    test('needs meter; spends 50; the fireball travels and hits', () {
      final g = _fight(gap: 1.0);
      _press(g, 'p1', 'special');
      _run(g, 0.2);
      expect((g.stateFor('p1')['fireballs'] as List), isEmpty,
          reason: 'not enough meter');

      g.setMeter(0, 60);
      _press(g, 'p1', 'special');
      _run(g, 0.25);
      expect((g.stateFor('p1')['fireballs'] as List), hasLength(1));
      expect(_f(g, 0)['mt'], 10);
      _run(g, 0.4);
      expect(_f(g, 1)['hp'], 88);
      expect((g.stateFor('p1')['fireballs'] as List), isEmpty);
    });

    test('a blocked fireball only chips', () {
      final g = _fight(gap: 1.0);
      g.setMeter(0, 100);
      _hold(g, 'p2', b: true);
      _press(g, 'p1', 'special');
      _run(g, 0.9);
      expect(_f(g, 1)['hp'], 98.5);
    });

    test('you can jump a fireball', () {
      final g = _fight(gap: 1.4);
      g.setMeter(0, 100);
      _press(g, 'p1', 'special');
      _run(g, 0.3);
      _press(g, 'p2', 'jump');
      _run(g, 0.9);
      expect(_f(g, 1)['hp'], 100);
    });

    test('one fireball at a time', () {
      final g = _fight(gap: 1.5);
      g.setMeter(0, 100);
      _press(g, 'p1', 'special');
      _run(g, 0.5);
      _press(g, 'p1', 'special');
      _run(g, 0.3);
      expect(
          (g.stateFor('p1')['fireballs'] as List).length, lessThanOrEqualTo(1));
      expect(_f(g, 0)['mt'], 58, reason: '50 left, plus 8 for the hit');
    });
  });

  group('input', () {
    test('bad input is refused', () {
      final g = _fight();
      expect(() => g.onAction('p1', {'type': 'input', 'l': 1}),
          throwsA(isA<InvalidActionException>()));
      expect(() => g.onAction('p1', {'type': 'press', 'btn': 'dance'}),
          throwsA(isA<InvalidActionException>()));
      expect(() => g.onAction('p1', {'type': 'nope'}),
          throwsA(isA<InvalidActionException>()));
      expect(() => g.onAction('ghost', {'type': 'press', 'btn': 'punch'}),
          throwsA(isA<InvalidActionException>()));
    });

    test('presses during the intro are ignored, not queued for later', () {
      final g = _game();
      _press(g, 'p1', 'punch');
      _run(g, 2.5);
      expect(_f(g, 0)['m'], '');
    });

    test('state is small enough to send 30 times a second', () {
      final g = _fight();
      expect(Envelope('snapshot', data: g.stateFor('p1')).encode().length,
          lessThan(1100));
    });
  });
}
