import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';
import 'package:test/test.dart';

void main() {
  const players = [
    PlayerInfo(id: 'a', name: 'A'),
    PlayerInfo(id: 'b', name: 'B')
  ];

  (Connect4Logic, String, String) newGame() {
    final g = Connect4Logic(players, 3);
    final s = g.stateFor('a');
    return (g, s['first'] as String, s['second'] as String);
  }

  void play(Connect4Logic g, String first, String second, List<int> cols) {
    for (final (i, c) in cols.indexed) {
      g.onAction(i.isEven ? first : second, {'col': c});
    }
  }

  test('discs fall to the lowest free row and turns alternate', () {
    final (g, p, q) = newGame();
    g.onAction(p, {'col': 3});
    g.onAction(q, {'col': 3});
    final s = g.stateFor(p);
    final board = s['board'] as List;
    expect(board[5 * 7 + 3], p);
    expect(board[4 * 7 + 3], q);
    expect(s['last'], 4 * 7 + 3);
    expect(s['turn'], p);
  });

  test('rejects the wrong player, bad columns and a full column', () {
    final (g, p, q) = newGame();
    for (final bad in [
      {'col': -1},
      {'col': 7},
      {'col': '1'},
      <String, dynamic>{},
    ]) {
      expect(() => g.onAction(p, bad), throwsA(isA<InvalidActionException>()));
    }
    expect(() => g.onAction(q, {'col': 0}),
        throwsA(isA<InvalidActionException>()));
    // Fill column 0 without anyone winning: p q p q p q.
    play(g, p, q, [0, 0, 0, 0, 0, 0]);
    expect(() => g.onAction(p, {'col': 0}),
        throwsA(isA<InvalidActionException>()));
    expect(g.stateFor(p)['turn'], p, reason: 'a rejected move keeps the turn');
  });

  test('horizontal win reports the four cells', () {
    final (g, p, q) = newGame();
    play(g, p, q, [0, 0, 1, 1, 2, 2, 3]);
    expect(g.result?.winners, [p]);
    expect(g.stateFor(q)['win'], [35, 36, 37, 38]);
    expect(g.stateFor(q)['turn'], isNull);
    expect(() => g.onAction(q, {'col': 6}),
        throwsA(isA<InvalidActionException>()));
  });

  test('vertical win', () {
    final (g, p, q) = newGame();
    play(g, p, q, [0, 1, 0, 1, 0, 1, 0]);
    expect(g.result?.winners, [p]);
  });

  test('diagonal wins in both directions', () {
    // Rising to the right for p: (c0,r5) (c1,r4) (c2,r3) (c3,r2).
    var (g, p, q) = newGame();
    play(g, p, q, [0, 1, 1, 2, 3, 2, 2, 3, 3, 6, 3]);
    expect(g.result?.winners, [p]);

    // Falling to the right for p: mirror image using columns 6..3.
    (g, p, q) = newGame();
    play(g, p, q, [6, 5, 5, 4, 3, 4, 4, 3, 3, 0, 3]);
    expect(g.result?.winners, [p]);
  });

  test('three in a row is not a win', () {
    final (g, p, q) = newGame();
    play(g, p, q, [0, 0, 1, 1, 2]);
    expect(g.result, isNull);
  });

  test('a full board with no line is a draw', () {
    final (g, p, q) = newGame();
    // Columns in an order that never gives either player four in a row.
    const order = [
      0, 1, 0, 1, 0, 1, 1, 0, 1, 0, 1, 0, // cols 0,1 full
      2, 3, 2, 3, 2, 3, 3, 2, 3, 2, 3, 2, // cols 2,3 full
      4, 5, 4, 5, 4, 5, 5, 4, 5, 4, 5, 4, // cols 4,5 full
      6, 6, 6, 6, 6, 6, // col 6
    ];
    play(g, p, q, order);
    expect(g.result, isNotNull);
    expect(g.result!.isDraw, isTrue);
    expect(g.result!.reason, 'draw');
  });

  test('leaving hands the win to the other player', () {
    final (g, p, q) = newGame();
    g.onPlayerLeft(q);
    expect(g.result?.winners, [p]);
    expect(g.result?.reason, 'opponent_left');
  });

  test('state is a copy', () {
    final (g, p, _) = newGame();
    (g.stateFor(p)['board'] as List)[0] = 'hacked';
    expect((g.stateFor(p)['board'] as List)[0], isNull);
  });
}
