import 'dart:math';

import 'package:funzy_core/funzy_core.dart';
import 'package:funzy_games/bots/chess_bot.dart';
import 'package:funzy_games/funzy_games.dart';
import 'package:test/test.dart';

import 'bot_harness.dart';

const _easy = Difficulty.easy,
    _medium = Difficulty.medium,
    _hard = Difficulty.hard;

typedef _Make = GameLogic Function(List<PlayerInfo> players, int seed);

/// [games] games between [a] and [b] bots of [gameId], alternating who sits
/// first; returns (a's wins, b's wins, draws).
Future<(int, int, int)> _match(
  String gameId,
  _Make make,
  Difficulty a,
  Difficulty b,
  int games,
) async {
  var wa = 0, wb = 0, draws = 0;
  for (var i = 0; i < games; i++) {
    final ba = createBot(gameId, a, Random(i * 2 + 1))!;
    final bb = createBot(gameId, b, Random(i * 2 + 2))!;
    final played = await playBots(
      make,
      i.isEven ? {'A': ba, 'B': bb} : {'B': bb, 'A': ba},
      seed: i,
    );
    switch (played.winner) {
      case 'A':
        wa++;
      case 'B':
        wb++;
      default:
        draws++;
    }
  }
  return (wa, wb, draws);
}

/// Like [_match] for the games that run on a clock.
Future<(int, int, int)> _matchLive(
  String gameId,
  _Make make,
  Difficulty a,
  Difficulty b,
  int games,
) async {
  var wa = 0, wb = 0, draws = 0;
  for (var i = 0; i < games; i++) {
    final ba = createBot(gameId, a, Random(i * 2 + 1))!;
    final bb = createBot(gameId, b, Random(i * 2 + 2))!;
    final played = await playRealtime(
      make,
      i.isEven ? {'A': ba, 'B': bb} : {'B': bb, 'A': ba},
      seed: i,
    );
    switch (played.winner) {
      case 'A':
        wa++;
      case 'B':
        wb++;
      default:
        draws++;
    }
  }
  return (wa, wb, draws);
}

GameLogic _ttt(List<PlayerInfo> p, int s) => TicTacToeLogic(p, s);
GameLogic _c4(List<PlayerInfo> p, int s) => Connect4Logic(p, s);
GameLogic _checkers(List<PlayerInfo> p, int s) => CheckersLogic(p, s);
GameLogic _dots(List<PlayerInfo> p, int s) => DotsBoxesLogic(p, s);
GameLogic _memory(List<PlayerInfo> p, int s) =>
    MemoryLogic(p, s, rng: Random(s));
GameLogic _ludo(List<PlayerInfo> p, int s) => LudoLogic(p, s, dice: Random(s));
GameLogic _battleship(List<PlayerInfo> p, int s) => BattleshipLogic(p, s);
GameLogic _chess(List<PlayerInfo> p, int s) => ChessLogic(p, s);
GameLogic _tug(List<PlayerInfo> p, int s) => TugOfWarLogic(p, s);
GameLogic _snakeBattle(List<PlayerInfo> p, int s) =>
    SnakeBattleLogic(p, s, const {'roundsToWin': 2});
GameLogic _hockey(List<PlayerInfo> p, int s) =>
    HockeyLogic(p, s, const {'pointsToWin': 3});
GameLogic _fighters(List<PlayerInfo> p, int s) =>
    FighterLogic(p, s, const {'roundsToWin': 2});
GameLogic _snakes(List<PlayerInfo> p, int s) =>
    SnakesLaddersLogic(p, s, dice: Random(s));

