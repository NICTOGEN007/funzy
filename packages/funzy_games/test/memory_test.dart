import 'dart:math';

import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';
import 'package:test/test.dart';

void main() {
  PlayerInfo p(String id) => PlayerInfo(id: id, name: id);

  MemoryLogic newGame([int n = 2]) => MemoryLogic(
        [for (var i = 0; i < n; i++) p('p$i')],
        5,
        rng: Random(1),
      );

  String turn(MemoryLogic g) => g.stateFor('p0')['turn'] as String;
  List<int> cards(MemoryLogic g) =>
      (g.stateFor('p0')['cards'] as List).cast<int>();

  /// The host's secret layout, found by flipping everything in a scratch game
  /// built from the same seeds.
  List<int> deckOf() {
    final g = newGame();
    final deck = <int>[];
    for (var i = 0; i < MemoryBoard.cards; i++) {
      g.onAction(turn(g), {'card': i});
      deck.add(cards(g)[i]);
      if (i.isOdd) g.tick(const Duration(seconds: 5));
    }
    return deck;
  }

  /// Two cards with the same face, and two with different faces.
  (int, int) pairIn(List<int> deck) {
    final first = deck.indexOf(deck[0]);
    return (first, deck.indexOf(deck[0], first + 1));
  }

  (int, int) mismatchIn(List<int> deck) {
    for (var i = 1; i < deck.length; i++) {
      if (deck[i] != deck[0]) return (0, i);
    }
    throw StateError('no mismatch');
  }

  test('faces stay hidden until flipped', () {
    final g = newGame();
    expect(cards(g), everyElement(-1));
    final deck = deckOf();
    g.onAction(turn(g), {'card': 4});
    expect(cards(g)[4], deck[4]);
    expect(cards(g).where((c) => c >= 0), hasLength(1));
  });

  test('the deck holds each of the 12 symbols exactly twice', () {
    final deck = deckOf();
    for (var s = 0; s < MemoryBoard.symbols; s++) {
      expect(deck.where((c) => c == s), hasLength(2), reason: 'symbol $s');
    }
  });

  test('a match scores and keeps the turn', () {
    final deck = deckOf();
    final g = newGame();
    final me = turn(g);
    final (a, b) = pairIn(deck);
    g.onAction(me, {'card': a});
    g.onAction(me, {'card': b});
    final s = g.stateFor(me);
    expect((s['scores'] as Map)[me], 1);
    expect(s['turn'], me);
    expect((s['matched'] as List)[a], isTrue);
    expect(s['peeking'], isFalse);
    expect(cards(g)[a], deck[a], reason: 'matched cards stay up');
  });

  test('a mismatch shows both, blocks flips, then hides and passes', () {
    final deck = deckOf();
    final g = newGame();
    final me = turn(g);
    final (a, b) = mismatchIn(deck);
    g.onAction(me, {'card': a});
    g.onAction(me, {'card': b});
    var s = g.stateFor(me);
    expect(s['peeking'], isTrue);
    expect(cards(g).where((c) => c >= 0), hasLength(2));
    expect(() => g.onAction(me, {'card': 9}),
        throwsA(isA<InvalidActionException>()));

    g.tick(const Duration(milliseconds: 600));
    expect(g.stateFor(me)['peeking'], isTrue, reason: 'not yet');
    g.tick(const Duration(milliseconds: 800));
    s = g.stateFor(me);
    expect(s['peeking'], isFalse);
    expect(cards(g), everyElement(-1));
    expect(s['turn'], isNot(me));
    expect((s['scores'] as Map)[me], 0);
  });

  test('rejects wrong player, bad or already-up cards', () {
    final g = newGame();
    final me = turn(g);
    final other = me == 'p0' ? 'p1' : 'p0';
    expect(() => g.onAction(other, {'card': 0}),
        throwsA(isA<InvalidActionException>()));
    for (final bad in [-1, 24, '1', null]) {
      expect(() => g.onAction(me, {'card': bad}),
          throwsA(isA<InvalidActionException>()));
    }
    g.onAction(me, {'card': 0});
    expect(() => g.onAction(me, {'card': 0}),
        throwsA(isA<InvalidActionException>()));
  });

  test('clearing the board ends the game for the higher score', () {
    final deck = deckOf();
    final g = newGame();
    final me = turn(g);
    final done = <int>{};
    for (var i = 0; i < deck.length; i++) {
      if (done.contains(i)) continue;
      final j = deck.indexOf(deck[i], i + 1);
      g.onAction(me, {'card': i});
      g.onAction(me, {'card': j});
      done.addAll([i, j]);
    }
    expect(g.result?.winners, [me]);
    expect(g.stateFor(me)['turn'], isNull);
    expect((g.stateFor(me)['scores'] as Map)[me], 12);
  });

  test('an even split is a draw', () {
    final deck = deckOf();
    final g = newGame();
    final done = <int>{};
    for (var i = 0, pairs = 0; i < deck.length; i++) {
      if (done.contains(i)) continue;
      final j = deck.indexOf(deck[i], i + 1);
      g.onAction(turn(g), {'card': i});
      g.onAction(turn(g), {'card': j});
      done.addAll([i, j]);
      if (++pairs == 6) {
        // Hand the turn over with a deliberate mismatch.
        final rest = [
          for (var k = 0; k < deck.length; k++)
            if (!done.contains(k)) k,
        ];
        final y = rest.firstWhere((k) => deck[k] != deck[rest.first]);
        g.onAction(turn(g), {'card': rest.first});
        g.onAction(turn(g), {'card': y});
        g.tick(const Duration(seconds: 2));
      }
    }
    final scores = (g.stateFor('p0')['scores'] as Map).cast<String, int>();
    expect(scores.values.toSet(), {6});
    expect(g.result!.isDraw, isTrue);
  });

  test('the current player leaving passes the turn and clears the peek', () {
    final deck = deckOf();
    final g = newGame(3);
    final order = (g.stateFor('p0')['order'] as List).cast<String>();
    final (a, b) = mismatchIn(deck);
    g.onAction(order[0], {'card': a});
    g.onAction(order[0], {'card': b});
    g.onPlayerLeft(order[0]);
    final s = g.stateFor(order[1]);
    expect(s['turn'], order[1]);
    expect(s['peeking'], isFalse);
    expect(cards(g), everyElement(-1));
    g.onPlayerLeft(order[1]);
    expect(g.result?.winners, [order[2]]);
  });

  test('ticking with nothing to hide does nothing', () {
    final g = newGame();
    final before = g.stateFor('p0');
    g.tick(const Duration(seconds: 3));
    expect(g.stateFor('p0'), before);
  });
}
