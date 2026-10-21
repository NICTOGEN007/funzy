import 'package:funzy_core/funzy_core.dart';

import '../connect4/logic.dart';

const _cols = Connect4Board.cols;
const _rows = Connect4Board.rows;

/// Connect 4 by alpha-beta search. Easy only looks one move ahead (it grabs a
/// win but misses threats) and often plays at random; Hard looks six ahead.
class Connect4Bot extends BotBrain {
  Connect4Bot(super.difficulty, [super.random]);

  int get _depth => switch (difficulty) {
        Difficulty.easy => 1,
        Difficulty.medium => 4,
        Difficulty.hard => 6,
      };

  double get _random => switch (difficulty) {
        Difficulty.easy => 0.35,
        Difficulty.medium => 0.08,
        Difficulty.hard => 0.0,
      };

  /// Centre columns first: better pruning, and a sensible tie-break.
  static const _order = [3, 2, 4, 1, 5, 0, 6];

  @override
  Map<String, dynamic>? decide(Map<String, dynamic> state, String me) {
    final board = [
      for (final c in state['board'] as List) c == null ? 0 : (c == me ? 1 : 2),
    ];
    final open = [
      for (final c in _order)
        if (board[c] == 0) c,
    ];
    if (open.isEmpty) return null;
    if (chance(_random)) return {'col': pick(open)};

    var best = -1 << 30;
    final bestCols = <int>[];
    for (final col in open) {
      final cell = _drop(board, col, 1);
      final score = _wins(board, cell, 1)
          ? 1 << 20
          : -_negamax(board, _depth - 1, -(1 << 30), 1 << 30, 2);
      board[cell] = 0;
      if (score > best) {
        best = score;
        bestCols
          ..clear()
          ..add(col);
      } else if (score == best) {
        bestCols.add(col);
      }
    }
    return {'col': pick(bestCols)};
  }

  /// Score for [player] to move, looking [depth] moves ahead.
  int _negamax(List<int> b, int depth, int alpha, int beta, int player) {
    if (depth <= 0) return _eval(b, player);
    var any = false;
    var best = -1 << 30;
    for (final col in _order) {
      if (b[col] != 0) continue;
      any = true;
      final cell = _drop(b, col, player);
      final int score;
      if (_wins(b, cell, player)) {
        score = (1 << 20) + depth; // sooner wins score higher
      } else {
        score = -_negamax(b, depth - 1, -beta, -alpha, 3 - player);
      }
      b[cell] = 0;
      if (score > best) best = score;
      if (best > alpha) alpha = best;
      if (alpha >= beta) break;
    }
    return any ? best : 0;
  }

  /// Drops a disc and returns the cell it landed in.
  int _drop(List<int> b, int col, int player) {
    for (var r = _rows - 1; r >= 0; r--) {
      if (b[r * _cols + col] == 0) {
        b[r * _cols + col] = player;
        return r * _cols + col;
      }
    }
    throw StateError('column $col is full');
  }

  bool _wins(List<int> b, int cell, int player) {
    final r0 = cell ~/ _cols, c0 = cell % _cols;
    for (final (dr, dc) in const [(0, 1), (1, 0), (1, 1), (1, -1)]) {
      var run = 1;
      for (final sign in const [1, -1]) {
        var r = r0 + dr * sign, c = c0 + dc * sign;
        while (r >= 0 &&
            r < _rows &&
            c >= 0 &&
            c < _cols &&
            b[r * _cols + c] == player) {
          run++;
          r += dr * sign;
          c += dc * sign;
        }
      }
      if (run >= 4) return true;
    }
    return false;
  }

  /// A rough value of the position for [player] to move: open lines of four
  /// that are mostly theirs, minus the same for the other side, and a nudge
  /// towards the middle.
  int _eval(List<int> b, int player) {
    final other = 3 - player;
    var score = 0;
    for (var r = 0; r < _rows; r++) {
      if (b[r * _cols + 3] == player) score += 3;
      if (b[r * _cols + 3] == other) score -= 3;
    }
    for (final (dr, dc) in const [(0, 1), (1, 0), (1, 1), (1, -1)]) {
      for (var r = 0; r < _rows; r++) {
        for (var c = 0; c < _cols; c++) {
          final er = r + 3 * dr, ec = c + 3 * dc;
          if (er < 0 || er >= _rows || ec < 0 || ec >= _cols) continue;
          var mine = 0, theirs = 0;
          for (var i = 0; i < 4; i++) {
            final v = b[(r + dr * i) * _cols + c + dc * i];
            if (v == player) mine++;
            if (v == other) theirs++;
          }
          if (mine > 0 && theirs > 0) continue;
          if (mine == 3) score += 6;
          if (mine == 2) score += 2;
          if (theirs == 3) score -= 7;
          if (theirs == 2) score -= 2;
        }
      }
    }
    return score;
  }
}
