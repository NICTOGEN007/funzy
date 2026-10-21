import 'dart:math';

import 'package:funzy_core/funzy_core.dart';

abstract final class BattleshipBoard {
  static const size = 10;
  static const cells = size * size;

  /// The fleet each player hides: lengths, longest first.
  static const fleet = [5, 4, 3, 3, 2];
  static const names = [
    'Carrier',
    'Battleship',
    'Cruiser',
    'Submarine',
    'Destroyer',
  ];

  /// Cells a ship of [len] covers from `(row, col)`, or null if it leaves the
  /// board.
  static List<int>? shipCells(int row, int col, int len, bool horizontal) {
    final cells = <int>[];
    for (var i = 0; i < len; i++) {
      final r = horizontal ? row : row + i;
      final c = horizontal ? col + i : col;
      if (r < 0 || r >= size || c < 0 || c >= size) return null;
      cells.add(r * size + c);
    }
    return cells;
  }

  /// A random legal fleet as `{r, c, len, h}` maps (used by the Random button
  /// and by tests).
  static List<Map<String, dynamic>> randomFleet(Random rng) {
    while (true) {
      final taken = <int>{};
      final ships = <Map<String, dynamic>>[];
      var ok = true;
      for (final len in fleet) {
        var placed = false;
        for (var attempt = 0; attempt < 200 && !placed; attempt++) {
          final h = rng.nextBool();
          final r = rng.nextInt(size), c = rng.nextInt(size);
          final cells = shipCells(r, c, len, h);
          if (cells == null || cells.any(taken.contains)) continue;
          taken.addAll(cells);
          ships.add({'r': r, 'c': c, 'len': len, 'h': h});
          placed = true;
        }
        if (!placed) {
          ok = false;
          break;
        }
      }
      if (ok) return ships;
    }
  }
}

class _Side {
  _Side(this.id);

  final String id;
  List<List<int>>? ships; // null until the fleet is placed
  final Set<int> shotAt = {}; // cells this side has fired on
  bool get placed => ships != null;
}

/// Battleship for two players on 10x10 grids. Both place a fleet in secret
/// (`{type: 'place', ships: [{r, c, len, h}, ...]}`), then take turns firing
/// (`{type: 'fire', cell: 0..99}`); every shot passes the turn. Sink the whole
/// enemy fleet to win. The host never reveals a fleet until the game ends,
/// apart from ships that have been sunk.
class BattleshipLogic extends GameLogic {
  BattleshipLogic(List<PlayerInfo> players, int seed) {
    final order = [for (final p in players) p.id]..shuffle(Random(seed));
    _a = _Side(order[0]);
    _b = _Side(order[1]);
    _turn = _a.id;
  }

  late final _Side _a;
  late final _Side _b;
  late String _turn;
  Map<String, dynamic>? _last;
  int _shots = 0;
  GameResult? _result;

  @override
  GameResult? get result => _result;

  _Side _side(String id) => id == _a.id ? _a : _b;
  _Side _other(String id) => id == _a.id ? _b : _a;

  bool get _battle => _a.placed && _b.placed;

  @override
  void onAction(String playerId, Map<String, dynamic> action) {
    if (_result != null) throw const InvalidActionException('Game is over');
    if (playerId != _a.id && playerId != _b.id) {
      throw const InvalidActionException('Not in this game');
    }
    switch (action['type']) {
      case 'place':
        _place(playerId, action['ships']);
      case 'fire':
        _fire(playerId, action['cell']);
      default:
        throw const InvalidActionException('Unknown action');
    }
  }

  void _place(String id, Object? raw) {
    final me = _side(id);
    if (me.placed) throw const InvalidActionException('Fleet already placed');
    if (raw is! List || raw.length != BattleshipBoard.fleet.length) {
      throw const InvalidActionException('Place all five ships');
    }
    final ships = <List<int>>[];
    final taken = <int>{};
    final lengths = <int>[];
    for (final s in raw) {
      if (s is! Map ||
          s['r'] is! int ||
          s['c'] is! int ||
          s['len'] is! int ||
          s['h'] is! bool) {
        throw const InvalidActionException('Bad ship');
      }
      final cells = BattleshipBoard.shipCells(
        s['r'] as int,
        s['c'] as int,
        s['len'] as int,
        s['h'] as bool,
      );
      if (cells == null) {
        throw const InvalidActionException('Ship is off the board');
      }
      if (cells.any(taken.contains)) {
        throw const InvalidActionException('Ships overlap');
      }
      taken.addAll(cells);
      lengths.add(s['len'] as int);
      ships.add(cells);
    }
    final sorted = [...lengths]..sort((x, y) => y.compareTo(x));
    for (var i = 0; i < sorted.length; i++) {
      if (sorted[i] != BattleshipBoard.fleet[i]) {
        throw const InvalidActionException('Wrong fleet');
      }
    }
    me.ships = ships;
  }

  void _fire(String id, Object? cell) {
    if (!_battle) throw const InvalidActionException('Still placing ships');
    if (id != _turn) throw const InvalidActionException('Not your turn');
    if (cell is! int || cell < 0 || cell >= BattleshipBoard.cells) {
      throw const InvalidActionException('Bad cell');
    }
    final me = _side(id), foe = _other(id);
    if (!me.shotAt.add(cell)) {
      throw const InvalidActionException('Already fired there');
    }
    _shots++;
    final ship = foe.ships!.where((s) => s.contains(cell)).firstOrNull;
    var kind = 'miss';
    int? length;
    if (ship != null) {
      final sunk = ship.every(me.shotAt.contains);
      kind = sunk ? 'sunk' : 'hit';
      if (sunk) length = ship.length;
    }
    _last = {'by': id, 'cell': cell, 'result': kind, 'len': length};
    if (foe.ships!.every((s) => s.every(me.shotAt.contains))) {
      _result = GameResult(winners: [id]);
    } else {
      _turn = foe.id;
    }
  }

  @override
  void onPlayerLeft(String playerId) {
    if (_result != null) return;
    _result = GameResult(
      winners: [playerId == _a.id ? _b.id : _a.id],
      reason: 'opponent_left',
    );
  }

  @override
  Map<String, dynamic> stateFor(String playerId) {
    final me = _side(playerId), foe = _other(playerId);
    final over = _result != null;
    final foeCells = {for (final s in foe.ships ?? <List<int>>[]) ...s};
    return {
      'phase': over ? 'over' : (_battle ? 'battle' : 'placing'),
      'players': [_a.id, _b.id],
      'placed': {_a.id: _a.placed, _b.id: _b.placed},
      'turn': over || !_battle ? null : _turn,
      'mine': {
        'ships': [
          for (final s in me.ships ?? <List<int>>[]) [...s],
        ],
        // Where the opponent has fired at me.
        'shots': [...foe.shotAt],
      },
      'theirs': {
        'hits': [
          for (final c in me.shotAt)
            if (foeCells.contains(c)) c,
        ],
        'misses': [
          for (final c in me.shotAt)
            if (!foeCells.contains(c)) c,
        ],
        'sunk': [
          for (final s in foe.ships ?? <List<int>>[])
            if (s.every(me.shotAt.contains)) [...s],
        ],
        // The full fleet only once it no longer matters.
        'ships': over
            ? [
                for (final s in foe.ships ?? <List<int>>[]) [...s],
              ]
            : null,
      },
      'last': _last,
      'shots': _shots,
    };
  }
}
