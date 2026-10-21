import 'dart:math';

import 'package:funzy_core/funzy_core.dart';

import 'board.dart';

/// Ludo for 2-4 players, four tokens each.
///
/// The current player sends `{type: 'roll'}`. If more than one token can move
/// they then send `{type: 'move', token: 0..3}`; with exactly one legal move
/// it is played for them, and with none the turn passes. A 6 brings a token
/// out of the yard, and 6s, captures and reaching home all earn another roll
/// (three 6s in a row forfeit the move). Landing on a lone ring cell that
/// isn't an entry or star cell sends opponents there back to their yard. Home
/// needs the exact number. First to bring all four home wins.
class LudoLogic extends GameLogic {
  /// [dice] is injectable for tests; by default rolls can't be predicted from
  /// the seed the clients are given. [start] lets tests set progress
  /// (`rel`, -1 = yard) for chosen tokens before the first roll.
  LudoLogic(
    List<PlayerInfo> players,
    int seed, {
    Random? dice,
    Map<String, List<int>> start = const {},
  }) : _dice = dice ?? Random.secure() {
    _order = [for (final p in players) p.id]..shuffle(Random(seed));
    final seats = LudoBoard.seatsFor(_order.length);
    for (final (i, id) in _order.indexed) {
      _seat[id] = seats[i];
      _rel[id] = [...(start[id] ?? List.filled(LudoBoard.tokensEach, -1))];
    }
  }

  final Random _dice;
  late final List<String> _order;
  final Map<String, int> _seat = {};
  final Map<String, List<int>> _rel = {};
  int _turn = 0;
  int? _die; // set between a roll and the move it asks for
  List<int> _movable = const [];
  int _sixes = 0;
  int _seq = 0;
  Map<String, dynamic>? _last;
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
    switch (action['type']) {
      case 'roll':
        if (_die != null) throw const InvalidActionException('Pick a token');
        _roll(playerId);
      case 'move':
        final token = action['token'];
        if (_die == null) throw const InvalidActionException('Roll first');
        if (token is! int || !_movable.contains(token)) {
          throw const InvalidActionException('That token cannot move');
        }
        _move(playerId, token);
      default:
        throw const InvalidActionException('Unknown action');
    }
  }

  void _roll(String id) {
    final die = _dice.nextInt(6) + 1;
    _sixes = die == 6 ? _sixes + 1 : 0;
    _seq++;
    if (_sixes >= 3) {
      _last = {'kind': 'pass', 'player': id, 'die': die, 'reason': 'sixes'};
      _endTurn();
      return;
    }
    final options = _legalMoves(id, die);
    if (options.isEmpty) {
      _last = {'kind': 'pass', 'player': id, 'die': die};
      _endTurn();
    } else if (options.length == 1) {
      _die = die;
      _move(id, options.first, auto: true);
    } else {
      _die = die;
      _movable = options;
      _last = {'kind': 'roll', 'player': id, 'die': die};
    }
  }

  List<int> _legalMoves(String id, int die) {
    final tokens = _rel[id]!;
    final seen = <int>{}; // tokens on one cell move alike; offer the first
    return [
      for (var t = 0; t < tokens.length; t++)
        if (tokens[t] == -1
            ? die == 6
            : tokens[t] < LudoBoard.home && tokens[t] + die <= LudoBoard.home)
          if (seen.add(tokens[t])) t,
    ];
  }

  void _move(String id, int token, {bool auto = false}) {
    final die = _die!;
    final from = _rel[id]![token];
    final to = from == -1 ? 0 : from + die;
    _rel[id]![token] = to;

    final captured = <Map<String, dynamic>>[];
    if (to <= 50) {
      final cell = LudoBoard.ringIndex(_seat[id]!, to);
      if (!LudoBoard.isSafe(cell)) {
        for (final other in _order) {
          if (other == id) continue;
          final tokens = _rel[other]!;
          for (var t = 0; t < tokens.length; t++) {
            if (tokens[t] >= 0 &&
                tokens[t] <= 50 &&
                LudoBoard.ringIndex(_seat[other]!, tokens[t]) == cell) {
              tokens[t] = -1;
              captured.add({'player': other, 'token': t});
            }
          }
        }
      }
    }

    final reachedHome = to == LudoBoard.home;
    final bonus = die == 6 || captured.isNotEmpty || reachedHome;
    _seq++;
    _last = {
      'kind': 'move',
      'player': id,
      'token': token,
      'die': die,
      'from': from,
      'to': to,
      'captured': captured,
      'bonus': bonus,
      'auto': auto,
    };
    _die = null;
    _movable = const [];

    if (_rel[id]!.every((r) => r == LudoBoard.home)) {
      _result = GameResult(winners: [id]);
    } else if (bonus) {
      // same player rolls again
    } else {
      _endTurn();
    }
  }

  void _endTurn() {
    _die = null;
    _movable = const [];
    _sixes = 0;
    _turn = (_turn + 1) % _order.length;
  }

  @override
  void onPlayerLeft(String playerId) {
    if (_result != null) return;
    final index = _order.indexOf(playerId);
    if (index < 0) return;
    _order.removeAt(index);
    _rel.remove(playerId);
    _seat.remove(playerId);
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
      _die = null;
      _movable = const [];
      _sixes = 0;
    }
  }

  @override
  Map<String, dynamic> stateFor(String playerId) => {
        'order': [..._order],
        'seats': {..._seat},
        'tokens': {
          for (final e in _rel.entries) e.key: [...e.value],
        },
        'turn': _result == null ? _current : null,
        'phase': _die == null ? 'roll' : 'move',
        'die': _die,
        'movable': [..._movable],
        'seq': _seq,
        'last': _last,
      };
}
