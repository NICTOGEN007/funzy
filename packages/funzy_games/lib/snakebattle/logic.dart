import 'dart:math';

import 'package:funzy_core/funzy_core.dart';

/// Arena geometry, shared with the painter. A cell travels over the wire as
/// the single number `y * cols + x`.
abstract final class SnakeArena {
  static const cols = 20;
  static const rows = 28;
  static const cells = cols * rows;

  static int cell(int x, int y) => y * cols + x;
  static int xOf(int cell) => cell % cols;
  static int yOf(int cell) => cell ~/ cols;

  /// Unit step of each heading: up, down, left, right.
  static const heading = <String, (int, int)>{
    'u': (0, -1),
    'd': (0, 1),
    'l': (-1, 0),
    'r': (1, 0),
  };

  static String opposite(String heading) => switch (heading) {
        'u' => 'd',
        'd' => 'u',
        'l' => 'r',
        _ => 'l',
      };

  /// Seconds between moves for the lobby's speed setting: chill, normal, fast.
  static const stepSeconds = [0.18, 0.14, 0.11];
  static const defaultSpeed = 1;
}

const _defaultRounds = 2;
const _step = 1 / 60;
const _roundSeconds = 90.0;
const _firstCountdown = 3.0;
const _laterCountdown = 2.0;
const _endSeconds = 2.4;
const _startLength = 3;
const _growPerFood = 2;

/// Where each snake's head starts and which way it faces; the body trails
/// behind. Any prefix of the list is spread out, so two players start at
/// opposite corners and nobody is near a wall or a rival for the first moves.
const _spawns = <({int x, int y, String dir})>[
  (x: 5, y: 6, dir: 'd'),
  (x: 14, y: 21, dir: 'u'),
  (x: 14, y: 6, dir: 'd'),
  (x: 5, y: 21, dir: 'u'),
  (x: 2, y: 14, dir: 'r'),
  (x: 17, y: 14, dir: 'l'),
];

class _Snake {
  _Snake(this.id);

  final String id;

  /// Cell numbers, head first. Empty once the snake has crashed.
  final cells = <int>[];

  /// Which way the last move went.
  String dir = 'r';

  /// Turns waiting for the next moves (at most two).
  final queue = <String>[];

  /// Cells still to be added at the tail, from food eaten.
  int grow = 0;
  bool alive = true;
  int rounds = 0;

  /// Where the next move will go.
  String get nextDir => queue.isEmpty ? dir : queue.first;
}

class _Move {
  _Move(this.cells, this.grow, this.out, this.ate, this.head);
  final List<int> cells;
  final int grow;
  final bool out, ate;
  final int head;
}

/// Snake Battle, run by the host. Every snake moves one cell per step, all at
/// once; a snake that hits a wall or any snake's body (its own included) is
/// out, and two heads meeting in a cell are both out. Last snake alive wins
/// the round, or the longest one when the clock runs out.
///
/// Players only send `{type: 'turn', dir: 'u'|'d'|'l'|'r'}`.
class SnakeBattleLogic extends GameLogic {
  SnakeBattleLogic(List<PlayerInfo> players, int seed,
      [Map<String, dynamic> options = const {}])
      : _seed = seed,
        _rng = Random(seed) {
    if (players.length > _spawns.length) {
      throw ArgumentError('At most ${_spawns.length} snakes fit the arena');
    }
    for (final p in players) {
      _snakes.add(_Snake(p.id));
    }
    final r = options['roundsToWin'];
    roundsToWin = r is int && r >= 1 && r <= 5 ? r : _defaultRounds;
    final s = options['speed'];
    speed = s is int && s >= 0 && s < SnakeArena.stepSeconds.length
        ? s
        : SnakeArena.defaultSpeed;
    stepSeconds = SnakeArena.stepSeconds[speed];
    _resetRound();
  }

  late final int roundsToWin;
  late final int speed;

  /// Seconds between moves.
  late final double stepSeconds;

  final int _seed;
  final Random _rng;
  final _snakes = <_Snake>[];
  final _food = <int>[];

  String _phase = 'countdown'; // countdown | play | end | over
  double _left = _firstCountdown;
  double _clock = _roundSeconds;
  double _stepAcc = 0;
  int _round = 1;
  String? _roundWinner;
  double _time = 0;
  double _acc = 0;
  int _eventSeq = 0;
  final _events = <({int i, double at, String kind, String who, int cell})>[];
  GameResult? _result;