void main() {
  group('registry', () {
    test('every game has a bot', () {
      for (final id in [
        'tictactoe',
        'connect4',
        'checkers',
        'dotsboxes',
        'memory',
        'ludo',
        'snakesladders',
        'chess',
        'battleship',
        'tugofwar',
        'snakebattle',
        'hockey',
        'fighters',
      ]) {
        expect(hasBot(id), isTrue, reason: id);
      }
      expect(createBot('nonsense', _hard), isNull);
    });

    test('only Snakes & Ladders has no difficulty', () {
      expect(botHasDifficulty('snakesladders'), isFalse);
      expect(botHasDifficulty('ludo'), isTrue);
    });

    test('bot names are friendly and differ by level', () {
      expect(botName(_easy, 0), isNot(botName(_hard, 0)));
      expect(botName(_easy, 0), isNot(botName(_easy, 1)));
      expect(botName(_hard, 100), isNotEmpty);
    });
  });

  group('Tic-Tac-Toe', () {
    test('Hard takes a win and blocks a loss', () async {
      TicTacToeLogic game() => TicTacToeLogic(const [
            PlayerInfo(id: 'a', name: 'a'),
            PlayerInfo(id: 'b', name: 'b'),
          ], 1);
      // Whoever is X moves first; build a position where X can win at cell 2.
      final g = game();
      final x = g.stateFor('a')['x'] as String;
      final o = g.stateFor('a')['o'] as String;
      g.onAction(x, {'cell': 0});
      g.onAction(o, {'cell': 4});
      g.onAction(x, {'cell': 1});
      // O must block cell 2.
      final bot = createBot('tictactoe', _hard, Random(1))!;
      final action = await bot.decide(g.stateFor(o), o);
      expect(action, {'cell': 2});
    });

    test('Hard never loses, and two Hards always draw', () async {
      for (final level in [_easy, _medium]) {
        final (hard, other, _) =
            await _match('tictactoe', _ttt, _hard, level, 40);
        expect(other, 0, reason: 'Hard lost to ${level.name}');
        expect(hard, greaterThan(0));
      }
      final (a, b, draws) = await _match('tictactoe', _ttt, _hard, _hard, 20);
      expect((a, b, draws), (0, 0, 20));
    });

    test('Medium beats Easy more often than not', () async {
      final (medium, easy, _) =
          await _match('tictactoe', _ttt, _medium, _easy, 40);
      expect(medium, greaterThan(easy));
    });
  });

  group('Connect 4', () {
    test('stronger levels beat weaker ones', () async {
      final (hard, easy, _) = await _match('connect4', _c4, _hard, _easy, 10);
      expect(hard, greaterThanOrEqualTo(8));
      expect(easy, lessThanOrEqualTo(1));
      final (medium, easy2, _) =
          await _match('connect4', _c4, _medium, _easy, 10);
      expect(medium, greaterThan(easy2));
    });

    test('Hard blocks an open three', () async {
      final g = Connect4Logic(const [
        PlayerInfo(id: 'a', name: 'a'),
        PlayerInfo(id: 'b', name: 'b'),
      ], 2);
      final s = g.stateFor('a');
      final first = s['first'] as String, second = s['second'] as String;
      // first stacks 0,1,2 on the bottom row; second plays elsewhere.
      g.onAction(first, {'col': 0});
      g.onAction(second, {'col': 6});
      g.onAction(first, {'col': 1});
      g.onAction(second, {'col': 6});
      g.onAction(first, {'col': 2});
      final bot = createBot('connect4', _hard, Random(1))!;
      expect(await bot.decide(g.stateFor(second), second), {'col': 3});
    });
  });

  group('Checkers', () {
    test('stronger levels beat weaker ones', () async {
      final (hard, easy, _) =
          await _match('checkers', _checkers, _hard, _easy, 8);
      expect(hard, greaterThanOrEqualTo(6));
      expect(easy, lessThanOrEqualTo(1));
      final (h, m, _) = await _match('checkers', _checkers, _hard, _medium, 8);
      expect(h, greaterThan(m));
    });

    test('a double jump is played to the end, one hop at a time', () async {
      // A man on 56 jumps 49 to land on 42, then jumps 35 to land on 28.
      final board = List.filled(64, 0);
      board[56] = Checker.firstMan;
      board[49] = Checker.secondMan;
      board[35] = Checker.secondMan;
      board[1] = Checker.secondMan; // keeps the opponent alive elsewhere
      final g = CheckersLogic(
        const [PlayerInfo(id: 'a', name: 'a'), PlayerInfo(id: 'b', name: 'b')],
        1,
        board: board,
      );
      final first = g.stateFor('a')['first'] as String;
      final bot = createBot('checkers', _medium, Random(1))!;
      var hops = 0;
      while (g.stateFor(first)['turn'] == first && g.result == null) {
        g.onAction(first, (await bot.decide(g.stateFor(first), first))!);
        hops++;
        expect(hops, lessThan(5));
      }
      expect(hops, 2, reason: 'both hops of the chain');
      final after = g.stateFor(first)['board'] as List;
      expect(after[49], 0);
      expect(after[35], 0);
      expect(after[28], Checker.firstMan);
    });
  });

  group('Dots & Boxes', () {
    test('every level takes a box that is free', () async {
      for (final level in [_medium, _hard]) {
        final g = DotsBoxesLogic(const [
          PlayerInfo(id: 'a', name: 'a'),
          PlayerInfo(id: 'b', name: 'b'),
        ], 1);
        final s = g.stateFor('a');
        final order = (s['order'] as List).cast<String>();
        // Three sides of box 0: top, left, right, with the player to move
        // owed the bottom (line 5) to close it. Pass turns with far lines.
        final lines = [
          DotsBoard.horizontal(0, 0),
          DotsBoard.vertical(0, 0),
          DotsBoard.vertical(0, 1),
        ];
        final fillers = [
          DotsBoard.horizontal(5, 4),
          DotsBoard.horizontal(5, 3),
          DotsBoard.horizontal(5, 2),
        ];
        var turn = 0;
        for (var i = 0; i < 3; i++) {
          g.onAction(order[turn % 2], {'line': lines[i]});
          turn++;
          if (i < 2) {
            g.onAction(order[turn % 2], {'line': fillers[i]});
            turn++;
          }
        }
        final mover = g.stateFor('a')['turn'] as String;
        final bot = createBot('dotsboxes', level, Random(3))!;
        final action = await bot.decide(g.stateFor(mover), mover);
        expect(action, {'line': DotsBoard.horizontal(1, 0)},
            reason: level.name);
      }
    });

    test('Medium beats Easy; Hard beats Easy', () async {
      final (medium, easy, _) =
          await _match('dotsboxes', _dots, _medium, _easy, 10);
      expect(medium, greaterThanOrEqualTo(8));
      expect(easy, lessThanOrEqualTo(1));
      final (hard, easy2, _) =
          await _match('dotsboxes', _dots, _hard, _easy, 4);
      expect(hard, greaterThanOrEqualTo(3));
      expect(easy2, lessThanOrEqualTo(1));
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  group('Memory Match', () {
    test('the more it remembers, the better it does', () async {
      final (hard, easy, _) = await _match('memory', _memory, _hard, _easy, 30);
      expect(hard, greaterThanOrEqualTo(24));
      final (medium, easy2, _) =
          await _match('memory', _memory, _medium, _easy, 30);
      expect(medium, greaterThan(easy2 * 2));
      final (hard2, medium2, _) =
          await _match('memory', _memory, _hard, _medium, 30);
      expect(hard2, greaterThan(medium2 * 2));
    });

    test('it never acts during the preview or while a miss is showing', () {
      final bot = createBot('memory', _hard)!;
      final base = {
        'turn': 'me',
        'cards': [0, 0, -1, -1],
        'matched': [false, false, false, false],
        'up': <int>[],
      };
      expect(
          bot.wantsToAct({...base, 'phase': 'preview', 'peeking': false}, 'me'),
          isFalse);
      expect(bot.wantsToAct({...base, 'phase': 'play', 'peeking': true}, 'me'),
          isFalse);
      expect(bot.wantsToAct({...base, 'phase': 'play', 'peeking': false}, 'me'),
          isTrue);
    });
  });

  group('Ludo', () {
    test('Hard beats Easy, and Medium beats Easy', () async {
      final (hard, easy, _) = await _match('ludo', _ludo, _hard, _easy, 60);
      expect(hard, greaterThanOrEqualTo(40));
      final (medium, easy2, _) =
          await _match('ludo', _ludo, _medium, _easy, 60);
      expect(medium, greaterThan(easy2));
    });

    test('four bots at one table finish a game', () async {
      final played = await playBots(_ludo, {
        for (var i = 0; i < 4; i++) 'p$i': createBot('ludo', _hard, Random(i))!,
      });
      expect(played.result.winners, hasLength(1));
    });
  });

  group('Snakes & Ladders', () {
    test('eight bots finish a game', () async {
      final played = await playBots(_snakes, {
        for (var i = 0; i < 8; i++)
          'p$i': createBot('snakesladders', _easy, Random(i))!,
      });
      expect(played.result.winners, hasLength(1));
    });
  });

  group('more than two players', () {
    test('Memory with four bots and Dots with three finish', () async {
      final memory = await playBots(_memory, {
        for (var i = 0; i < 4; i++)
          'p$i': createBot('memory', _medium, Random(i))!,
      });
      expect(memory.steps, greaterThan(0));
      final dots = await playBots(_dots, {
        for (var i = 0; i < 3; i++)
          'p$i': createBot('dotsboxes', _medium, Random(i))!,
      });
      expect(dots.steps, greaterThan(0));
    });
  });

  group('Battleship', () {
    test('stronger levels sink the fleet in fewer shots', () async {
      final (hard, easy, _) =
          await _match('battleship', _battleship, _hard, _easy, 30);
      expect(hard, greaterThanOrEqualTo(24));
      final (medium, easy2, _) =
          await _match('battleship', _battleship, _medium, _easy, 30);
      expect(medium, greaterThan(easy2 * 2));
      final (hard2, medium2, _) =
          await _match('battleship', _battleship, _hard, _medium, 30);
      expect(hard2, greaterThan(medium2));
    });

    test('it places a legal fleet in secret and never fires twice at a cell',
        () async {
      // The harness would throw on an illegal fleet or a repeated shot.
      final played = await playBots(_battleship, {
        'A': createBot('battleship', _hard, Random(1))!,
        'B': createBot('battleship', _hard, Random(2))!,
      });
      expect(played.result.winners, hasLength(1));
    });

    test('Hard finishes off a ship it has found', () async {
      final bot = createBot('battleship', _hard, Random(1))!;
      // Two hits in a row at cells 33 and 34 and nothing sunk: the next shot
      // has to be on that line (32 or 35), not somewhere random.
      final state = {
        'phase': 'battle',
        'turn': 'me',
        'placed': {'me': true, 'foe': true},
        'theirs': {
          'hits': [33, 34],
          'misses': <int>[],
          'sunk': <List<int>>[],
        },
      };
      final action = await bot.decide(state, 'me');
      expect([32, 35], contains(action!['cell']));
    });

    test('it waits for the other side to place, then for its turn', () {
      final bot = createBot('battleship', _easy)!;
      Map<String, dynamic> state(String phase, Object? turn, bool placed) => {
            'phase': phase,
            'turn': turn,
            'placed': {'me': placed},
          };
      expect(bot.wantsToAct(state('placing', null, false), 'me'), isTrue);
      expect(bot.wantsToAct(state('placing', null, true), 'me'), isFalse);
      expect(bot.wantsToAct(state('battle', 'me', true), 'me'), isTrue);
      expect(bot.wantsToAct(state('battle', 'foe', true), 'me'), isFalse);
    });
  });

  group('Chess', () {
    test('the state carries what a player needs to see the exact position', () {
      final g = ChessLogic(const [
        PlayerInfo(id: 'a', name: 'a'),
        PlayerInfo(id: 'b', name: 'b'),
      ], 1);
      final s = g.stateFor('a');
      expect(s['castle'], [true, true, true, true]);
      expect(s['enPassant'], -1);
      final white = s['white'] as String;
      g.onAction(white, {'from': 52, 'to': 36}); // e2-e4
      final after = g.stateFor('a');
      expect(after['enPassant'], 44, reason: 'e3 may be taken en passant');
      expect(after['halfmove'], 0);
    });

    test('Hard plays the mate in one', () async {
      final position = ChessPosition.parse(const [
        '......k.',
        '.....ppp',
        '........',
        '........',
        '........',
        '........',
        '........',
        'R.....K.',
      ]);
      final g = ChessLogic(const [
        PlayerInfo(id: 'a', name: 'a'),
        PlayerInfo(id: 'b', name: 'b'),
      ], 1, position: position);
      final white = g.stateFor('a')['white'] as String;
      final bot = createBot('chess', _hard, Random(1))!;
      final action = await bot.decide(g.stateFor(white), white);
      expect(action, {'from': 56, 'to': 0}); // Ra1-a8#
      g.onAction(white, action!);
      expect(g.result?.reason, 'checkmate');
    });

    test('Hard takes a rook that nothing guards', () async {
      // White's queen on a1 and black's rook on a8 face each other on the
      // open file, and nothing guards the rook.
      final position = ChessPosition.parse(const [
        'r...k...',
        '........',
        '........',
        '........',
        '........',
        '........',
        '........',
        'Q...K...',
      ]);
      final g = ChessLogic(const [
        PlayerInfo(id: 'a', name: 'a'),
        PlayerInfo(id: 'b', name: 'b'),
      ], 1, position: position);
      final white = g.stateFor('a')['white'] as String;
      final bot = createBot('chess', _hard, Random(1))!;
      final action = await bot.decide(g.stateFor(white), white);
      expect(action, {'from': 56, 'to': 0});
    });

    test('a deeper search beats a shallower one', () async {
      Future<(int, int)> run(Difficulty strong, int deep, int shallow) async {
        var wins = 0, losses = 0;
        for (var i = 0; i < 4; i++) {
          final a = ChessBot(strong, Random(i), deep, false);
          final b = ChessBot(Difficulty.easy, Random(i + 9), shallow, false);
          final played = await playBots(
            _chess,
            i.isEven ? {'A': a, 'B': b} : {'B': b, 'A': a},
            seed: i,
          );
          if (played.winner == 'A') wins++;
          if (played.winner == 'B') losses++;
        }
        return (wins, losses);
      }

      final (w3, l3) = await run(_hard, 3, 1);
      expect(w3, greaterThanOrEqualTo(3));
      expect(l3, 0);
      final (w2, l2) = await run(_medium, 2, 1);
      expect(w2, greaterThanOrEqualTo(3));
      expect(l2, 0);
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('every level answers within its time limit, with a legal move',
        () async {
      for (final level in Difficulty.values) {
        final g = ChessLogic(const [
          PlayerInfo(id: 'a', name: 'a'),
          PlayerInfo(id: 'b', name: 'b'),
        ], 1);
        final white = g.stateFor('a')['white'] as String;
        final bot = createBot('chess', level, Random(1))!;
        final sw = Stopwatch()..start();
        final action = await bot.decide(g.stateFor(white), white);
        expect(action, isNotNull, reason: level.name);
        // Generous: the isolate needs starting and CI machines are slow.
        expect(sw.elapsedMilliseconds, lessThan(6000), reason: level.name);
        g.onAction(white, action!); // throws if it is not legal
      }
    });
  });

  group('Tug of War', () {
    test('the faster the tapper, the better', () async {
      final (hard, easy, _) =
          await _matchLive('tugofwar', _tug, _hard, _easy, 10);
      expect(hard, greaterThanOrEqualTo(9));
      final (medium, easy2, _) =
          await _matchLive('tugofwar', _tug, _medium, _easy, 10);
      expect(medium, greaterThanOrEqualTo(9));
      final (hard2, medium2, _) =
          await _matchLive('tugofwar', _tug, _hard, _medium, 10);
      expect(hard2, greaterThan(medium2));
      expect(easy2, lessThanOrEqualTo(1));
    });

    test('no bot taps faster than the game counts', () async {
      // The host ignores taps past 9 a second; a bot over that would be
      // wasting effort, and it would mean the rates were mis-set.
      for (final level in Difficulty.values) {
        final bot = createBot('tugofwar', level, Random(1))! as dynamic;
        var clock = 30.0, taps = 0;
        bot.reset();
        for (var i = 0; i < 30 * 10; i++) {
          clock -= 1 / 30;
          final action = bot.decide({'clock': clock, 'phase': 'play'}, 'me');
          if (action != null) taps++;
        }
        expect(taps / 10, lessThan(9), reason: level.name);
      }
    });

    test('a table of eight bots finishes', () async {
      final played = await playRealtime(_tug, {
        for (var i = 0; i < 8; i++)
          'p$i': createBot('tugofwar', i.isEven ? _hard : _easy, Random(i))!,
      });
      expect(played.result.winners, isNotEmpty);
    });
  });

  group('Snake Battle', () {
    test('stronger levels win more rounds', () async {
      final (hard, easy, _) =
          await _matchLive('snakebattle', _snakeBattle, _hard, _easy, 12);
      expect(hard, greaterThanOrEqualTo(10));
      final (medium, easy2, _) =
          await _matchLive('snakebattle', _snakeBattle, _medium, _easy, 12);
      expect(medium, greaterThanOrEqualTo(10));
      final (hard2, medium2, _) =
          await _matchLive('snakebattle', _snakeBattle, _hard, _medium, 4);
      expect(hard2, greaterThanOrEqualTo(3));
      expect(easy + easy2 + medium2, lessThanOrEqualTo(5));
    });

    test('Hard does not steer into a wall it can see', () async {
      // A lone snake heading straight at the right wall, one cell from it:
      // the only live choices are up or down, never on.
      final bot = createBot('snakebattle', _hard, Random(1))!;
      final head = SnakeArena.cell(SnakeArena.cols - 1, 10);
      final state = {
        't': 5.0,
        'phase': 'play',
        'snakes': [
          {
            'id': 'me',
            'a': true,
            'c': [head, head - 1, head - 2],
            'd': 'r',
            'nd': 'r',
            'g': 0,
          },
        ],
        'food': <int>[],
      };
      expect(bot.wantsToAct(state, 'me'), isTrue);
      final action = await bot.decide(state, 'me');
      expect(['u', 'd'], contains(action!['dir']));
    });

    test('three, four and six snakes at one table finish', () async {
      for (final n in [3, 4, 6]) {
        final played = await playRealtime(_snakeBattle, {
          for (var i = 0; i < n; i++)
            'p$i': createBot('snakebattle', _medium, Random(i + n))!,
        });
        expect(played.steps, greaterThan(0), reason: '$n snakes');
      }
    });
  });

  group('Glow Hockey', () {
    test('stronger levels win', () async {
      final (hard, easy, _) =
          await _matchLive('hockey', _hockey, _hard, _easy, 8);
      expect(hard, greaterThanOrEqualTo(7));
      final (medium, easy2, _) =
          await _matchLive('hockey', _hockey, _medium, _easy, 8);
      expect(medium, greaterThanOrEqualTo(7));
      final (hard2, medium2, _) =
          await _matchLive('hockey', _hockey, _hard, _medium, 8);
      expect(hard2, greaterThan(medium2));
      expect(easy + easy2, lessThanOrEqualTo(2));
    });

    test('a 2 against 2 table of bots finishes', () async {
      final played = await playRealtime(
        _hockey,
        {
          'p0': createBot('hockey', _hard, Random(1))!,
          'p1': createBot('hockey', _medium, Random(2))!,
          'p2': createBot('hockey', _hard, Random(3))!,
          'p3': createBot('hockey', _medium, Random(4))!,
        },
        maxSeconds: 1500,
      );
      expect(played.result.winners, isNotEmpty);
    });

    test('it never sends a spot outside its own half', () async {
      final bot = createBot('hockey', _hard, Random(1))!;
      final logic = HockeyLogic(
          const [
            PlayerInfo(id: 'a', name: 'a'),
            PlayerInfo(id: 'b', name: 'b'),
          ],
          1,
          const {'pointsToWin': 1});
      for (var i = 0; i < 30 * 20; i++) {
        final state = logic.stateFor('a');
        bot.observe(state, 'a');
        final action = await bot.decide(state, 'a');
        if (action != null) {
          final zone = (state['zone'] as List).cast<double>();
          expect(action['x'], inInclusiveRange(zone[0], zone[1]));
          expect(action['y'], inInclusiveRange(zone[2], zone[3]));
          logic.onAction('a', action);
        }
        logic.tick(const Duration(microseconds: 33333));
      }
    });
  });

  group('Funzy Fighters', () {
    test('both bots choose a fighter and lock in, then fight', () async {
      final logic = FighterLogic(const [
        PlayerInfo(id: 'a', name: 'a'),
        PlayerInfo(id: 'b', name: 'b'),
      ], 1);
      expect(logic.stateFor('a')['phase'], 'select');
      final brains = {
        'a': createBot('fighters', _hard, Random(1))!,
        'b': createBot('fighters', _easy, Random(2))!,
      };
      for (var i = 0; i < 30 * 5; i++) {
        for (final e in brains.entries) {
          final state = logic.stateFor(e.key);
          e.value.observe(state, e.key);
          final action = e.value.wantsToAct(state, e.key)
              ? await e.value.decide(state, e.key)
              : null;
          if (action != null) logic.onAction(e.key, action);
        }
        logic.tick(const Duration(microseconds: 33333));
      }
      expect(logic.stateFor('a')['phase'], isNot('select'));
    });

    test('the bots do not all pick the same fighter', () async {
      final picks = <int>{};
      for (var seed = 0; seed < 12; seed++) {
        final logic = FighterLogic(const [
          PlayerInfo(id: 'a', name: 'a'),
          PlayerInfo(id: 'b', name: 'b'),
        ], seed);
        final bot = createBot('fighters', _medium, Random(seed))!;
        for (var i = 0; i < 5; i++) {
          final state = logic.stateFor('a');
          final action = await bot.decide(state, 'a');
          if (action != null) logic.onAction('a', action);
        }
        picks.add(logic.stateFor('a')['fighters'][0]['st'] as int);
      }
      expect(picks.length, greaterThanOrEqualTo(3));
    });

    test('stronger levels win', () async {
      final (hard, easy, _) =
          await _matchLive('fighters', _fighters, _hard, _easy, 6);
      expect(hard, greaterThanOrEqualTo(5));
      final (medium, easy2, _) =
          await _matchLive('fighters', _fighters, _medium, _easy, 6);
      expect(medium, greaterThanOrEqualTo(5));
      final (hard2, medium2, _) =
          await _matchLive('fighters', _fighters, _hard, _medium, 6);
      expect(hard2, greaterThanOrEqualTo(5));
      expect(easy + easy2 + medium2, lessThanOrEqualTo(3));
    });

    test('a bot lets go of its keys when the round ends', () async {
      final bot = createBot('fighters', _hard, Random(1))!;
      final fighting = {
        't': 10.0,
        'me': 0,
        'phase': 'fight',
        'fireballs': <Map>[],
        'fighters': [
          {
            'id': 'me',
            'x': 0.8,
            'y': 0,
            'face': 1,
            's': 'idle',
            't': 1.0,
            'mt': 0,
            'st': 0,
            'dk': false,
            'm': '',
            'cr': false,
            'lk': true,
          },
          {
            'id': 'foe',
            'x': 1.6,
            'y': 0,
            'face': -1,
            's': 'idle',
            't': 1.0,
            'mt': 0,
            'st': 1,
            'dk': false,
            'm': '',
            'cr': false,
            'lk': true,
          },
        ],
      };
      bot.observe(fighting, 'me');
      // Far away, so it walks: some key is held.
      final walk = await bot.decide(fighting, 'me');
      expect(walk?['type'], 'input');
      // Round over: it must let go.
      final over = {...fighting, 'phase': 'ko'};
      expect(bot.wantsToAct(over, 'me'), isTrue);
      final release = await bot.decide(over, 'me');
      expect(release, {
        'type': 'input',
        'l': false,
        'r': false,
        'd': false,
        'b': false,
      });
    });
  });
}
