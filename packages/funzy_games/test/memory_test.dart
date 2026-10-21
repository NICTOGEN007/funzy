import 'dart:math';

import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';
import 'package:test/test.dart';

void main() {
  PlayerInfo p(String id) => PlayerInfo(id: id, name: id);
  const second = Duration(seconds: 1);

  /// A started game, past the opening glimpse of the cards.
  MemoryLogic newGame([int n = 2, MemoryMode mode = MemoryBoard.normal]) {
    final g = MemoryLogic(
      [for (var i = 0; i < n; i++) p('p$i')],
      5,
      rng: Random(1),
      mode: mode,
    );
    g.tick(MemoryBoard.preview + const Duration(milliseconds: 10));
    return g;
  }

  String turn(MemoryLogic g) => g.stateFor('p0')['turn'] as String;
  List<int> cards(MemoryLogic g) =>
      (g.stateFor('p0')['cards'] as List).cast<int>();

  /// The host's secret layout: every card is shown during the preview, so a
  /// fresh game built from the same seeds reveals it.
  List<int> deckOf([MemoryMode mode = MemoryBoard.normal]) {
    final g = MemoryLogic([p('p0'), p('p1')], 5, rng: Random(1), mode: mode);
    return cards(g);
  }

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

  group('opening glimpse', () {
    test('every card is face up at first, then they all turn down', () {
      final g = MemoryLogic([p('p0'), p('p1')], 5, rng: Random(1));
      var s = g.stateFor('p0');
      expect(s['phase'], 'preview');
      expect(cards(g), everyElement(greaterThanOrEqualTo(0)));
      expect(cards(g), hasLength(24));

      g.tick(const Duration(milliseconds: 600));
      expect(g.stateFor('p0')['phase'], 'preview', reason: 'not a second yet');
      g.tick(const Duration(milliseconds: 500));
      s = g.stateFor('p0');
      expect(s['phase'], 'play');
      expect(cards(g), everyElement(-1));
      expect(s['turn'], isNotNull);
    });

    test('flipping is refused while the cards are on show', () {
      final g = MemoryLogic([p('p0'), p('p1')], 5, rng: Random(1));
      expect(
        () => g.onAction(turn(g), {'card': 0}),
        throwsA(isA<InvalidActionException>()),
      );
      g.tick(second);
      g.onAction(turn(g), {'card': 0}); // now it works
      expect(cards(g)[0], greaterThanOrEqualTo(0));
    });

    test('the preview is a second: one constant, not per mode', () {
      expect(MemoryBoard.preview, second);
    });
  });

  group('modes', () {
    test('easy 4x4, normal 6x4, hard 6x6 with half as many pictures', () {
      for (final (mode, cards, pairs) in [
        (MemoryBoard.easy, 16, 8),
        (MemoryBoard.normal, 24, 12),
        (MemoryBoard.hard, 36, 18),
      ]) {
        final g =
            MemoryLogic([p('p0'), p('p1')], 5, rng: Random(2), mode: mode);
        final s = g.stateFor('p0');
        final deck = (s['cards'] as List).cast<int>();
        expect(deck, hasLength(cards), reason: mode.name);
        expect(s['cols'], mode.cols);
        expect(s['rows'], mode.rows);
        expect(mode.pairs, pairs);
        // Each picture in play appears exactly twice, and is one we can draw.
        final counts = <int, int>{};
        for (final c in deck) {
          counts.update(c, (n) => n + 1, ifAbsent: () => 1);
        }
        expect(counts.length, pairs, reason: mode.name);
        expect(counts.values, everyElement(2));
        expect(counts.keys, everyElement(inInclusiveRange(0, 17)));
      }
    });

    test('the lobby option picks the mode; nonsense means normal', () {
      expect(MemoryBoard.modeFor(0), MemoryBoard.easy);
      expect(MemoryBoard.modeFor(1), MemoryBoard.normal);
      expect(MemoryBoard.modeFor(2), MemoryBoard.hard);
      for (final bad in [null, -1, 3, '2', 1.5]) {
        expect(MemoryBoard.modeFor(bad), MemoryBoard.normal, reason: '$bad');
      }
      final g = const MemoryMatch().createLogic(
        [p('a'), p('b')],
        1,
        {'mode': 2},
      );
      expect(
          ((g as MemoryLogic).stateFor('a')['cards'] as List), hasLength(36));
    });

    test('the pictures change from game to game', () {
      final a = MemoryLogic([p('a'), p('b')], 1,
          rng: Random(1), mode: MemoryBoard.easy);
      final b = MemoryLogic([p('a'), p('b')], 1,
          rng: Random(99), mode: MemoryBoard.easy);
      expect(
        (a.stateFor('a')['cards'] as List).toSet(),
        isNot((b.stateFor('a')['cards'] as List).toSet()),
      );
    });

    test('a hard game can be cleared card by card', () {
      final mode = MemoryBoard.hard;
      final deck = deckOf(mode);
      final g = newGame(2, mode);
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
      expect((g.stateFor(me)['scores'] as Map)[me], 18);
    });
  });

  group('play', () {
    test('faces stay hidden until flipped', () {
      final g = newGame();
      expect(cards(g), everyElement(-1));
      final deck = deckOf();
      g.onAction(turn(g), {'card': 4});
      expect(cards(g)[4], deck[4]);
      expect(cards(g).where((c) => c >= 0), hasLength(1));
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
      expect(
        () => g.onAction(me, {'card': 9}),
        throwsA(isA<InvalidActionException>()),
      );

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
      expect(
        () => g.onAction(other, {'card': 0}),
        throwsA(isA<InvalidActionException>()),
      );
      for (final bad in [-1, 24, '1', null]) {
        expect(
          () => g.onAction(me, {'card': bad}),
          throwsA(isA<InvalidActionException>()),
        );
      }
      g.onAction(me, {'card': 0});
      expect(
        () => g.onAction(me, {'card': 0}),
        throwsA(isA<InvalidActionException>()),
      );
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
  });
}
