import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/funzy_games.dart';
import 'package:test/test.dart';

void main() {
  PlayerInfo p(String id) => PlayerInfo(id: id, name: id);

  (DotsBoxesLogic, List<String>) newGame([int n = 2]) {
    final g = DotsBoxesLogic([for (var i = 0; i < n; i++) p('p$i')], 7);
    return (g, (g.stateFor('p0')['order'] as List).cast<String>());
  }

  String turn(DotsBoxesLogic g) => g.stateFor('p0')['turn'] as String;

  test('geometry: every box has four distinct sides, lines touch 1-2 boxes',
      () {
    for (var b = 0; b < DotsBoard.boxCount; b++) {
      expect(DotsBoard.sides(b).toSet().length, 4);
      for (final l in DotsBoard.sides(b)) {
        expect(DotsBoard.boxesOf(l), contains(b));
      }
    }
    for (var l = 0; l < DotsBoard.lineCount; l++) {
      expect(DotsBoard.boxesOf(l), isNotEmpty);
      expect(DotsBoard.boxesOf(l).length, lessThanOrEqualTo(2));
    }
    // 4 border sides of the grid touch one box; all others two.
    final single = [
      for (var l = 0; l < DotsBoard.lineCount; l++)
        if (DotsBoard.boxesOf(l).length == 1) l,
    ];
    expect(single.length, 4 * DotsBoard.size);
  });

  test('a line passes the turn; a taken line is rejected', () {
    final (g, order) = newGame();
    expect(turn(g), order[0]);
    g.onAction(order[0], {'line': 0});
    expect(turn(g), order[1]);
    expect(() => g.onAction(order[1], {'line': 0}),
        throwsA(isA<InvalidActionException>()));
    expect(() => g.onAction(order[0], {'line': 1}),
        throwsA(isA<InvalidActionException>()));
    for (final bad in [-1, 60, '3', null]) {
      expect(() => g.onAction(order[1], {'line': bad}),
          throwsA(isA<InvalidActionException>()));
    }
  });

  test('closing a box scores it and keeps the turn', () {
    final (g, _) = newGame();
    // Three sides of box 0 are spread over three turns of alternating
    // players; the player to move then closes it.
    final sides = DotsBoard.sides(0);
    g.onAction(turn(g), {'line': sides[0]});
    g.onAction(turn(g), {'line': sides[1]});
    g.onAction(turn(g), {'line': sides[2]});
    final closer = turn(g);
    g.onAction(closer, {'line': sides[3]});
    final s = g.stateFor(closer);
    expect((s['boxes'] as List)[0], closer);
    expect((s['scores'] as Map)[closer], 1);
    expect(s['turn'], closer, reason: 'another line for closing a box');
    expect(s['closed'], 1);
  });

  test('one line can close two boxes at once', () {
    final (g, order) = newGame();
    // Boxes 0 and 1 share the vertical between them.
    final shared = DotsBoard.vertical(0, 1);
    final others = {...DotsBoard.sides(0), ...DotsBoard.sides(1)}
      ..remove(shared);
    var n = 0;
    for (final l in others) {
      // Hand turns around freely; nobody closes a box before the last line.
      g.onAction(turn(g), {'line': l});
      n++;
    }
    expect(n, 6);
    final closer = turn(g);
    g.onAction(closer, {'line': shared});
    expect((g.stateFor(closer)['scores'] as Map)[closer], 2);
    expect(order, contains(closer));
  });

  test('filling the board ends the game; most boxes wins', () {
    final (g, _) = newGame();
    // Whoever moves just keeps drawing the lowest free line.
    var next = 0;
    while (g.result == null) {
      while ((g.stateFor('p0')['lines'] as List)[next] != null) {
        next++;
      }
      g.onAction(turn(g), {'line': next});
    }
    final scores = (g.stateFor('p0')['scores'] as Map).cast<String, int>();
    expect(scores.values.fold(0, (a, b) => a + b), 25);
    final top = scores.entries.reduce((a, b) => a.value >= b.value ? a : b);
    expect(g.result!.winners, [top.key], reason: '25 boxes cannot tie 2 ways');
    expect(g.stateFor('p0')['turn'], isNull);
  });

  test('leaving: turn moves on, and the last player standing wins', () {
    final (g, order) = newGame(3);
    g.onAction(order[0], {'line': 0});
    expect(turn(g), order[1]);
    g.onPlayerLeft(order[1]);
    expect(turn(g), order[2], reason: 'the next player takes the slot');
    g.onPlayerLeft(order[0]);
    expect(g.result?.winners, [order[2]]);
    expect(g.result?.reason, 'opponent_left');
  });

  test('state is a copy', () {
    final (g, _) = newGame();
    (g.stateFor('p0')['lines'] as List)[0] = 'x';
    expect((g.stateFor('p0')['lines'] as List)[0], isNull);
  });
}
