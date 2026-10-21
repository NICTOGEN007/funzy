import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';
import 'package:test/test.dart';

const _players = [
  PlayerInfo(id: 'a', name: 'A'),
  PlayerInfo(id: 'b', name: 'B')
];

/// `e2` -> square index (row 0 is rank 8).
int sq(String s) => (8 - int.parse(s[1])) * 8 + s.codeUnitAt(0) - 97;

/// A position from a FEN string (first four fields).
ChessPosition fen(String f) {
  final parts = f.split(' ');
  final rows = [
    for (final r in parts[0].split('/'))
      r
          .split('')
          .map((c) => RegExp(r'\d').hasMatch(c) ? '.' * int.parse(c) : c)
          .join(),
  ];
  final castle = parts[2];
  return ChessPosition.parse(
    rows,
    whiteToMove: parts[1] == 'w',
    castle: [
      castle.contains('K'),
      castle.contains('Q'),
      castle.contains('k'),
      castle.contains('q'),
    ],
    enPassant: parts[3] == '-' ? -1 : sq(parts[3]),
  );
}

int perft(ChessPosition p, int depth) {
  final moves = p.legalMoves();
  if (depth == 1) return moves.length;
  return moves.fold(0, (n, m) => n + perft(p.apply(m), depth - 1));
}

