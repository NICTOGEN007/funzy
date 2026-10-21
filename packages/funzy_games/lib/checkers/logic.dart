import 'dart:math';

import 'package:funzy_core/funzy_core.dart';

/// Piece codes on the board.
abstract final class Checker {
  static const empty = 0;
  static const firstMan = 1;
  static const firstKing = 2;
  static const secondMan = 3;
  static const secondKing = 4;

  static bool isFirst(int p) => p == firstMan || p == firstKing;
  static bool isSecond(int p) => p == secondMan || p == secondKing;
  static bool isKing(int p) => p == firstKing || p == secondKing;
}

/// A step or a jump from one square to another.
class CheckersMove {
  const CheckersMove(this.from, this.to, [this.captured]);

  final int from;
  final int to;

  /// The square jumped over, or null for a plain step.
  final int? captured;

  bool get isJump => captured != null;
}

/// American checkers on an 8x8 board for two players. Squares are
/// `row * 8 + col` with row 0 at the top; only dark squares (row + col odd)
/// are used. The first player starts at the bottom and moves up.
///
/// Action: `{from, to}`. Jumping is compulsory, a jump must be continued
/// with the same piece (send each hop separately), and a man that reaches the
/// far row becomes a king and stops. You lose with no pieces or no moves.
/// 80 plies without a capture or a man moving is a draw.
class CheckersLogic extends GameLogic {
  /// [board] starts from a given position (64 piece codes) instead of the
  /// opening one; the first player moves first either way.
  CheckersLogic(List<PlayerInfo> players, int seed, {List<int>? board}) {
    final order = [for (final p in players) p.id]..shuffle(Random(seed));
    _first = order[0];
    _second = order[1];
    _turn = _first;
    if (board != null) {
      assert(board.length == 64);
      _board.setAll(0, board);
      return;
    }
    for (var r = 0; r < 8; r++) {
      for (var c = 0; c < 8; c++) {
        if ((r + c).isEven) continue;
        if (r < 3) _board[r * 8 + c] = Checker.secondMan;
        if (r > 4) _board[r * 8 + c] = Checker.firstMan;
      }
    }
  }

  static const _quietLimit = 80;

  late final String _first;
  late final String _second;
  late String _turn;
  final List<int> _board = List.filled(64, Checker.empty);
  int? _chain; // the piece that must keep jumping
  int _quiet = 0;
  Map<String, dynamic>? _last;
  GameResult? _result;

  @override
  GameResult? get result => _result;

  bool get _firstToMove => _turn == _first;

  bool _mine(int p, bool first) =>
      first ? Checker.isFirst(p) : Checker.isSecond(p);

  Iterable<(int, int)> _directions(int piece) sync* {
    final up = Checker.isFirst(piece);
    if (Checker.isKing(piece) || up) {
      yield (-1, -1);
      yield (-1, 1);
    }
    if (Checker.isKing(piece) || !up) {
      yield (1, -1);
      yield (1, 1);
    }
  }

  bool _on(int r, int c) => r >= 0 && r < 8 && c >= 0 && c < 8;

  List<CheckersMove> _jumpsFrom(int sq, bool first) {
    final piece = _board[sq];
    final r = sq ~/ 8, c = sq % 8;
    return [
      for (final (dr, dc) in _directions(piece))
        if (_on(r + 2 * dr, c + 2 * dc) &&
            _mine(_board[(r + dr) * 8 + c + dc], !first) &&
            _board[(r + 2 * dr) * 8 + c + 2 * dc] == Checker.empty)
          CheckersMove(
              sq, (r + 2 * dr) * 8 + c + 2 * dc, (r + dr) * 8 + c + dc),
    ];
  }

  List<CheckersMove> _stepsFrom(int sq) {
    final r = sq ~/ 8, c = sq % 8;
    return [
      for (final (dr, dc) in _directions(_board[sq]))
        if (_on(r + dr, c + dc) && _board[(r + dr) * 8 + c + dc] == 0)
          CheckersMove(sq, (r + dr) * 8 + c + dc),
    ];
  }

  /// Every legal move for the side to move.
  List<CheckersMove> legalMoves() {
    final first = _firstToMove;
    if (_chain != null) return _jumpsFrom(_chain!, first);
    final jumps = <CheckersMove>[];
    final steps = <CheckersMove>[];
    for (var sq = 0; sq < 64; sq++) {
      if (!_mine(_board[sq], first)) continue;
      jumps.addAll(_jumpsFrom(sq, first));
      steps.addAll(_stepsFrom(sq));
    }
    return jumps.isNotEmpty ? jumps : steps;
  }

  @override
  void onAction(String playerId, Map<String, dynamic> action) {
    if (_result != null) throw const InvalidActionException('Game is over');
    if (playerId != _turn) throw const InvalidActionException('Not your turn');
    final from = action['from'], to = action['to'];
    if (from is! int || to is! int) {
      throw const InvalidActionException('Bad move');
    }
    final move =
        legalMoves().where((m) => m.from == from && m.to == to).firstOrNull;
    if (move == null) throw const InvalidActionException('Illegal move');

    final piece = _board[from];
    _board[from] = Checker.empty;
    _board[to] = piece;
    var crowned = false;
    if (move.isJump) _board[move.captured!] = Checker.empty;
    final row = to ~/ 8;
    if (piece == Checker.firstMan && row == 0) {
      _board[to] = Checker.firstKing;
      crowned = true;
    } else if (piece == Checker.secondMan && row == 7) {
      _board[to] = Checker.secondKing;
      crowned = true;
    }
    _quiet = move.isJump || !Checker.isKing(piece) ? 0 : _quiet + 1;

    final continues =
        move.isJump && !crowned && _jumpsFrom(to, _firstToMove).isNotEmpty;
    _last = {
      'from': from,
      'to': to,
      'captured': move.captured,
      'crowned': crowned,
      'more': continues,
    };
    if (continues) {
      _chain = to;
      return;
    }
    _chain = null;
    _turn = _firstToMove ? _second : _first;
    if (legalMoves().isEmpty) {
      _result = GameResult(winners: [playerId]);
    } else if (_quiet >= _quietLimit) {
      _result = const GameResult(reason: 'draw');
    }
  }

  @override
  void onPlayerLeft(String playerId) {
    if (_result != null) return;
    _result = GameResult(
      winners: [playerId == _first ? _second : _first],
      reason: 'opponent_left',
    );
  }

  int _count(bool first) => _board.where((p) => _mine(p, first)).length;

  @override
  Map<String, dynamic> stateFor(String playerId) => {
        'board': [..._board],
        'first': _first,
        'second': _second,
        'turn': _result == null ? _turn : null,
        'chain': _chain,
        'moves': _result != null
            ? <List<int>>[]
            : [
                for (final m in legalMoves()) [m.from, m.to],
              ],
        'last': _last,
        'counts': {_first: _count(true), _second: _count(false)},
      };
}
