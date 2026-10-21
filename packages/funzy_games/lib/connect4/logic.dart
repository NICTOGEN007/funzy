import 'dart:math';

import 'package:funzy_core/funzy_core.dart';

abstract final class Connect4Board {
  static const cols = 7;
  static const rows = 6;
}

/// Two players drop discs into a 7x6 grid; four in a row wins. Action:
/// `{col: 0..6}`. The board is row-major with row 0 at the top.
class Connect4Logic extends GameLogic {
  Connect4Logic(List<PlayerInfo> players, int seed) {
    final order = [for (final p in players) p.id]..shuffle(Random(seed));
    _first = order[0];
    _second = order[1];
    _turn = _first;
  }

  late final String _first;
  late final String _second;
  late String _turn;
  final List<String?> _board =
      List.filled(Connect4Board.cols * Connect4Board.rows, null);
  int? _last;
  List<int>? _win;
  GameResult? _result;

  @override
  GameResult? get result => _result;

  @override
  void onAction(String playerId, Map<String, dynamic> action) {
    if (_result != null) throw const InvalidActionException('Game is over');
    if (playerId != _turn) throw const InvalidActionException('Not your turn');
    final col = action['col'];
    if (col is! int || col < 0 || col >= Connect4Board.cols) {
      throw const InvalidActionException('Bad column');
    }
    var row = -1;
    for (var r = Connect4Board.rows - 1; r >= 0; r--) {
      if (_board[r * Connect4Board.cols + col] == null) {
        row = r;
        break;
      }
    }
    if (row < 0) throw const InvalidActionException('Column is full');

    final cell = row * Connect4Board.cols + col;
    _board[cell] = playerId;
    _last = cell;
    final line = _lineThrough(cell, playerId);
    if (line != null) {
      _win = line;
      _result = GameResult(winners: [playerId]);
    } else if (_board.every((c) => c != null)) {
      _result = const GameResult(reason: 'draw');
    } else {
      _turn = playerId == _first ? _second : _first;
    }
  }

  /// The winning run (at least four cells) that passes through [cell].
  List<int>? _lineThrough(int cell, String id) {
    final r0 = cell ~/ Connect4Board.cols, c0 = cell % Connect4Board.cols;
    for (final (dr, dc) in const [(0, 1), (1, 0), (1, 1), (1, -1)]) {
      final run = <int>[cell];
      for (final sign in const [1, -1]) {
        var r = r0 + dr * sign, c = c0 + dc * sign;
        while (r >= 0 &&
            r < Connect4Board.rows &&
            c >= 0 &&
            c < Connect4Board.cols &&
            _board[r * Connect4Board.cols + c] == id) {
          run.add(r * Connect4Board.cols + c);
          r += dr * sign;
          c += dc * sign;
        }
      }
      if (run.length >= 4) return run..sort();
    }
    return null;
  }

  @override
  void onPlayerLeft(String playerId) {
    if (_result != null) return;
    _result = GameResult(
      winners: [playerId == _first ? _second : _first],
      reason: 'opponent_left',
    );
  }

  @override
  Map<String, dynamic> stateFor(String playerId) => {
        'board': [..._board],
        'first': _first,
        'second': _second,
        'turn': _result == null ? _turn : null,
        'last': _last,
        'win': _win == null ? null : [..._win!],
      };
}
