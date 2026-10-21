import 'dart:math';

import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';
import 'package:test/test.dart';

const _players = [
  PlayerInfo(id: 'a', name: 'A'),
  PlayerInfo(id: 'b', name: 'B')
];

Map<String, dynamic> ship(int r, int c, int len, bool h) =>
    {'r': r, 'c': c, 'len': len, 'h': h};

/// Row 0..4, each ship horizontal from column 0: lengths 5,4,3,3,2.
List<Map<String, dynamic>> rows() => [
      for (final (i, len) in BattleshipBoard.fleet.indexed)
        ship(i, 0, len, true),
    ];

Map<String, dynamic> place(List<Map<String, dynamic>> ships) =>
    {'type': 'place', 'ships': ships};

void main() {
  (BattleshipLogic, String, String) newGame() {
    final g = BattleshipLogic(_players, 1);
    final order = (g.stateFor('a')['players'] as List).cast<String>();
    return (g, order[0], order[1]);
  }

  /// Both fleets placed in `rows()`; [first] shoots first.
  (BattleshipLogic, String, String) battle() {
    final (g, first, second) = newGame();
    g.onAction(first, place(rows()));
    g.onAction(second, place(rows()));
    return (g, first, second);
  }

  void fire(BattleshipLogic g, String who, int r, int c) =>
      g.onAction(who, {'type': 'fire', 'cell': r * 10 + c});

  group('placing', () {
    test('both fleets in starts the battle; the first player shoots first', () {
      final (g, first, second) = newGame();
      expect(g.stateFor(first)['phase'], 'placing');
      expect(g.stateFor(first)['turn'], isNull);
      g.onAction(second, place(rows()));
      expect(g.stateFor(first)['phase'], 'placing');
      expect(g.stateFor(first)['placed'], {first: false, second: true});
      g.onAction(first, place(rows()));
      final s = g.stateFor(first);
      expect(s['phase'], 'battle');
      expect(s['turn'], first);
    });

    test('rejects a bad fleet', () {
      final (g, first, _) = newGame();
      Matcher bad = throwsA(isA<InvalidActionException>());
      expect(() => g.onAction(first, place(rows().sublist(1))), bad,
          reason: 'four ships');
      expect(
          () => g.onAction(
              first, place([...rows().sublist(0, 4), ship(4, 0, 4, true)])),
          bad,
          reason: 'wrong lengths');
      expect(
          () => g.onAction(
              first,
              place([
                ship(0, 0, 5, true),
                ...rows().sublist(1, 4),
                ship(0, 4, 2, true)
              ])),
          bad,
          reason: 'overlap on row 0');
      expect(
          () => g.onAction(
              first, place([...rows().sublist(0, 4), ship(4, 9, 2, true)])),
          bad,
          reason: 'off the right edge');
      expect(
          () => g.onAction(
              first, place([...rows().sublist(0, 4), ship(9, 0, 2, false)])),
          bad,
          reason: 'off the bottom');
      expect(() => g.onAction(first, {'type': 'place', 'ships': 'x'}), bad);
      expect(
          () => g.onAction(
              first,
              place([
                for (final _ in rows()) {'r': 'a'}
              ])),
          bad);
      expect(g.stateFor(first)['placed'], {'a': false, 'b': false});
    });

    test('a fleet cannot be placed twice, and firing waits for both', () {
      final (g, first, second) = newGame();
      g.onAction(first, place(rows()));
      expect(() => g.onAction(first, place(rows())),
          throwsA(isA<InvalidActionException>()));
      expect(
          () => fire(g, first, 0, 0), throwsA(isA<InvalidActionException>()));
      expect(() => g.onAction(second, {'type': 'dance'}),
          throwsA(isA<InvalidActionException>()));
    });

    test('the random fleet is always legal', () {
      final rng = Random(5);
      for (var i = 0; i < 50; i++) {
        final (g, first, _) = newGame();
        g.onAction(first, place(BattleshipBoard.randomFleet(rng)));
        expect(g.stateFor(first)['placed'], containsPair(first, true));
      }
    });
  });

  group('battle', () {
    test('a miss, a hit and a sinking; every shot passes the turn', () {
      final (g, first, second) = battle();
      fire(g, first, 9, 9); // miss
      var s = g.stateFor(first);
      expect((s['last'] as Map)['result'], 'miss');
      expect(s['turn'], second);
      expect((s['theirs'] as Map)['misses'], [99]);

      fire(g, second, 4, 0); // second hits first's destroyer (row 4, len 2)
      s = g.stateFor(second);
      expect((s['last'] as Map)['result'], 'hit');
      expect((s['theirs'] as Map)['hits'], [40]);
      expect(s['turn'], first);

      fire(g, first, 4, 0); // first hits second's destroyer
      fire(g, second, 4, 1); // second sinks first's destroyer
      s = g.stateFor(second);
      expect((s['last'] as Map)['result'], 'sunk');
      expect((s['last'] as Map)['len'], 2);
      expect((s['theirs'] as Map)['sunk'], [
        [40, 41]
      ]);
      // First sees the damage on their own board.
      expect((g.stateFor(first)['mine'] as Map)['shots'], [40, 41]);
    });

    test('only the shooter whose turn it is can fire, once per cell', () {
      final (g, first, second) = battle();
      expect(
          () => fire(g, second, 0, 0), throwsA(isA<InvalidActionException>()));
      fire(g, first, 0, 0);
      fire(g, second, 9, 9);
      expect(() => fire(g, first, 0, 0), throwsA(isA<InvalidActionException>()),
          reason: 'already fired there');
      for (final bad in [-1, 100, '5', null]) {
        expect(() => g.onAction(first, {'type': 'fire', 'cell': bad}),
            throwsA(isA<InvalidActionException>()));
      }
      expect(g.stateFor(first)['turn'], first);
    });

    test('sinking the whole fleet wins and then reveals the board', () {
      final (g, first, second) = battle();
      final cells = [
        for (final (i, len) in BattleshipBoard.fleet.indexed)
          for (var c = 0; c < len; c++) i * 10 + c,
      ];
      var spare = 99; // second fires at empty water
      for (final cell in cells) {
        expect(g.result, isNull);
        g.onAction(first, {'type': 'fire', 'cell': cell});
        if (g.result != null) break;
        g.onAction(second, {'type': 'fire', 'cell': spare--});
      }
      expect(g.result?.winners, [first]);
      final s = g.stateFor(second);
      expect(s['phase'], 'over');
      expect(s['turn'], isNull);
      expect(((s['theirs'] as Map)['ships'] as List), hasLength(5),
          reason: 'the winner\'s fleet is shown to the loser');
      expect(
          () => fire(g, second, 0, 0), throwsA(isA<InvalidActionException>()));
    });

    test('a fleet stays secret until sunk or the game ends', () {
      final (g, first, second) = battle();
      final s = g.stateFor(first);
      expect((s['theirs'] as Map)['ships'], isNull);
      expect((s['theirs'] as Map)['hits'], isEmpty);
      expect((s['mine'] as Map)['ships'], hasLength(5));
      // Nothing about the opponent's placement is in the first player's view.
      fire(g, first, 0, 0);
      expect(((g.stateFor(first)['theirs']) as Map)['sunk'], isEmpty);
    });

    test('leaving hands the win over', () {
      final (g, first, second) = battle();
      g.onPlayerLeft(second);
      expect(g.result?.winners, [first]);
      expect(g.result?.reason, 'opponent_left');
    });

    test('state is a copy', () {
      final (g, first, _) = battle();
      ((g.stateFor(first)['mine'] as Map)['ships'] as List).clear();
      expect((g.stateFor(first)['mine'] as Map)['ships'], hasLength(5));
    });
  });
}
