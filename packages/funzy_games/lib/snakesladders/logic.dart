import 'dart:math';

import 'package:funzy_core/funzy_core.dart';

import 'board.dart';

/// Snakes & Ladders for 2-8 players. The current player sends `{roll: true}`;
/// the host rolls the die. A piece enters from square 0, ladders climb,
/// snakes slide, and you need the exact number to land on 100 (an overshoot
/// leaves you where you were).
class SnakesLaddersLogic extends GameLogic {
  /// [dice] is injectable for tests; by default rolls can't be predicted from
  /// the seed the clients are given. [startPositions] lets tests (or a future
  /// handicap mode) begin mid-board.
  SnakesLaddersLogic(
    List<PlayerInfo> players,
    int seed, {
    Random? dice,
    Map<String, int> startPositions = const {},
  }) : _dice = dice ?? Random.secure() {
    _order = [for (final p in players) p.id]..shuffle(Random(seed));
    for (final id in _order) {
      _positions[id] = startPositions[id] ?? 0;
    }
  }

  final Random _dice;
  late final List<String> _order;
  final Map<String, int> _positions = {};
  int _turn = 0;
  int _moves = 0;
  Map<String, dynamic>? _lastMove;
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
    if (action['roll'] != true) {
      throw const InvalidActionException('Roll the die');
    }

    final die = _dice.nextInt(6) + 1;
    final from = _positions[playerId]!;
    var landed = from + die;
    var blocked = false;
    if (landed > boardSize) {
      landed = from; // needs the exact number to finish
      blocked = true;
    }
    final to = resolveSquare(landed);
    _positions[playerId] = to;
    _moves++;
    _lastMove = {
      'player': playerId,
      'die': die,
      'from': from,
      'landed': landed,
      'to': to,
      'blocked': blocked,
      'kind': to > landed ? 'ladder' : (to < landed ? 'snake' : null),
    };

    if (to == boardSize) {
      _result = GameResult(winners: [playerId]);
    } else {
      _advance();
    }
  }

  void _advance() => _turn = (_turn + 1) % _order.length;

  @override
  void onPlayerLeft(String playerId) {
    final index = _order.indexOf(playerId);
    if (index < 0) return;
    final wasCurrent = index == _turn;
    _order.removeAt(index);
    _positions.remove(playerId);
    if (_order.length < 2) {
      _result = GameResult(
        winners: _order.isEmpty ? const [] : [_order.first],
        reason: 'opponent_left',
      );
      return;
    }
    if (index < _turn) {
      _turn--;
    } else if (wasCurrent) {
      _turn %= _order.length; // the next player slid into this slot
    }
  }

  @override
  Map<String, dynamic> stateFor(String playerId) => {
        'order': [..._order],
        'positions': {..._positions},
        'turn': _result == null ? _current : null,
        'moves': _moves,
        'lastMove': _lastMove,
      };
}
