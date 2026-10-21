import 'dart:math';

import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';
import 'package:test/test.dart';

/// Dice that return the queued faces (1..6) in order.
class _Dice implements Random {
  _Dice(this.faces);
  final List<int> faces;
  @override
  int nextInt(int max) => faces.removeAt(0) - 1;
  @override
  bool nextBool() => throw UnimplementedError();
  @override
  double nextDouble() => throw UnimplementedError();
}

List<PlayerInfo> _players(int n) =>
    [for (var i = 0; i < n; i++) PlayerInfo(id: 'p$i', name: 'P$i')];

/// A game plus helpers; turn order is read from the state, not assumed.
class _Game {
  _Game(int n, List<int> faces)
      : logic = SnakesLaddersLogic(_players(n), 7, dice: _Dice(faces));
  final SnakesLaddersLogic logic;
  Map<String, dynamic> get state => logic.stateFor('p0');
  List<String> get order => (state['order'] as List).cast<String>();
  String get turn => state['turn'] as String;
  Map<String, int> get positions =>
      (state['positions'] as Map).cast<String, int>();
  void roll([String? who]) => logic.onAction(who ?? turn, {'roll': true});
}

void main() {
  group('board', () {
    test('has no chains: nothing ends on another snake head or ladder foot',
        () {
      final starts = {...ladders.keys, ...snakes.keys};
      for (final end in [...ladders.values, ...snakes.values]) {
        expect(starts.contains(end) && end != boardSize, isFalse,
            reason: 'square $end is both an end and a start');
      }
    });

    test('ladders go up, snakes go down, all within the board', () {
      ladders.forEach((a, b) => expect(b, greaterThan(a)));
      snakes.forEach((a, b) => expect(b, lessThan(a)));
      for (final s in [...ladders.keys, ...snakes.keys]) {
        expect(s, inInclusiveRange(1, 99));
      }
      expect(ladders.keys.toSet().intersection(snakes.keys.toSet()), isEmpty);
    });

    test('squares zigzag like a real board', () {
      expect(squareToCell(1), (0, 0));
      expect(squareToCell(10), (9, 0));
      expect(squareToCell(11), (9, 1));
      expect(squareToCell(20), (0, 1));
      expect(squareToCell(21), (0, 2));
      expect(squareToCell(100), (0, 9));
      final cells = {for (var s = 1; s <= 100; s++) squareToCell(s)};
      expect(cells.length, 100);
    });
  });

  group('rules', () {
    test('pieces start off the board and only the current player can roll', () {
      final g = _Game(3, [3, 3, 3]);
      expect(g.positions.values.every((p) => p == 0), isTrue);
      final other = g.order.firstWhere((id) => id != g.turn);
      expect(() => g.roll(other), throwsA(isA<InvalidActionException>()));
      expect(() => g.logic.onAction(g.turn, {}),
          throwsA(isA<InvalidActionException>()));
    });

    test('turns rotate through everyone in order', () {
      final g = _Game(4, [2, 2, 2, 2, 2, 2, 2, 2]);
      final order = g.order;
      final seen = <String>[];
      for (var i = 0; i < 8; i++) {
        seen.add(g.turn);
        g.roll();
      }
      expect(seen, [...order, ...order]);
    });

    test('a plain move updates position and records the move', () {
      final g = _Game(2, [5]);
      final mover = g.turn;
      g.roll();
      expect(g.positions[mover], 5);
      final last = g.state['lastMove'] as Map;
      expect(last['die'], 5);
      expect(last['from'], 0);
      expect(last['to'], 5);
      expect(last['kind'], isNull);
      expect(g.state['moves'], 1);
    });

    test('landing on a ladder foot climbs', () {
      // 1 -> 38 (ladder foot at square 1).
      final g = _Game(2, [1]);
      final mover = g.turn;
      g.roll();
      expect(g.positions[mover], 38);
      expect((g.state['lastMove'] as Map)['kind'], 'ladder');
      expect((g.state['lastMove'] as Map)['landed'], 1);
    });

    test('landing on a snake head slides down', () {
      // Walk to 16 with small rolls (each player alternates; give the other
      // player harmless 2s): mover goes 4->(ladder)14, then 2 -> 16 -> 6.
      final g = _Game(2, [4, 2, 2, 2]);
      final mover = g.turn;
      g.roll(); // mover: 4 -> ladder -> 14
      expect(g.positions[mover], 14);
      g.roll(); // other
      g.roll(); // mover: 14 + 2 = 16 -> snake -> 6
      expect(g.positions[mover], 6);
      final last = g.state['lastMove'] as Map;
      expect(last['kind'], 'snake');
      expect(last['landed'], 16);
    });

    test('exact roll needed to finish; overshoot stays put', () {
      final logic = SnakesLaddersLogic(
        _players(2),
        7,
        dice: _Dice([4, 1, 3]),
        startPositions: {'p0': 97, 'p1': 97, 'p2': 0},
      );
      Map<String, dynamic> state() => logic.stateFor('p0');
      final first = state()['turn'] as String;
      final second = (state()['order'] as List).cast<String>().firstWhere(
            (id) => id != first,
          );
      // Both on 97. First rolls 4 (101): too many, stays on 97.
      logic.onAction(first, {'roll': true});
      expect((state()['positions'] as Map)[first], 97);
      expect((state()['lastMove'] as Map)['blocked'], isTrue);
      expect(logic.result, isNull);
      // Second rolls 1 -> 98 is a snake head, slides to 78.
      logic.onAction(second, {'roll': true});
      expect((state()['positions'] as Map)[second], 78);
      // First rolls exactly 3 -> 100 and wins.
      logic.onAction(first, {'roll': true});
      expect(logic.result?.winners, [first]);
      expect(state()['turn'], isNull);
      expect(() => logic.onAction(second, {'roll': true}),
          throwsA(isA<InvalidActionException>()));
    });

    test('reaching 100 by the 80 ladder also wins', () {
      final logic = SnakesLaddersLogic(
        _players(2),
        7,
        dice: _Dice([3]),
        startPositions: {'p0': 77, 'p1': 77},
      );
      final first = logic.stateFor('p0')['turn'] as String;
      logic.onAction(first, {'roll': true}); // 77 + 3 = 80 -> ladder -> 100
      expect(logic.result?.winners, [first]);
      expect((logic.stateFor('p0')['lastMove'] as Map)['kind'], 'ladder');
    });
  });

  group('players leaving', () {
    test('leaving on your turn passes the turn to the next player', () {
      final g = _Game(3, [2, 2]);
      final order = g.order;
      expect(g.turn, order[0]);
      g.logic.onPlayerLeft(order[0]);
      expect(g.order, [order[1], order[2]]);
      expect(g.turn, order[1]);
    });

    test('leaving earlier in the order keeps the same player up', () {
      final g = _Game(4, [2, 2]);
      final order = g.order;
      g.roll(); // order[0]
      g.roll(); // order[1]; now order[2]'s turn
      expect(g.turn, order[2]);
      g.logic.onPlayerLeft(order[0]);
      expect(g.turn, order[2]);
      g.logic.onPlayerLeft(order[3]);
      expect(g.turn, order[2]);
      expect(g.order, [order[1], order[2]]);
    });

    test('the last player standing wins', () {
      final g = _Game(2, []);
      final order = g.order;
      g.logic.onPlayerLeft(order[0]);
      expect(g.logic.result?.winners, [order[1]]);
    });
  });

  test('definition allows 2-8 players and is turn based', () {
    const d = SnakesLadders();
    expect(d.minPlayers, 2);
    expect(d.maxPlayers, 8);
    expect(d.syncMode, SyncMode.turnBased);
    final logic = d.createLogic(_players(8), 3, const {});
    expect((logic.stateFor('p0')['order'] as List).length, 8);
  });
}
