import 'dart:math';

import 'package:funzy_core/funzy_core.dart';

const _lines = [
  [0, 1, 2], [3, 4, 5], [6, 7, 8], // rows
  [0, 3, 6], [1, 4, 7], [2, 5, 8], // columns
  [0, 4, 8], [2, 4, 6], // diagonals
];

/// Two players on a 3x3 grid. Action: `{cell: 0..8}`.
class TicTacToeLogic extends GameLogic {
  TicTacToeLogic(List<PlayerInfo> players, int seed) {
    final order = [for (final p in players) p.id]..shuffle(Random(seed));
    _x = order[0];
    _o = order[1];
    _turn = _x;
  }

  late final String _x;
  late final String _o;
  late String _turn;
  final List<String?> _board = List.filled(9, null);
  GameResult? _result;

  @override
  GameResult? get result => _result;

  @override
  void onAction(String playerId, Map<String, dynamic> action) {
    if (_result != null) throw const InvalidActionException('Game is over');
    if (playerId != _turn) throw const InvalidActionException('Not your turn');
    final cell = action['cell'];
    if (cell is! int || cell < 0 || cell > 8) {
      throw const InvalidActionException('Bad cell');
    }
    if (_board[cell] != null) {
      throw const InvalidActionException('Cell is taken');
    }

    _board[cell] = playerId;
    if (_lines.any((l) => l.every((i) => _board[i] == playerId))) {
      _result = GameResult(winners: [playerId]);
    } else if (_board.every((c) => c != null)) {
      _result = const GameResult(reason: 'draw');
    } else {
      _turn = playerId == _x ? _o : _x;
    }
  }

  @override
  void onPlayerLeft(String playerId) {
    _result = GameResult(
      winners: [playerId == _x ? _o : _x],
      reason: 'opponent_left',
    );
  }

  @override
  Map<String, dynamic> stateFor(String playerId) => {
        'board': _board,
        'x': _x,
        'o': _o,
        'turn': _result == null ? _turn : null,
      };
}
