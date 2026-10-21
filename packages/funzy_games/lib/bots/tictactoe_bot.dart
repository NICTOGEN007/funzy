import 'package:funzy_core/funzy_core.dart';

const _lines = [
  [0, 1, 2], [3, 4, 5], [6, 7, 8], // rows
  [0, 3, 6], [1, 4, 7], [2, 5, 8], // columns
  [0, 4, 8], [2, 4, 6], // diagonals
];

/// Tic-Tac-Toe is solved, so Hard plays perfectly (it can't be beaten, only
/// drawn). Easier levels play the best move only some of the time.
class TicTacToeBot extends BotBrain {
  TicTacToeBot(super.difficulty, [super.random]);

  double get _blunder => switch (difficulty) {
        Difficulty.easy => 0.55,
        Difficulty.medium => 0.2,
        Difficulty.hard => 0.0,
      };

  @override
  Map<String, dynamic>? decide(Map<String, dynamic> state, String me) {
    // 0 empty, 1 me, 2 them.
    final board = [
      for (final c in state['board'] as List) c == null ? 0 : (c == me ? 1 : 2),
    ];
    final free = [
      for (var i = 0; i < 9; i++)
        if (board[i] == 0) i,
    ];
    if (free.isEmpty) return null;
    if (chance(_blunder)) return {'cell': pick(free)};

    var best = -2;
    final bestCells = <int>[];
    for (final cell in free) {
      board[cell] = 1;
      final score = -_value(board, 2);
      board[cell] = 0;
      if (score > best) {
        best = score;
        bestCells
          ..clear()
          ..add(cell);
      } else if (score == best) {
        bestCells.add(cell);
      }
    }
    return {'cell': pick(bestCells)};
  }

  /// Result for [player] to move: 1 win, 0 draw, -1 loss, with best play.
  int _value(List<int> b, int player) {
    final other = 3 - player;
    for (final l in _lines) {
      if (b[l[0]] == other && b[l[1]] == other && b[l[2]] == other) return -1;
    }
    var best = -2;
    for (var i = 0; i < 9; i++) {
      if (b[i] != 0) continue;
      b[i] = player;
      final v = -_value(b, other);
      b[i] = 0;
      if (v > best) best = v;
    }
    return best == -2 ? 0 : best;
  }
}
