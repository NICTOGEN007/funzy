import 'dart:isolate';

import 'package:funzy_core/funzy_core.dart';

import '../dotsboxes/logic.dart';

/// Dots & Boxes. The standard approach: take boxes that are free, otherwise
/// draw a line that doesn't hand the opponent a box, and when every line does,
/// hand over as little as possible. Hard also solves the end of the game
/// exactly (including declining the last two boxes of a chain to keep
/// control), as long as the search stays small.
class DotsBoxesBot extends BotBrain {
  DotsBoxesBot(super.difficulty, [super.random]);

  static const _lines = DotsBoard.lineCount;

  double get _takeBoxes => switch (difficulty) {
        Difficulty.easy => 0.6,
        Difficulty.medium => 0.95,
        Difficulty.hard => 1.0,
      };

  double get _avoidGifts => switch (difficulty) {
        Difficulty.easy => 0.5,
        Difficulty.medium => 0.95,
        Difficulty.hard => 1.0,
      };

  @override
  Future<Map<String, dynamic>?> decide(
    Map<String, dynamic> state,
    String me,
  ) async {
    final drawn = [for (final l in state['lines'] as List) l != null];
    final free = [
      for (var l = 0; l < _lines; l++)
        if (!drawn[l]) l,
    ];
    if (free.isEmpty) return null;

    final sides = _sideCounts(drawn);
    final takes = [
      for (final l in free)
        if (_closes(l, sides) > 0) l,
    ];
    final safe = [
      for (final l in free)
        if (!_gives(l, sides)) l,
    ];

    if (difficulty == Difficulty.hard && safe.isEmpty) {
      var mask = 0;
      for (var l = 0; l < _lines; l++) {
        if (drawn[l]) mask |= 1 << l;
      }
      final exact = await _solveAsync(mask, free);
      if (exact != null) return {'line': exact};
    }

    if (takes.isNotEmpty && chance(_takeBoxes)) {
      // Prefer the line that closes two boxes at once.
      takes.sort((a, b) => _closes(b, sides).compareTo(_closes(a, sides)));
      return {'line': takes.first};
    }
    if (safe.isNotEmpty && chance(_avoidGifts)) return {'line': pick(safe)};
    if (safe.isEmpty && chance(_avoidGifts)) {
      return {'line': _cheapestSacrifice(drawn, free, sides)};
    }
    return {'line': pick(free)};
  }

  List<int> _sideCounts(List<bool> drawn) => [
        for (var b = 0; b < DotsBoard.boxCount; b++)
          DotsBoard.sides(b).where((l) => drawn[l]).length,
      ];

  /// How many boxes drawing [line] would close right now.
  int _closes(int line, List<int> sides) =>
      DotsBoard.boxesOf(line).where((b) => sides[b] == 3).length;

  /// Whether [line] leaves a box with three sides for the opponent.
  bool _gives(int line, List<int> sides) =>
      DotsBoard.boxesOf(line).any((b) => sides[b] == 2);

  /// The line that opens the shortest run of boxes for the opponent.
  int _cheapestSacrifice(List<bool> drawn, List<int> free, List<int> sides) {
    var best = 1 << 30;
    final bestLines = <int>[];
    for (final l in free) {
      final cost = _runAfter([...drawn]..[l] = true);
      if (cost < best) {
        best = cost;
        bestLines
          ..clear()
          ..add(l);
      } else if (cost == best) {
        bestLines.add(l);
      }
    }
    return pick(bestLines);
  }

  /// How many boxes someone could take in a row after [drawn], greedily.
  int _runAfter(List<bool> drawn) {
    final b = [...drawn];
    var taken = 0;
    var progress = true;
    while (progress) {
      progress = false;
      for (var box = 0; box < DotsBoard.boxCount; box++) {
        final open = DotsBoard.sides(box).where((l) => !b[l]).toList();
        if (open.length == 1) {
          b[open.first] = true;
          taken++;
          progress = true;
        }
      }
    }
    return taken;
  }
}

/// Nodes the exact endgame search may visit before we fall back.
const _budget = 150000;

/// The best line by exact search of what is left of the game, or null if the
/// position is too big. Runs in its own isolate: it can take a second.
Future<int?> _solveAsync(int mask, List<int> free) =>
    Isolate.run(() => _Solver().solve(mask, free));

class _Solver {
  int _nodes = 0;
  final Map<int, int> _memo = {};

  int? solve(int mask, List<int> free) {
    try {
      int? bestLine;
      var best = -1 << 30;
      for (final l in free) {
        final v = _gain(mask, l);
        if (v > best) {
          best = v;
          bestLine = l;
        }
      }
      return bestLine;
    } on _TooBig {
      return null;
    }
  }

  /// Net boxes the mover gains by drawing [line] in [mask], with best play.
  int _gain(int mask, int line) {
    final next = mask | (1 << line);
    var closed = 0;
    for (final b in DotsBoard.boxesOf(line)) {
      if (DotsBoard.sides(b).every((l) => next & (1 << l) != 0)) closed++;
    }
    final rest = _value(next);
    return closed > 0 ? closed + rest : -rest;
  }

  /// Best net gain for whoever moves in [mask].
  int _value(int mask) {
    final cached = _memo[mask];
    if (cached != null) return cached;
    if (++_nodes > _budget) throw _TooBig();
    var best = -1 << 30;
    for (var l = 0; l < DotsBoard.lineCount; l++) {
      if (mask & (1 << l) != 0) continue;
      final v = _gain(mask, l);
      if (v > best) best = v;
    }
    final value = best == -1 << 30 ? 0 : best;
    _memo[mask] = value;
    return value;
  }
}

class _TooBig implements Exception {}
