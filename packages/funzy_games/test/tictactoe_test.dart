import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';
import 'package:test/test.dart';

void main() {
  const players = [
    PlayerInfo(id: 'a', name: 'A'),
    PlayerInfo(id: 'b', name: 'B')
  ];

  /// Game with a known first player, regardless of the shuffle.
  (TicTacToeLogic, String, String) newGame() {
    final g = TicTacToeLogic(players, 1);
    final s = g.stateFor('a');
    return (g, s['x'] as String, s['o'] as String);
  }

  test('alternates turns and rejects the wrong player', () {
    final (g, x, o) = newGame();
    expect(() => g.onAction(o, {'cell': 0}),
        throwsA(isA<InvalidActionException>()));
    g.onAction(x, {'cell': 0});
    expect(g.stateFor(x)['turn'], o);
  });

  test('rejects taken, out-of-range and non-int cells', () {
    final (g, x, o) = newGame();
    g.onAction(x, {'cell': 4});
    expect(() => g.onAction(o, {'cell': 4}),
        throwsA(isA<InvalidActionException>()));
    expect(() => g.onAction(o, {'cell': 9}),
        throwsA(isA<InvalidActionException>()));
    expect(() => g.onAction(o, {'cell': -1}),
        throwsA(isA<InvalidActionException>()));
    expect(() => g.onAction(o, {'cell': '1'}),
        throwsA(isA<InvalidActionException>()));
    expect(() => g.onAction(o, {}), throwsA(isA<InvalidActionException>()));
    expect(g.stateFor(o)['turn'], o, reason: 'rejected moves keep the turn');
  });

  test('row win', () {
    final (g, x, o) = newGame();
    for (final (p, c) in [(x, 0), (o, 3), (x, 1), (o, 4), (x, 2)]) {
      g.onAction(p, {'cell': c});
    }
    expect(g.result?.winners, [x]);
    expect(() => g.onAction(o, {'cell': 8}),
        throwsA(isA<InvalidActionException>()));
  });

  test('diagonal win for second player', () {
    final (g, x, o) = newGame();
    for (final (p, c) in [(x, 1), (o, 0), (x, 2), (o, 4), (x, 3), (o, 8)]) {
      g.onAction(p, {'cell': c});
    }
    expect(g.result?.winners, [o]);
  });

  test('draw', () {
    final (g, x, o) = newGame();
    // X O X / X O O / O X X
    final moves = [
      (x, 0),
      (o, 1),
      (x, 2),
      (o, 4),
      (x, 3),
      (o, 5),
      (x, 7),
      (o, 6),
      (x, 8),
    ];
    for (final (p, c) in moves) {
      g.onAction(p, {'cell': c});
    }
    expect(g.result?.isDraw, isTrue);
    expect(g.result?.reason, 'draw');
  });

  test('opponent leaving forfeits', () {
    final (g, x, o) = newGame();
    g.onPlayerLeft(x);
    expect(g.result?.winners, [o]);
  });
}