void main() {
  group('move generation (perft)', () {
    test('starting position: 20, 400, 8902', () {
      final p = ChessPosition.start();
      expect(perft(p, 1), 20);
      expect(perft(p, 2), 400);
      expect(perft(p, 3), 8902);
    });

    test('Kiwipete (castling, pins, en passant, promotions): 48, 2039', () {
      final p = fen(
          'r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq -');
      expect(perft(p, 1), 48);
      expect(perft(p, 2), 2039);
    });

    test('rook endgame with en passant pins: 14, 191, 2812', () {
      final p = fen('8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - -');
      expect(perft(p, 1), 14);
      expect(perft(p, 2), 191);
      expect(perft(p, 3), 2812);
    });

    test('promotion and check tangle: 6, 264, 9467', () {
      final p =
          fen('r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq -');
      expect(perft(p, 1), 6);
      expect(perft(p, 2), 264);
      expect(perft(p, 3), 9467);
    });
  });

  group('rules', () {
    test('castling both ways moves the rook and drops the rights', () {
      final p = fen('4k3/8/8/8/8/8/8/R3K2R w KQ -');
      final moves = p.legalMoves();
      final king =
          moves.firstWhere((m) => m.from == sq('e1') && m.to == sq('g1'));
      expect(moves.any((m) => m.from == sq('e1') && m.to == sq('c1')), isTrue);
      final after = p.apply(king);
      expect(after.board[sq('f1')], 'R');
      expect(after.board[sq('g1')], 'K');
      expect(after.board[sq('h1')], '');
      expect(after.castle, [false, false, false, false]);
    });

    test('no castling out of, through or into check, or without the right', () {
      // Black rook on f8 covers f1: no king-side castling through it.
      var p = fen('4kr2/8/8/8/8/8/8/R3K2R w KQ -');
      var m = p.legalMoves();
      expect(m.any((x) => x.to == sq('g1') && x.from == sq('e1')), isFalse);
      expect(m.any((x) => x.to == sq('c1') && x.from == sq('e1')), isTrue);
      // In check from e8: neither.
      p = fen('4r1k1/8/8/8/8/8/8/R3K2R w KQ -');
      m = p.legalMoves();
      expect(m.any((x) => (x.to - x.from).abs() == 2 && x.from == sq('e1')),
          isFalse);
      // No rights.
      p = fen('4k3/8/8/8/8/8/8/R3K2R w - -');
      m = p.legalMoves();
      expect(m.any((x) => (x.to - x.from).abs() == 2 && x.from == sq('e1')),
          isFalse);
    });

    test('moving a rook (or losing it) costs that side its right', () {
      final p = fen('r3k2r/8/8/8/8/8/8/R3K2R w KQkq -');
      final rookMove = p
          .legalMoves()
          .firstWhere((m) => m.from == sq('h1') && m.to == sq('h2'));
      expect(p.apply(rookMove).castle, [false, true, true, true]);
      // Capturing the rook on a8 removes black's queen-side right.
      final q = fen('r3k2r/8/8/8/8/8/8/R3K2R w KQkq -');
      final take = q
          .legalMoves()
          .firstWhere((m) => m.from == sq('a1') && m.to == sq('a8'));
      expect(q.apply(take).castle[3], isFalse);
    });

    test('en passant captures the pawn that just passed', () {
      final p = fen('4k3/3p4/8/4P3/8/8/8/4K3 b - -');
      final push = p
          .legalMoves()
          .firstWhere((m) => m.from == sq('d7') && m.to == sq('d5'));
      final after = p.apply(push);
      expect(after.enPassant, sq('d6'));
      final ep = after
          .legalMoves()
          .firstWhere((m) => m.from == sq('e5') && m.to == sq('d6'));
      final done = after.apply(ep);
      expect(done.board[sq('d5')], '', reason: 'the passed pawn is gone');
      expect(done.board[sq('d6')], 'P');
    });

    test(
        'a pinned piece cannot move off the line, a king cannot step into check',
        () {
      final p = fen('4r1k1/8/8/8/8/8/4B3/4K3 w - -');
      expect(p.legalMoves().where((m) => m.from == sq('e2')), isEmpty,
          reason: 'the bishop is pinned to its king');
      final k = fen('3r4/8/8/8/8/8/8/4K3 w - -');
      expect(k.legalMoves().any((m) => m.to == sq('d1') || m.to == sq('d2')),
          isFalse);
    });

    test('insufficient material', () {
      expect(fen('4k3/8/8/8/8/8/8/4K3 w - -').insufficientMaterial, isTrue);
      expect(fen('4k3/8/8/8/8/8/8/3BK3 w - -').insufficientMaterial, isTrue);
      expect(fen('4k3/8/8/8/8/8/8/3NK3 w - -').insufficientMaterial, isTrue);
      expect(fen('4k3/8/8/8/8/8/8/3RK3 w - -').insufficientMaterial, isFalse);
      expect(fen('4k3/p7/8/8/8/8/8/4K3 w - -').insufficientMaterial, isFalse);
    });
  });

  group('game', () {
    (ChessLogic, Map<String, String>) newGame({ChessPosition? position}) {
      final g = ChessLogic(_players, 1, position: position);
      final s = g.stateFor('a');
      return (
        g,
        {'white': s['white'] as String, 'black': s['black'] as String}
      );
    }

    void mv(ChessLogic g, String who, String from, String to,
            [String? promo]) =>
        g.onAction(who, {
          'from': sq(from),
          'to': sq(to),
          if (promo != null) 'promo': promo
        });

    test('white moves first and the opening offers 20 moves', () {
      final (g, id) = newGame();
      final s = g.stateFor('a');
      expect(s['turn'], id['white']);
      expect(s['moves'], hasLength(20));
      expect(s['check'], isFalse);
      expect(() => mv(g, id['black']!, 'e7', 'e5'),
          throwsA(isA<InvalidActionException>()));
    });

    test('rejects illegal moves, bad input and promotions', () {
      final (g, id) = newGame();
      final w = id['white']!;
      for (final bad in [
        {'from': sq('e2'), 'to': sq('e5')},
        {'from': sq('e1'), 'to': sq('e2')},
        {'from': sq('e4'), 'to': sq('e5')},
        {'from': 'e2', 'to': 'e4'},
        {'from': sq('e2'), 'to': sq('e4'), 'promo': 'k'},
        <String, dynamic>{},
      ]) {
        expect(
            () => g.onAction(w, bad), throwsA(isA<InvalidActionException>()));
      }
      expect(g.stateFor(w)['turn'], w,
          reason: 'a rejected move keeps the turn');
    });

    test("scholar's mate: checkmate, winner and a frozen board", () {
      final (g, id) = newGame();
      final w = id['white']!, b = id['black']!;
      mv(g, w, 'e2', 'e4');
      mv(g, b, 'e7', 'e5');
      mv(g, w, 'd1', 'h5');
      mv(g, b, 'b8', 'c6');
      mv(g, w, 'f1', 'c4');
      mv(g, b, 'g8', 'f6');
      mv(g, w, 'h5', 'f7');
      expect(g.result?.winners, [w]);
      expect(g.result?.reason, 'checkmate');
      final s = g.stateFor(w);
      expect(s['turn'], isNull);
      expect(s['moves'], isEmpty);
      expect(s['takenByWhite'], ['p']);
      expect(
          () => mv(g, b, 'a7', 'a6'), throwsA(isA<InvalidActionException>()));
    });

    test('a check is flagged for the side to move', () {
      final (g, id) = newGame();
      final w = id['white']!, b = id['black']!;
      mv(g, w, 'e2', 'e4');
      mv(g, b, 'f7', 'f6');
      mv(g, w, 'd1', 'h5');
      expect(g.stateFor(b)['check'], isTrue);
      expect((g.stateFor(b)['moves'] as List), hasLength(1),
          reason: 'g7-g6 only');
    });

    test('stalemate is a draw', () {
      final (g, id) = newGame(position: fen('k7/6Q1/K7/8/8/8/8/8 w - -'));
      mv(g, id['white']!, 'g7', 'c7');
      expect(g.result?.isDraw, isTrue);
      expect(g.result?.reason, 'stalemate');
    });

    test('capturing the last piece leaves bare kings: draw', () {
      final (g, id) = newGame(position: fen('4k3/8/8/8/8/3r4/3K4/8 w - -'));
      mv(g, id['white']!, 'd2', 'd3');
      expect(g.result?.isDraw, isTrue);
      expect(g.result?.reason, 'insufficient_material');
    });

    test('promotion defaults to a queen and honours a choice', () {
      var (g, id) = newGame(position: fen('4k3/P7/8/8/8/8/8/4K3 w - -'));
      mv(g, id['white']!, 'a7', 'a8');
      expect(g.stateFor('a')['board'][sq('a8')], 'Q');
      (g, id) = newGame(position: fen('4k3/P7/8/8/8/8/8/4K3 w - -'));
      mv(g, id['white']!, 'a7', 'a8', 'n');
      expect(g.stateFor('a')['board'][sq('a8')], 'N');
    });

    test('threefold repetition is a draw', () {
      final (g, id) = newGame();
      final w = id['white']!, b = id['black']!;
      for (var i = 0; i < 2; i++) {
        mv(g, w, 'g1', 'f3');
        mv(g, b, 'g8', 'f6');
        mv(g, w, 'f3', 'g1');
        mv(g, b, 'f6', 'g8');
      }
      expect(g.result?.isDraw, isTrue);
      expect(g.result?.reason, 'repetition');
    });

    test('the fifty-move rule ends it after 100 quiet plies', () {
      final start = fen('4k3/8/8/8/8/8/8/R3K3 w - -');
      final p = ChessPosition.parse(
        [
          for (var r = 0; r < 8; r++)
            [
              for (var c = 0; c < 8; c++)
                start.board[r * 8 + c].isEmpty ? '.' : start.board[r * 8 + c]
            ].join()
        ],
        halfmove: 99,
      );
      final (g, id) = newGame(position: p);
      mv(g, id['white']!, 'a1', 'a2');
      expect(g.result?.isDraw, isTrue);
      expect(g.result?.reason, 'fifty_moves');
    });

    test('resigning (even out of turn) and leaving give the other side the win',
        () {
      var (g, id) = newGame();
      g.onAction(id['black']!, {'type': 'resign'});
      expect(g.result?.winners, [id['white']]);
      expect(g.result?.reason, 'resigned');
      (g, id) = newGame();
      g.onPlayerLeft(id['white']!);
      expect(g.result?.winners, [id['black']]);
      expect(g.result?.reason, 'opponent_left');
    });

    test('state is a copy', () {
      final (g, _) = newGame();
      (g.stateFor('a')['board'] as List)[0] = 'X';
      expect((g.stateFor('a')['board'] as List)[0], 'r');
    });
  });
}
