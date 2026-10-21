import 'dart:math';

import 'package:funzy_core/funzy_core.dart';

/// A 5x5 box grid (6x6 dots). Lines are numbered horizontals first: the
/// horizontal at dot-row `r`, column `c` is `r * 5 + c` (r 0..5, c 0..4),
/// the vertical at row `r`, dot-column `c` is `30 + r * 6 + c` (r 0..4,
/// c 0..5).
abstract final class DotsBoard {
  static const size = 5;
  static const horizontals = (size + 1) * size;
  static const lineCount = horizontals * 2;
  static const boxCount = size * size;

  static int horizontal(int row, int col) => row * size + col;
  static int vertical(int row, int col) => horizontals + row * (size + 1) + col;

  /// The four lines around box [index].
  static List<int> sides(int index) {
    final r = index ~/ size, c = index % size;
    return [
      horizontal(r, c), // top
      horizontal(r + 1, c), // bottom
      vertical(r, c), // left
      vertical(r, c + 1), // right
    ];
  }

  /// The boxes a line touches (one on the border, otherwise two).
  static List<int> boxesOf(int line) {
    if (line < horizontals) {
      final r = line ~/ size, c = line % size;
      return [
        if (r > 0) (r - 1) * size + c,
        if (r < size) r * size + c,
      ];
    }
    final v = line - horizontals;
    final r = v ~/ (size + 1), c = v % (size + 1);
    return [
      if (c > 0) r * size + c - 1,
      if (c < size) r * size + c,
    ];
  }
}

/// Dots & Boxes for 2-4 players. Action: `{line: 0..59}`. Closing a box
/// scores it and gives the same player another line; otherwise the turn
/// passes. Most boxes wins.
class DotsBoxesLogic extends GameLogic {
  DotsBoxesLogic(List<PlayerInfo> players, int seed) {
    _order = [for (final p in players) p.id]..shuffle(Random(seed));
    for (final id in _order) {
      _scores[id] = 0;
    }
  }

  late final List<String> _order;
  int _turn = 0;
  final Map<String, int> _scores = {};
  final List<String?> _lines = List.filled(DotsBoard.lineCount, null);
  final List<String?> _boxes = List.filled(DotsBoard.boxCount, null);
  int? _last;
  int _closed = 0; // boxes taken by the last line
  GameResult? _result;

  @override
  GameResult? get result => _result;

  String get _current => _order[_turn];

  @override
  void onAction(String playerId, Map<String, dynamic> action) {
    if (_result != null) throw const InvalidActionException('Game is over');
    if (playerId != _current) {
      throw const InvalidActionException('Not your turn');
    }
    final line = action['line'];
    if (line is! int || line < 0 || line >= DotsBoard.lineCount) {
      throw const InvalidActionException('Bad line');
    }
    if (_lines[line] != null) {
      throw const InvalidActionException('Line is taken');
    }

    _lines[line] = playerId;
    _last = line;
    _closed = 0;
    for (final box in DotsBoard.boxesOf(line)) {
      if (DotsBoard.sides(box).every((l) => _lines[l] != null)) {
        _boxes[box] = playerId;
        _scores[playerId] = _scores[playerId]! + 1;
        _closed++;
      }
    }

    if (_boxes.every((b) => b != null)) {
      _finish();
    } else if (_closed == 0) {
      _turn = (_turn + 1) % _order.length;
    }
  }

  void _finish() {
    final best = _scores.values.fold(0, max);
    final leaders = [
      for (final id in _order)
        if (_scores[id] == best) id,
    ];
    // Everybody level is a draw; otherwise the leader(s) win.
    _result = GameResult(
      winners: leaders.length == _order.length ? const [] : leaders,
      reason: leaders.length == _order.length ? 'draw' : null,
    );
  }

  @override
  void onPlayerLeft(String playerId) {
    if (_result != null) return;
    final index = _order.indexOf(playerId);
    if (index < 0) return;
    _order.removeAt(index);
    if (_order.length < 2) {
      _result = GameResult(
        winners: _order.isEmpty ? const [] : [_order.first],
        reason: 'opponent_left',
      );
      return;
    }
    if (index < _turn) {
      _turn--;
    } else if (index == _turn) {
      _turn %= _order.length;
    }
  }

  @override
  Map<String, dynamic> stateFor(String playerId) => {
        'order': [..._order],
        'scores': {for (final id in _order) id: _scores[id]},
        'lines': [..._lines],
        'boxes': [..._boxes],
        'turn': _result == null ? _current : null,
        'last': _last,
        'closed': _closed,
      };
}
