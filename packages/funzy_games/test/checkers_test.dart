import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';
import 'package:test/test.dart';

const _players = [
  PlayerInfo(id: 'a', name: 'A'),
  PlayerInfo(id: 'b', name: 'B')
];

/// A board from `(row, col, piece)` entries.
List<int> board(List<(int, int, int)> pieces) {
  final b = List.filled(64, 0);
  for (final (r, c, p) in pieces) {
    b[r * 8 + c] = p;
  }
  return b;
}

int sq(int r, int c) => r * 8 + c;

void main() {
  const fm = Checker.firstMan, fk = Checker.firstKing;
  const sm = Checker.secondMan, sk = Checker.secondKing;

  (CheckersLogic, String, String) game([List<int>? b]) {
    final g = CheckersLogic(_players, 1, board: b);
    final s = g.stateFor('a');
    return (g, s['first'] as String, s['second'] as String);
  }

  List<List<int>> movesOf(CheckersLogic g) => (g.stateFor('a')['moves'] as List)
      .cast<List>()
      .map((m) => m.cast<int>().toList())
      .toList();

  test('opening: 12 each, the first player has seven moves', () {
    final (g, f, s) = game();
    final st = g.stateFor(f);
    expect(st['counts'], {f: 12, s: 12});
    expect(st['turn'], f);
    expect(movesOf(g), hasLength(7));
    final b = (st['board'] as List).cast<int>();
    expect(b.where((p) => p == fm), hasLength(12));
    expect(b.where((p) => p == sm), hasLength(12));
    // Pieces only on dark squares.
    for (var i = 0; i < 64; i++) {
      if (b[i] != 0) expect((i ~/ 8 + i % 8).isOdd, isTrue);
    }
  });

  test('men step forward only; wrong turn and illegal moves are rejected', () {
    final (g, f, s) = game();
    expect(() => g.onAction(s, {'from': sq(2, 1), 'to': sq(3, 0)}),
        throwsA(isA<InvalidActionException>()),
        reason: 'not their turn');
    expect(() => g.onAction(f, {'from': sq(5, 0), 'to': sq(6, 1)}),
        throwsA(isA<InvalidActionException>()),
        reason: 'backwards');
    expect(() => g.onAction(f, {'from': sq(5, 0), 'to': sq(4, 0)}),
        throwsA(isA<InvalidActionException>()),
        reason: 'not diagonal');
    expect(() => g.onAction(f, {'from': 'x', 'to': 1}),
        throwsA(isA<InvalidActionException>()));
    g.onAction(f, {'from': sq(5, 0), 'to': sq(4, 1)});
    expect(g.stateFor(f)['turn'], s);
    expect((g.stateFor(f)['last'] as Map)['to'], sq(4, 1));
  });

  test('a jump is compulsory', () {
    final (g, f, _) = game(board([
      (5, 2, fm),
      (5, 4, fm),
      (4, 3, sm),
      (0, 1, sm),
    ]));
    // The man on (5,2) must capture (4,3); the other man's plain step is out.
    expect(movesOf(g), [
      [sq(5, 2), sq(3, 4)],
      [sq(5, 4), sq(3, 2)]
    ]);
    expect(() => g.onAction(f, {'from': sq(5, 2), 'to': sq(4, 1)}),
        throwsA(isA<InvalidActionException>()));
    g.onAction(f, {'from': sq(5, 2), 'to': sq(3, 4)});
    final st = g.stateFor(f);
    expect((st['board'] as List)[sq(4, 3)], 0, reason: 'captured');
    expect((st['last'] as Map)['captured'], sq(4, 3));
  });

  test('a multi-jump keeps the turn and must use the same piece', () {
    final (g, f, s) = game(board([
      (7, 0, fm),
      (6, 1, fm),
      (5, 2, sm),
      (3, 4, sm),
      (0, 7, sm),
    ]));
    // (6,1) jumps (5,2) -> (4,3), then can jump (3,4) -> (2,5).
    g.onAction(f, {'from': sq(6, 1), 'to': sq(4, 3)});
    var st = g.stateFor(f);
    expect(st['turn'], f);
    expect(st['chain'], sq(4, 3));
    expect(movesOf(g), [
      [sq(4, 3), sq(2, 5)]
    ]);
    expect(() => g.onAction(f, {'from': sq(7, 0), 'to': sq(6, 1)}),
        throwsA(isA<InvalidActionException>()));
    g.onAction(f, {'from': sq(4, 3), 'to': sq(2, 5)});
    st = g.stateFor(f);
    expect(st['turn'], s);
    expect(st['chain'], isNull);
    expect((st['counts'] as Map)[s], 1);
  });

  test('reaching the far row crowns, and that ends a jump', () {
    // The man on (2,5) jumps (1,4) and lands on row 0, crowned. As a king it
    // could now jump (1,2) as well, but a freshly crowned piece stops.
    final (g, f, s) = game(board([
      (2, 5, fm),
      (1, 4, sm),
      (1, 2, sm),
      (7, 7, sm),
    ]));
    g.onAction(f, {'from': sq(2, 5), 'to': sq(0, 3)});
    final st = g.stateFor(f);
    expect((st['board'] as List)[sq(0, 3)], fk);
    expect((st['last'] as Map)['crowned'], isTrue);
    expect(st['chain'], isNull);
    expect(st['turn'], s);
  });

  test('kings move and capture backwards', () {
    final (g, f, _) = game(board([(3, 4, fk), (4, 3, sm), (0, 1, sm)]));
    expect(movesOf(g).map((m) => m[1]).toSet(), {sq(5, 2)},
        reason: 'forced backward jump');
    g.onAction(f, {'from': sq(3, 4), 'to': sq(5, 2)});
    expect((g.stateFor(f)['board'] as List)[sq(4, 3)], 0);
  });

  test('no pieces left, or no moves, loses', () {
    final (g, f, _) = game(board([(5, 2, fm), (4, 3, sm)]));
    g.onAction(f, {'from': sq(5, 2), 'to': sq(3, 4)});
    expect(g.result?.winners, [f]);
    expect(g.stateFor(f)['turn'], isNull);
    expect(() => g.onAction(f, {'from': 0, 'to': 1}),
        throwsA(isA<InvalidActionException>()));

    // Blocked in the corner: second's man at (7,0)... crowned kings aside,
    // a man with nowhere to go and nothing to jump has no moves.
    final (h, f2, s2) = game(board([
      (0, 1, sm),
      (1, 0, fm),
      (1, 2, fm),
      (2, 3, fm),
      (6, 1, fm),
    ]));
    // Second man at (0,1) is boxed in by (1,0) and (1,2) with (2,3) behind.
    h.onAction(f2, {'from': sq(6, 1), 'to': sq(5, 0)});
    expect(h.result?.winners, [f2]);
    expect(s2, isNot(f2));
  });

  test('80 quiet king moves is a draw', () {
    final (g, f, s) = game(board([(7, 0, fk), (0, 7, sk)]));
    for (var i = 0; i < 40; i++) {
      final back = i.isEven;
      g.onAction(f, {
        'from': back ? sq(7, 0) : sq(6, 1),
        'to': back ? sq(6, 1) : sq(7, 0),
      });
      if (i < 39 || g.result == null) {
        g.onAction(s, {
          'from': back ? sq(0, 7) : sq(1, 6),
          'to': back ? sq(1, 6) : sq(0, 7),
        });
      }
    }
    expect(g.result, isNotNull);
    expect(g.result!.isDraw, isTrue);
    expect(g.result!.reason, 'draw');
  });

  test('leaving hands the win over; state is a copy', () {
    final (g, f, s) = game();
    (g.stateFor(f)['board'] as List)[0] = 99;
    expect((g.stateFor(f)['board'] as List)[0], 0);
    g.onPlayerLeft(s);
    expect(g.result?.winners, [f]);
    expect(g.result?.reason, 'opponent_left');
  });
}