  String get phase => _phase;
  int get round => _round;
  List<int> get food => List.unmodifiable(_food);
  String? get roundWinner => _roundWinner;

  @override
  GameResult? get result => _result;

  // ---- test and setup helpers ---------------------------------------------

  List<int> cellsOf(String id) => List.unmodifiable(_find(id)!.cells);
  bool isAlive(String id) => _find(id)!.alive;
  int roundsWon(String id) => _find(id)!.rounds;

  /// Puts a snake at fixed cells (head first) heading [dir], for staging.
  void place(String id, List<int> cells, String dir) {
    _find(id)!
      ..cells.clear()
      ..cells.addAll(cells)
      ..dir = dir
      ..queue.clear()
      ..grow = 0
      ..alive = true;
  }

  void setFood(List<int> cells) {
    _food
      ..clear()
      ..addAll(cells);
  }

  void setClock(double seconds) => _clock = seconds;

  /// Moves every snake one cell right now, without waiting for the clock.
  void stepOnce() => _stepSnakes();

  // ---- round setup --------------------------------------------------------

  _Snake? _find(String id) {
    for (final s in _snakes) {
      if (s.id == id) return s;
    }
    return null;
  }

  void _resetRound() {
    _food.clear();
    // Who starts where changes every round, but not between players' devices.
    final slots = _spawns.take(_snakes.length).toList()
      ..shuffle(Random(_seed + _round));
    for (final (i, s) in _snakes.indexed) {
      final slot = slots[i];
      final (dx, dy) = SnakeArena.heading[slot.dir]!;
      s
        ..cells.clear()
        ..queue.clear()
        ..dir = slot.dir
        ..grow = 0
        ..alive = true;
      for (var k = 0; k < _startLength; k++) {
        s.cells.add(SnakeArena.cell(slot.x - dx * k, slot.y - dy * k));
      }
    }
    _fillFood();
    _phase = 'countdown';
    _left = _round == 1 ? _firstCountdown : _laterCountdown;
    _clock = _roundSeconds;
    _stepAcc = 0;
    _roundWinner = null;
  }

  void _fillFood() {
    final want = max(3, _snakes.length);
    while (_food.length < want) {
      final taken = {
        ..._food,
        for (final s in _snakes) ...s.cells,
      };
      final free = [
        for (var c = 0; c < SnakeArena.cells; c++)
          if (!taken.contains(c)) c,
      ];
      if (free.isEmpty) return;
      _food.add(free[_rng.nextInt(free.length)]);
    }
  }

  // ---- input --------------------------------------------------------------

  @override
  void onAction(String playerId, Map<String, dynamic> action) {
    final s = _find(playerId);
    if (s == null) throw const InvalidActionException('You are not playing');
    if (action['type'] != 'turn') {
      throw const InvalidActionException('Unknown action');
    }
    final dir = action['dir'];
    if (dir is! String || !SnakeArena.heading.containsKey(dir)) {
      throw const InvalidActionException('Bad direction');
    }
    // A late swipe from a crashed snake, or one that would turn it back on
    // itself, is just ignored.
    if (!s.alive || (_phase != 'countdown' && _phase != 'play')) return;
    final last = s.queue.isEmpty ? s.dir : s.queue.last;
    if (dir == last || dir == SnakeArena.opposite(last)) return;
    if (s.queue.length < 2) s.queue.add(dir);
  }

  @override
  void onPlayerLeft(String playerId) {
    if (_result != null) return;
    final s = _find(playerId);
    if (s == null) return;
    _snakes.remove(s);
    if (_snakes.length < 2) {
      _phase = 'over';
      _result = GameResult(
        winners: [for (final o in _snakes) o.id],
        reason: 'opponent_left',
      );
    } else if (_phase == 'play') {
      _checkLastStanding();
    }
  }

  // ---- simulation ---------------------------------------------------------

  @override
  void tick(Duration dt) {
    _acc += min(dt.inMicroseconds / 1e6, 0.1);
    while (_acc >= _step && _result == null) {
      _advance(_step);
      _acc -= _step;
    }
  }

