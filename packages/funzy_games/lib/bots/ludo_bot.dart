import 'package:funzy_core/funzy_core.dart';

import '../ludo/board.dart';

/// Ludo. Rolling is automatic; the choice is which token to move. Easy often
/// picks at random and only notices captures and getting home; Medium scores
/// every move; Hard also sees which cells opponents could hit next turn.
class LudoBot extends BotBrain {
  LudoBot(super.difficulty, [super.random]);

  double get _random => switch (difficulty) {
        Difficulty.easy => 0.5,
        Difficulty.medium => 0.1,
        Difficulty.hard => 0.0,
      };

  @override
  Map<String, dynamic>? decide(Map<String, dynamic> state, String me) {
    if (state['phase'] == 'roll') return {'type': 'roll'};
    final movable = [for (final t in state['movable'] as List) t as int];
    if (movable.isEmpty) return null;
    if (chance(_random)) return {'type': 'move', 'token': pick(movable)};

    final die = state['die'] as int;
    final seats = {
      for (final e in (state['seats'] as Map).entries)
        e.key as String: e.value as int,
    };
    final tokens = {
      for (final e in (state['tokens'] as Map).entries)
        e.key as String: [for (final r in e.value as List) r as int],
    };
    final mySeat = seats[me]!;
    final mine = tokens[me]!;

    var best = -1e9;
    final bestTokens = <int>[];
    for (final t in movable) {
      final score = _score(me, mySeat, mine, t, die, seats, tokens);
      if (score > best) {
        best = score;
        bestTokens
          ..clear()
          ..add(t);
      } else if (score == best) {
        bestTokens.add(t);
      }
    }
    return {'type': 'move', 'token': pick(bestTokens)};
  }

  double _score(
    String me,
    int mySeat,
    List<int> mine,
    int token,
    int die,
    Map<String, int> seats,
    Map<String, List<int>> tokens,
  ) {
    final from = mine[token];
    final to = from == -1 ? 0 : from + die;
    var score = to * 0.3; // progress

    if (to == LudoBoard.home) score += 60;
    if (from == -1) score += 35;
    if (to >= LudoBoard.homeColumnStart && to < LudoBoard.home) score += 25;

    if (to <= 50) {
      final cell = LudoBoard.ringIndex(mySeat, to);
      final safe = LudoBoard.isSafe(cell);
      if (safe) score += 12;
      for (final e in tokens.entries) {
        if (e.key == me) continue;
        final seat = seats[e.key]!;
        for (final rel in e.value) {
          if (rel < 0 || rel > 50) continue;
          final theirs = LudoBoard.ringIndex(seat, rel);
          if (!safe && theirs == cell) score += 50 + rel / 2; // a capture
          if (difficulty == Difficulty.hard && !safe) {
            // Opponent tokens a few cells behind could hit us next turn.
            final behind = (cell - theirs) % LudoBoard.ringLength;
            if (behind >= 1 && behind <= 6) score -= 9;
          }
        }
      }
    }

    if (difficulty == Difficulty.hard && from >= 0 && from <= 50) {
      // Leaving a cell where we were exposed is worth something.
      final here = LudoBoard.ringIndex(mySeat, from);
      if (!LudoBoard.isSafe(here)) {
        for (final e in tokens.entries) {
          if (e.key == me) continue;
          final seat = seats[e.key]!;
          for (final rel in e.value) {
            if (rel < 0 || rel > 50) continue;
            final behind =
                (here - LudoBoard.ringIndex(seat, rel)) % LudoBoard.ringLength;
            if (behind >= 1 && behind <= 6) score += 8;
          }
        }
      }
    }
    return score;
  }
}
