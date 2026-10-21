import 'dart:math';

import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';
import 'package:test/test.dart';

/// Hands out the dice faces in the order given (1..6), then repeats 1.
class _Dice implements Random {
  _Dice(this._faces);
  final List<int> _faces;
  int _i = 0;
  @override
  int nextInt(int max) => (_i < _faces.length ? _faces[_i++] : 1) - 1;
  @override
  bool nextBool() => false;
  @override
  double nextDouble() => 0;
}

void main() {
  PlayerInfo p(String id) => PlayerInfo(id: id, name: id);

  group('board', () {
    int dist((int, int) a, (int, int) b) =>
        (a.$1 - b.$1).abs() + (a.$2 - b.$2).abs();

    test('the ring is 52 distinct, connected cells', () {
      expect(LudoBoard.ring, hasLength(52));
      expect(LudoBoard.ring.toSet(), hasLength(52));
      var diagonals = 0;
      for (var i = 0; i < 52; i++) {
        final a = LudoBoard.ring[i], b = LudoBoard.ring[(i + 1) % 52];
        final d = max((a.$1 - b.$1).abs(), (a.$2 - b.$2).abs());
        expect(d, 1, reason: 'ring cell $i to the next');
        if (dist(a, b) == 2) diagonals++;
      }
      // Like the real board, the ring cuts the four inside corners.
      expect(diagonals, 4);
    });

    test('each home column joins the ring where its seat leaves it', () {
      for (var seat = 0; seat < 4; seat++) {
        final last = LudoBoard.ring[LudoBoard.ringIndex(seat, 50)];
        final col = LudoBoard.homeColumns[seat];
        expect(dist(last, col.first), 1, reason: 'seat $seat');
        for (var i = 0; i < 4; i++) {
          expect(dist(col[i], col[i + 1]), 1);
        }
        expect(LudoBoard.ring, isNot(contains(col.first)));
      }
    });

    test('yards and columns never overlap the ring or each other', () {
      final used = <(int, int)>{...LudoBoard.ring};
      for (final cells in [...LudoBoard.homeColumns, ...LudoBoard.yards]) {
        for (final c in cells) {
          expect(used.add(c), isTrue, reason: '$c reused');
          expect(c.$1, inInclusiveRange(0, 14));
          expect(c.$2, inInclusiveRange(0, 14));
        }
      }
    });

    test('two players sit opposite; safe cells are entries and stars', () {
      expect(LudoBoard.seatsFor(2), [0, 2]);
      expect(LudoBoard.seatsFor(4), [0, 1, 2, 3]);
      expect(LudoBoard.isSafe(0), isTrue);
      expect(LudoBoard.isSafe(8), isTrue);
      expect(LudoBoard.isSafe(13), isTrue);
      expect(LudoBoard.isSafe(5), isFalse);
    });
  });

  group('rules', () {
    LudoLogic newGame(
      List<int> dice, {
      int n = 2,
      Map<String, List<int>> start = const {},
    }) =>
        LudoLogic(
          [for (var i = 0; i < n; i++) p('p$i')],
          1,
          dice: _Dice(dice),
          start: start,
        );

    Map<String, dynamic> st(LudoLogic g) => g.stateFor('p0');
    String turn(LudoLogic g) => st(g)['turn'] as String;
    List<String> order(LudoLogic g) => (st(g)['order'] as List).cast<String>();
    List<int> tokens(LudoLogic g, String id) =>
        ((st(g)['tokens'] as Map)[id] as List).cast<int>();
    void roll(LudoLogic g) => g.onAction(turn(g), {'type': 'roll'});
    Map<String, dynamic> last(LudoLogic g) =>
        st(g)['last'] as Map<String, dynamic>;

    test('without a 6 the turn passes', () {
      final g = newGame([3]);
      final first = turn(g);
      roll(g);
      expect(last(g)['kind'], 'pass');
      expect(last(g)['die'], 3);
      expect(turn(g), isNot(first));
      expect(tokens(g, first), everyElement(-1));
    });

    test('a 6 brings the only possible token out and rolls again', () {
      final g = newGame([6]);
      final first = turn(g);
      roll(g);
      expect(tokens(g, first), [0, -1, -1, -1]);
      expect(last(g)['kind'], 'move');
      expect(last(g)['auto'], isTrue);
      expect(last(g)['bonus'], isTrue);
      expect(turn(g), first);
      expect(st(g)['phase'], 'roll');
    });

    test('with a choice, the player picks the token', () {
      final g = newGame([
        2
      ], start: {
        'p0': [5, 9, -1, -1],
        'p1': [5, 9, -1, -1],
      });
      final me = turn(g);
      roll(g);
      expect(st(g)['phase'], 'move');
      expect(st(g)['movable'], [0, 1]);
      expect(() => g.onAction(me, {'type': 'roll'}),
          throwsA(isA<InvalidActionException>()));
      expect(() => g.onAction(me, {'type': 'move', 'token': 2}),
          throwsA(isA<InvalidActionException>()));
      g.onAction(me, {'type': 'move', 'token': 1});
      expect(tokens(g, me), [5, 11, -1, -1]);
      expect(turn(g), isNot(me));
    });

    test('moving before rolling, or out of turn, is rejected', () {
      final g = newGame([2]);
      final me = turn(g);
      final other = order(g).firstWhere((i) => i != me);
      expect(() => g.onAction(me, {'type': 'move', 'token': 0}),
          throwsA(isA<InvalidActionException>()));
      expect(() => g.onAction(other, {'type': 'roll'}),
          throwsA(isA<InvalidActionException>()));
      expect(() => g.onAction(me, {'type': 'dance'}),
          throwsA(isA<InvalidActionException>()));
    });

    test('capture on a plain ring cell', () {
      // Seat 0 rel 20 -> ring 20; seat 2 rel 46 -> ring (26+46)%52 = 20.
      final probe = LudoLogic([p('p0'), p('p1')], 1, dice: _Dice([1]));
      final mover = turn(probe);
      final seats = (probe.stateFor('p0')['seats'] as Map).cast<String, int>();
      // Put the mover one step behind a cell holding the other's token.
      final other = mover == 'p0' ? 'p1' : 'p0';
      final ms = seats[mover]!, os = seats[other]!;
      const cell = 20; // plain: 20 % 13 == 7
      final moverRel = (cell - ms * 13 - 1) % 52;
      final otherRel = (cell - os * 13) % 52;
      expect(otherRel, lessThanOrEqualTo(50));
      final g = LudoLogic(
        [p('p0'), p('p1')],
        1,
        dice: _Dice([1]),
        start: {
          mover: [moverRel, -1, -1, -1],
          other: [otherRel, 3, -1, -1],
        },
      );
      g.onAction(mover, {'type': 'roll'});
      // mover has one legal move (-1 tokens need a 6): auto-played.
      final s = g.stateFor(mover);
      final t = ((s['tokens'] as Map)[other] as List).cast<int>();
      expect(t, [-1, 3, -1, -1], reason: 'victim back in the yard');
      expect((s['last'] as Map)['captured'], [
        {'player': other, 'token': 0}
      ]);
      expect(s['turn'], mover, reason: 'a capture earns another roll');
    });

    test('safe cells cannot be captured on', () {
      final probe = LudoLogic([p('p0'), p('p1')], 1, dice: _Dice([1]));
      final mover = turn(probe);
      final other = mover == 'p0' ? 'p1' : 'p0';
      final seats = (probe.stateFor('p0')['seats'] as Map).cast<String, int>();
      const cell = 21; // 21 % 13 == 8: a star
      final moverRel = (cell - seats[mover]! * 13 - 1) % 52;
      final otherRel = (cell - seats[other]! * 13) % 52;
      final g = LudoLogic([p('p0'), p('p1')], 1,
          dice: _Dice([1]),
          start: {
            mover: [moverRel, -1, -1, -1],
            other: [otherRel, -1, -1, -1],
          });
      g.onAction(mover, {'type': 'roll'});
      final t = ((g.stateFor(mover)['tokens'] as Map)[other] as List);
      expect(t.first, otherRel, reason: 'still there');
      expect(g.stateFor(mover)['turn'], other, reason: 'no bonus roll');
    });

    test('home needs the exact number', () {
      final g = newGame([
        3,
        3,
        2
      ], start: {
        'p0': [54, 56, 56, 56],
        'p1': [54, 56, 56, 56],
      });
      final me = turn(g);
      roll(g); // 3 would overshoot: 54 + 3 = 57
      expect(last(g)['kind'], 'pass');
      expect(tokens(g, me)[0], 54);
      roll(g); // other player's 3: also an overshoot
      expect(turn(g), me);
      roll(g); // 2 lands exactly
      expect(tokens(g, me)[0], 56);
    });

    test('bringing the last token home wins', () {
      final g = newGame([
        2
      ], start: {
        'p0': [56, 56, 56, 54],
        'p1': [56, 56, 56, 54],
      });
      final me = turn(g);
      roll(g);
      expect(g.result?.winners, [me]);
      expect(st(g)['turn'], isNull);
      expect(() => g.onAction(me, {'type': 'roll'}),
          throwsA(isA<InvalidActionException>()));
    });

    test('three sixes in a row forfeit the move', () {
      final g = newGame([
        6,
        6,
        6
      ], start: {
        'p0': [10, 20, -1, -1],
        'p1': [10, 20, -1, -1],
      });
      final me = turn(g);
      roll(g); // choose between two tokens
      g.onAction(me, {'type': 'move', 'token': 0});
      expect(turn(g), me);
      roll(g);
      g.onAction(me, {'type': 'move', 'token': 0});
      expect(turn(g), me);
      final before = tokens(g, me);
      roll(g); // the third 6
      expect(last(g)['reason'], 'sixes');
      expect(tokens(g, me), before);
      expect(turn(g), isNot(me));
    });

    test('leaving: the room carries on, or ends with one player left', () {
      final g = newGame([3], n: 3);
      final o = order(g);
      g.onPlayerLeft(o[1]);
      expect(order(g), [o[0], o[2]]);
      expect((st(g)['tokens'] as Map).containsKey(o[1]), isFalse);
      g.onPlayerLeft(o[0]);
      expect(g.result?.winners, [o[2]]);
      expect(g.result?.reason, 'opponent_left');
    });

    test('state is a copy', () {
      final g = newGame([3]);
      tokens(g, 'p0')[0] = 99;
      expect(tokens(g, 'p0')[0], -1);
    });
  });
}