  void _advance(double h) {
    _time += h;
    switch (_phase) {
      case 'countdown':
        _left -= h;
        if (_left <= 0) _phase = 'play';
      case 'play':
        _clock -= h;
        _stepAcc += h;
        if (_stepAcc >= stepSeconds) {
          _stepAcc -= stepSeconds;
          _stepSnakes();
        }
        if (_phase == 'play' && _clock <= 0) _timeUp();
      case 'end':
        _left -= h;
        if (_left <= 0) _afterRound();
    }
  }

  void _stepSnakes() {
    final movers = [
      for (final s in _snakes)
        if (s.alive) s
    ];
    final plan = <_Snake, _Move>{};
    final crowd = <int, int>{}; // how many snakes' cells sit in each cell

    for (final s in movers) {
      if (s.queue.isNotEmpty) s.dir = s.queue.removeAt(0);
      final (dx, dy) = SnakeArena.heading[s.dir]!;
      final x = SnakeArena.xOf(s.cells.first) + dx;
      final y = SnakeArena.yOf(s.cells.first) + dy;
      final out =
          x < 0 || x >= SnakeArena.cols || y < 0 || y >= SnakeArena.rows;
      final head = out ? -1 : SnakeArena.cell(x, y);
      final ate = !out && _food.contains(head);
      var grow = s.grow + (ate ? _growPerFood : 0);
      final pop = grow == 0;
      if (!pop) grow--;
      // The tail steps out of the way unless the snake is growing.
      final body = pop ? s.cells.sublist(0, s.cells.length - 1) : s.cells;
      final next = out ? [...body] : [head, ...body];
      for (final c in next) {
        crowd[c] = (crowd[c] ?? 0) + 1;
      }
      plan[s] = _Move(next, grow, out, ate, head);
    }

    for (final s in movers) {
      final m = plan[s]!;
      if (m.out || crowd[m.head]! > 1) {
        _event('die', s.id, s.cells.first);
        s
          ..alive = false
          ..cells.clear()
          ..queue.clear();
        continue;
      }
      s
        ..cells.clear()
        ..cells.addAll(m.cells)
        ..grow = m.grow;
      if (m.ate) {
        _food.remove(m.head);
        _event('eat', s.id, m.head);
      }
    }
    _fillFood();
    _checkLastStanding();
  }

  void _checkLastStanding() {
    final alive = [
      for (final s in _snakes)
        if (s.alive) s
    ];
    if (alive.length <= 1) _endRound(alive.firstOrNull);
  }

  void _timeUp() {
    final alive = [
      for (final s in _snakes)
        if (s.alive) s
    ];
    final longest = alive.fold(0, (m, s) => max(m, s.cells.length));
    final top = alive.where((s) => s.cells.length == longest).toList();
    _event('time', '', 0);
    _endRound(top.length == 1 ? top.first : null);
  }

  void _endRound(_Snake? winner) {
    _phase = 'end';
    _left = _endSeconds;
    _roundWinner = winner?.id;
    winner?.rounds++;
  }

  void _afterRound() {
    final champion = _snakes.where((s) => s.rounds >= roundsToWin).firstOrNull;
    if (champion != null) {
      _phase = 'over';
      _result = GameResult(winners: [champion.id], reason: 'score');
      return;
    }
    _round++;
    _resetRound();
  }

  // ---- state --------------------------------------------------------------

  void _event(String kind, String who, int cell) {
    _events.add((i: ++_eventSeq, at: _time, kind: kind, who: who, cell: cell));
  }

  double _r(double v) => (v * 1000).round() / 1000;

  /// The same picture for everyone: there is no hidden information.
  @override
  Map<String, dynamic> stateFor(String playerId) {
    _events.removeWhere((e) => _time - e.at > 1.2);
    return {
      't': _r(_time),
      'target': roundsToWin,
      'round': _round,
      'phase': _phase,
      'left': _r(max(0, _left)),
      'clock': _r(max(0, _clock)),
      'step': stepSeconds,
      // How far through the current move the snakes are, so a screen can
      // slide them between cells.
      'prog': _phase == 'play' ? _r(_stepAcc / stepSeconds) : 0,
      'roundWinner': _roundWinner,
      'snakes': [
        for (final s in _snakes)
          {
            'id': s.id,
            'a': s.alive,
            'c': [...s.cells],
            'd': s.dir,
            'nd': s.nextDir,
            'g': s.grow,
            'w': s.rounds,
          },
      ],
      'food': [..._food],
      'events': [
        for (final e in _events)
          {'i': e.i, 'k': e.kind, 'id': e.who, 'c': e.cell},
      ],
    };
  }
}
