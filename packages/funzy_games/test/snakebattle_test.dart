import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';
import 'package:test/test.dart';

List<PlayerInfo> _players(int n) => [
      for (var i = 1; i <= n; i++) PlayerInfo(id: 'p$i', name: 'P$i'),
    ];

SnakeBattleLogic _game(int n, {Map<String, dynamic> options = const {}}) =>
    SnakeBattleLogic(_players(n), 1, options);

/// Advances the clock in 20 Hz ticks, like the host's loop.
void _run(SnakeBattleLogic g, double seconds) {
  final ticks = (seconds * 20).round();
  for (var i = 0; i < ticks; i++) {
    g.tick(const Duration(milliseconds: 50));
  }
}

/// A game already past the countdown, with food cleared out of the way.
SnakeBattleLogic _playing(int n, {Map<String, dynamic> options = const {}}) {
  final g = _game(n, options: options);
  _run(g, 3.1);
  expect(g.phase, 'play');
  g.setFood(const []);
  return g;
}

int _c(int x, int y) => SnakeArena.cell(x, y);

/// A horizontal snake with its head at ([x], [y]) facing right, [len] long.
List<int> _row(int x, int y, [int len = 3]) =>
    [for (var k = 0; k < len; k++) _c(x - k, y)];

Map<String, dynamic> _snake(Map<String, dynamic> state, String id) =>
    (state['snakes'] as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((s) => s['id'] == id);

void main() {
  test('the definition: 2 to 6 players, real time, pauses for reconnects', () {
    const def = SnakeBattle();
    expect([for (var n = 1; n <= 7; n++) def.acceptsPlayerCount(n)],
        [false, true, true, true, true, true, false]);
    expect(def.playerCountHint, '2-6 players');
    expect(def.syncMode, SyncMode.realtime);
    expect(def.pauseWhenDisconnected, isTrue);
  });

  group('start', () {
    test('counts down, then play', () {
      final g = _game(2);
      expect(g.phase, 'countdown');
      expect(g.stateFor('p1')['left'], closeTo(3, 0.01));
      _run(g, 1.5);
      expect(g.phase, 'countdown');
      _run(g, 1.7);
      expect(g.phase, 'play');
    });

    test('nothing moves during the countdown', () {
      final g = _game(2);
      final before = g.cellsOf('p1');
      _run(g, 2.5);
      expect(g.cellsOf('p1'), before);
    });

    for (var n = 2; n <= 6; n++) {
      test('$n snakes start apart, inside the arena, heading inward', () {
        final g = _game(n);
        final seen = <int>{};
        for (final p in _players(n)) {
          final cells = g.cellsOf(p.id);
          expect(cells, hasLength(3));
          for (final c in cells) {
            expect(c, inInclusiveRange(0, SnakeArena.cells - 1));
            expect(seen.add(c), isTrue, reason: 'cell $c used twice');
          }
        }
        for (final f in g.food) {
          expect(seen.contains(f), isFalse, reason: 'food starts on a snake');
        }
        // Everyone can run straight ahead for a few moves unharmed.
        g.setFood(const []);
        _run(g, 3.1);
        for (var i = 0; i < 4; i++) {
          g.stepOnce();
        }
        for (final p in _players(n)) {
          expect(g.isAlive(p.id), isTrue, reason: '${p.id} crashed early');
        }
      });
    }

    test('keeps food on the board: at least three apples', () {
      expect(_game(2).food, hasLength(3));
      expect(_game(5).food, hasLength(5));
    });

    test('a new round puts everyone back on the same set of starting spots',
        () {
      final g = _playing(3, options: {'roundsToWin': 3});
      Set<int> heads() => {for (final p in _players(3)) g.cellsOf(p.id).first};
      final first = heads();
      g.place('p1', _row(0, 10), 'l');
      g.place('p2', _row(0, 15), 'l');
      g.place('p3', _row(5, 20), 'r');
      g.stepOnce();
      expect(g.phase, 'end');
      _run(g, 2.5);
      expect(g.round, 2);
      expect(heads(), first);
      for (final p in _players(3)) {
        expect(g.cellsOf(p.id), hasLength(3));
      }
    });
  });

  group('moving', () {
    test('a snake moves one cell a step and keeps its length', () {
      final g = _playing(2);
      g.place('p1', _row(5, 10), 'r');
      g.place('p2', _row(5, 20), 'r');
      g.stepOnce();
      expect(g.cellsOf('p1'), [_c(6, 10), _c(5, 10), _c(4, 10)]);
      g.stepOnce();
      expect(g.cellsOf('p1'), [_c(7, 10), _c(6, 10), _c(5, 10)]);
    });

    test('the clock drives the steps', () {
      final g = _playing(2, options: {'speed': 1}); // 0.14 s a move
      g.place('p1', _row(5, 10), 'r');
      g.place('p2', _row(5, 20), 'r');
      _run(g, 0.5); // 0.14 s a move: three or four moves
      expect(SnakeArena.xOf(g.cellsOf('p1').first), inInclusiveRange(8, 9));
    });

    test('speed changes how often snakes move', () {
      final fast = _playing(2, options: {'speed': 2});
      final chill = _playing(2, options: {'speed': 0});
      for (final g in [fast, chill]) {
        g.place('p1', _row(5, 10), 'r');
        g.place('p2', _row(5, 20), 'r');
        _run(g, 1.0);
      }
      final f = SnakeArena.xOf(fast.cellsOf('p1').first);
      final c = SnakeArena.xOf(chill.cellsOf('p1').first);
      expect(f, greaterThan(c));
      expect(fast.stepSeconds, lessThan(chill.stepSeconds));
    });

    test('a bad or unknown speed falls back to normal', () {
      expect(_game(2, options: {'speed': 9}).speed, 1);
      expect(_game(2, options: {'speed': 'fast'}).speed, 1);
      expect(_game(2).stepSeconds, 0.14);
    });
  });

  group('steering', () {
    test('a turn takes effect on the next move', () {
      final g = _playing(2);
      g.place('p1', _row(5, 10), 'r');
      g.place('p2', _row(5, 20), 'r');
      g.onAction('p1', {'type': 'turn', 'dir': 'u'});
      expect(_snake(g.stateFor('p1'), 'p1')['nd'], 'u');
      g.stepOnce();
      expect(g.cellsOf('p1').first, _c(5, 9));
      g.stepOnce();
      expect(g.cellsOf('p1').first, _c(5, 8)); // keeps going up
    });

    test('turning back on yourself or repeating the heading does nothing', () {
      final g = _playing(2);
      g.place('p1', _row(5, 10), 'r');
      g.place('p2', _row(5, 20), 'r');
      g.onAction('p1', {'type': 'turn', 'dir': 'l'});
      g.onAction('p1', {'type': 'turn', 'dir': 'r'});
      g.stepOnce();
      expect(g.cellsOf('p1').first, _c(6, 10));
      expect(g.isAlive('p1'), isTrue);
    });

    test('two quick turns both happen, one per move', () {
      final g = _playing(2);
      g.place('p1', _row(5, 10), 'r');
      g.place('p2', _row(5, 20), 'r');
      g.onAction('p1', {'type': 'turn', 'dir': 'u'});
      g.onAction('p1', {'type': 'turn', 'dir': 'l'});
      g.stepOnce();
      expect(g.cellsOf('p1').first, _c(5, 9));
      g.stepOnce();
      expect(g.cellsOf('p1').first, _c(4, 9));
      expect(g.isAlive('p1'), isTrue, reason: 'no U-turn into its own neck');
    });

    test('a third queued turn is dropped', () {
      final g = _playing(2);
      g.place('p1', _row(5, 10), 'r');
      g.place('p2', _row(5, 20), 'r');
      for (final d in ['u', 'l', 'd']) {
        g.onAction('p1', {'type': 'turn', 'dir': d});
      }
      g.stepOnce();
      g.stepOnce();
      g.stepOnce();
      expect(g.cellsOf('p1').first, _c(3, 9),
          reason: 'up, left, then straight on: the third turn was dropped');
    });

    test('you can steer during the countdown', () {
      final g = _game(2);
      // Both start heading up or down, so a sideways turn is always allowed.
      g.onAction('p1', {'type': 'turn', 'dir': 'r'});
      expect(_snake(g.stateFor('p1'), 'p1')['nd'], 'r');
    });

    test('bad input is refused; late input from a crashed snake is not', () {
      final g = _playing(2);
      expect(() => g.onAction('p1', {'type': 'turn', 'dir': 'x'}),
          throwsA(isA<InvalidActionException>()));
      expect(() => g.onAction('p1', {'type': 'turn'}),
          throwsA(isA<InvalidActionException>()));
      expect(() => g.onAction('p1', {'type': 'jump'}),
          throwsA(isA<InvalidActionException>()));
      expect(() => g.onAction('nobody', {'type': 'turn', 'dir': 'u'}),
          throwsA(isA<InvalidActionException>()));

      g.place('p1', _row(0, 10), 'l');
      g.place('p2', _row(5, 20), 'r');
      g.stepOnce();
      expect(g.isAlive('p1'), isFalse);
      g.onAction('p1', {'type': 'turn', 'dir': 'u'}); // no throw
    });
  });

  group('food', () {
    test('eating grows the snake by two cells over the next moves', () {
      final g = _playing(2);
      g.place('p1', _row(5, 10), 'r');
      g.place('p2', _row(5, 20), 'r');
      g.setFood([_c(6, 10)]);
      g.stepOnce();
      expect(g.cellsOf('p1'), hasLength(4));
      expect(g.food, isNot(contains(_c(6, 10))));
      g.stepOnce();
      expect(g.cellsOf('p1'), hasLength(5));
      g.stepOnce();
      expect(g.cellsOf('p1'), hasLength(5), reason: 'growth is over');
    });

    test('apples come back so the board never runs dry', () {
      final g = _playing(2);
      g.place('p1', _row(5, 10), 'r');
      g.place('p2', _row(5, 20), 'r');
      g.setFood([_c(6, 10), _c(15, 15), _c(16, 16)]);
      g.stepOnce();
      expect(g.food, hasLength(3));
      final taken = {...g.cellsOf('p1'), ...g.cellsOf('p2')};
      expect(g.food.where(taken.contains), isEmpty);
    });

    test('a snake that crashes into food does not eat it', () {
      final g = _playing(2);
      g.place('p1', _row(0, 10), 'l');
      g.place('p2', _row(5, 20), 'r');
      g.setFood([_c(19, 5)]);
      g.stepOnce();
      expect(g.isAlive('p1'), isFalse);
      expect(g.food, contains(_c(19, 5)));
    });
  });

  group('crashing', () {
    test('into a wall', () {
      for (final (cells, dir) in [
        (_row(0, 10), 'l'),
        ([_c(19, 10), _c(18, 10), _c(17, 10)], 'r'),
        ([_c(7, 0), _c(7, 1), _c(7, 2)], 'u'),
        ([_c(7, 27), _c(7, 26), _c(7, 25)], 'd'),
      ]) {
        final g = _playing(2);
        g.place('p1', cells, dir);
        g.place('p2', _row(12, 20), 'r');
        g.stepOnce();
        expect(g.isAlive('p1'), isFalse, reason: 'heading $dir');
        expect(g.cellsOf('p1'), isEmpty);
        expect(g.isAlive('p2'), isTrue);
      }
    });

    test('into its own body', () {
      final g = _playing(2);
      // A hook: head at (5,5) heading up, tail curls round to (5,4)... turn
      // left, down, right and it bites itself.
      g.place(
          'p1',
          [
            _c(5, 5),
            _c(6, 5),
            _c(6, 4),
            _c(5, 4),
            _c(4, 4),
            _c(4, 5),
          ],
          'u');
      g.place('p2', _row(12, 20), 'r');
      g.stepOnce(); // up into (5,4): its own body
      expect(g.isAlive('p1'), isFalse);
    });

    test('hitting the side of a body kills only the one who hit it', () {
      final g = _playing(2);
      g.place('p1', _row(5, 10), 'r'); // heading into (6,10)
      g.place('p2', [_c(6, 12), _c(6, 11), _c(6, 10), _c(6, 9)], 'd');
      // p2's neck sits across p1's path; p2 moves on to (6,13).
      g.stepOnce();
      expect(g.isAlive('p1'), isFalse);
      expect(g.isAlive('p2'), isTrue);
    });

    test('two heads meeting in one cell are both out', () {
      final g = _playing(2);
      g.place('p1', _row(5, 10), 'r');
      g.place('p2', [_c(7, 10), _c(8, 10), _c(9, 10)], 'l');
      g.stepOnce(); // both aim for (6,10)
      expect(g.isAlive('p1'), isFalse);
      expect(g.isAlive('p2'), isFalse);
    });

    test('heads swapping places both crash', () {
      final g = _playing(2);
      g.place('p1', _row(5, 10), 'r');
      g.place('p2', [_c(6, 10), _c(7, 10), _c(8, 10)], 'l');
      g.stepOnce(); // they would pass through each other
      expect(g.isAlive('p1'), isFalse);
      expect(g.isAlive('p2'), isFalse);
    });

    test('chasing a tail is safe, unless that snake just ate', () {
      // p1 follows p2's tail cell as it moves away.
      final chase = _playing(2);
      chase.place('p1', _row(4, 10), 'r');
      chase.place('p2', [_c(7, 11), _c(7, 10), _c(6, 10), _c(5, 10)], 'd');
      chase.stepOnce(); // p1 -> (5,10): p2's old tail, now free
      expect(chase.isAlive('p1'), isTrue);

      // Same, but p2's tail stays put because it is growing.
      final grown = _playing(2);
      grown.place('p1', _row(4, 10), 'r');
      grown.place('p2', [_c(7, 11), _c(7, 10), _c(6, 10), _c(5, 10)], 'd');
      grown.setFood([_c(7, 12)]);
      grown.stepOnce(); // p2 eats and keeps its tail
      expect(grown.isAlive('p1'), isFalse);
      expect(grown.isAlive('p2'), isTrue);
    });

    test('a snake can follow its own tail round', () {
      final g = _playing(2);
      // A tight square: head (5,5) heading up into (5,4), which is the tail.
      g.place('p1', [_c(5, 5), _c(6, 5), _c(6, 4), _c(5, 4)], 'u');
      g.place('p2', _row(12, 20), 'r');
      g.stepOnce();
      expect(g.isAlive('p1'), isTrue);
    });
  });

  group('rounds', () {
    test('the last snake alive wins the round, then a new one begins', () {
      final g = _playing(2, options: {'roundsToWin': 2});
      g.place('p1', _row(0, 10), 'l'); // will crash
      g.place('p2', _row(5, 20), 'r');
      g.stepOnce();
      expect(g.phase, 'end');
      expect(g.roundWinner, 'p2');
      expect(g.roundsWon('p2'), 1);
      expect(g.result, isNull);

      _run(g, 2.5);
      expect(g.phase, 'countdown');
      expect(g.round, 2);
      expect(g.isAlive('p1'), isTrue);
      expect(g.cellsOf('p1'), hasLength(3), reason: 'fresh snake');
      expect(g.roundsWon('p2'), 1, reason: 'wins carry over');
    });

    test('enough round wins end the match', () {
      final g = _playing(2, options: {'roundsToWin': 1});
      g.place('p1', _row(0, 10), 'l');
      g.place('p2', _row(5, 20), 'r');
      g.stepOnce();
      expect(g.result, isNull, reason: 'the banner shows first');
      _run(g, 2.5);
      expect(g.phase, 'over');
      expect(g.result!.winners, ['p2']);
      expect(g.result!.reason, 'score');
    });

    test('a round where everyone crashes is a draw', () {
      final g = _playing(2, options: {'roundsToWin': 1});
      g.place('p1', _row(5, 10), 'r');
      g.place('p2', [_c(7, 10), _c(8, 10), _c(9, 10)], 'l');
      g.stepOnce();
      expect(g.phase, 'end');
      expect(g.roundWinner, isNull);
      expect(g.roundsWon('p1') + g.roundsWon('p2'), 0);
      _run(g, 2.5);
      expect(g.phase, 'countdown');
      expect(g.round, 2);
    });

    test('with several snakes the round runs until one is left', () {
      final g = _playing(3);
      g.place('p1', _row(0, 10), 'l');
      g.place('p2', _row(5, 15), 'r');
      g.place('p3', _row(5, 20), 'r');
      g.stepOnce();
      expect(g.isAlive('p1'), isFalse);
      expect(g.phase, 'play', reason: 'two are still racing');
      g.place('p3', _row(0, 20), 'l');
      g.stepOnce();
      expect(g.phase, 'end');
      expect(g.roundWinner, 'p2');
    });

    test('when the clock runs out the longest snake wins', () {
      final g = _playing(2);
      g.place('p1', _row(5, 10, 6), 'r');
      g.place('p2', _row(5, 20, 3), 'r');
      g.setClock(0.2);
      _run(g, 0.4);
      expect(g.phase, 'end');
      expect(g.roundWinner, 'p1');
      expect(g.roundsWon('p1'), 1);
    });

    test('equal lengths when time is up is a draw', () {
      final g = _playing(2);
      g.place('p1', _row(5, 10), 'r');
      g.place('p2', _row(5, 20), 'r');
      g.setClock(0.2);
      _run(g, 0.4);
      expect(g.phase, 'end');
      expect(g.roundWinner, isNull);
      expect(g.roundsWon('p1') + g.roundsWon('p2'), 0);
    });

    test('the clock only counts down while playing', () {
      final g = _game(2);
      _run(g, 2);
      expect(g.stateFor('p1')['clock'], 90);
      _run(g, 1.5);
      expect(g.stateFor('p1')['clock'], lessThan(90));
    });
  });

  group('players leaving', () {
    test('with two players the one who stays wins', () {
      final g = _playing(2);
      g.onPlayerLeft('p1');
      expect(g.result!.winners, ['p2']);
      expect(g.result!.reason, 'opponent_left');
    });

    test('with more, the game goes on without them', () {
      final g = _playing(3);
      g.place('p1', _row(5, 10), 'r');
      g.place('p2', _row(5, 15), 'r');
      g.place('p3', _row(5, 20), 'r');
      g.onPlayerLeft('p1');
      expect(g.result, isNull);
      expect(g.phase, 'play');
      expect((g.stateFor('p2')['snakes'] as List), hasLength(2));
      g.onPlayerLeft('p3');
      expect(g.result!.winners, ['p2']);
    });

    test('a racer leaving hands the round to the last snake alive', () {
      final g = _playing(3, options: {'roundsToWin': 3});
      g.place('p1', _row(0, 10), 'l');
      g.place('p2', _row(5, 15), 'r');
      g.place('p3', _row(5, 20), 'r');
      g.stepOnce(); // p1 is out; p2 and p3 race on
      expect(g.phase, 'play');
      g.onPlayerLeft('p3');
      expect(g.result, isNull, reason: 'two people are still in the room');
      expect(g.phase, 'end');
      expect(g.roundWinner, 'p2');
    });

    test('someone who already crashed leaving changes nothing', () {
      final g = _playing(3, options: {'roundsToWin': 3});
      g.place('p1', _row(0, 10), 'l');
      g.place('p2', _row(5, 15), 'r');
      g.place('p3', _row(5, 20), 'r');
      g.stepOnce();
      g.onPlayerLeft('p1');
      expect(g.phase, 'play');
      expect(g.result, isNull);
    });
  });

  group('state', () {
    test('describes every snake, the food and the clock', () {
      final g = _playing(2);
      g.place('p1', _row(5, 10), 'r');
      g.place('p2', _row(5, 20), 'r');
      final s = g.stateFor('p2');
      expect(s['phase'], 'play');
      expect(s['round'], 1);
      expect(s['target'], 2);
      expect(s['clock'], closeTo(90, 1));
      expect(s['step'], 0.14);
      expect(s['prog'], inInclusiveRange(0, 1));
      final p1 = _snake(s, 'p1');
      expect(p1['a'], isTrue);
      expect(p1['c'], [_c(5, 10), _c(4, 10), _c(3, 10)]);
      expect(p1['d'], 'r');
      expect(p1['g'], 0);
      expect(p1['w'], 0);
    });

    test('everyone gets the same picture', () {
      final g = _playing(2);
      expect(g.stateFor('p1'), g.stateFor('p2'));
    });

    test('events report food eaten and crashes, and expire', () {
      final g = _playing(2);
      g.place('p1', _row(5, 10), 'r');
      g.place('p2', _row(0, 20), 'l');
      g.setFood([_c(6, 10)]);
      g.stepOnce();
      final events = (g.stateFor('p1')['events'] as List).cast<Map>();
      expect(events.map((e) => e['k']), containsAll(['eat', 'die']));
      final eat = events.firstWhere((e) => e['k'] == 'eat');
      expect(eat['id'], 'p1');
      expect(eat['c'], _c(6, 10));
      final die = events.firstWhere((e) => e['k'] == 'die');
      expect(die['id'], 'p2');
      expect(die['c'], _c(0, 20), reason: 'where the head was');

      _run(g, 1.6);
      expect(g.stateFor('p1')['events'], isEmpty);
    });

    test('the arena fits a snake of every size the game allows', () {
      expect(SnakeArena.cells, 560);
      expect(SnakeArena.xOf(SnakeArena.cell(7, 9)), 7);
      expect(SnakeArena.yOf(SnakeArena.cell(7, 9)), 9);
    });
  });
}
