import 'dart:collection';

import 'package:funzy_core/funzy_core.dart';

import '../snakebattle/logic.dart';
import 'realtime.dart';

const _cols = SnakeArena.cols;
const _rows = SnakeArena.rows;

/// Snake Battle. Each turn it weighs going straight, left or right: whether
/// it survives, how much room it keeps, how much of the board it would reach
/// before the others, and where the food is. Easy only looks one cell ahead
/// and is slow to react; Hard also keeps clear of where rivals' heads could
/// go and fights for space.
class SnakeBattleBot extends RealtimeBrain {
  SnakeBattleBot(super.difficulty, [super.random]);

  @override
  double get reaction => switch (difficulty) {
        Difficulty.easy => 0.2,
        Difficulty.medium => 0.08,
        Difficulty.hard => 0.0,
      };

  /// Chance, each time it decides, of picking a random safe way instead.
  double get _wander => switch (difficulty) {
        Difficulty.easy => 0.12,
        Difficulty.medium => 0.02,
        Difficulty.hard => 0.0,
      };

  /// When a needed turn first showed up, on the game clock.
  double? _since;

  @override
  void reset() {
    super.reset();
    _since = null;
  }

  Map<String, dynamic>? _mine(Map<String, dynamic> state, String me) {
    for (final s in state['snakes'] as List) {
      if ((s as Map)['id'] == me) return s.cast<String, dynamic>();
    }
    return null;
  }

  @override
  bool wantsToAct(Map<String, dynamic> state, String me) {
    final phase = state['phase'];
    if (phase != 'play' && phase != 'countdown') return false;
    final s = _mine(state, me);
    // Nothing is queued: a turn sent now is the next one it makes.
    return s != null && s['a'] == true && s['nd'] == s['d'];
  }

  @override
  Map<String, dynamic>? decide(Map<String, dynamic> state, String me) {
    // The reaction delay is in when it turns; what it sees is the live board
    // (turning on a stale picture would only make it crash into itself).
    final seen = state;
    final mine = _mine(state, me)!;
    final heading = mine['d'] as String;
    final head = (mine['c'] as List).first as int;
    final t = (state['t'] as num).toDouble();

    final want = _best(seen, me, mine, heading, head);
    if (want == heading) {
      _since = null;
      return null;
    }
    // A person needs a moment to notice they must turn.
    _since ??= t;
    if (t - _since! < reaction) return null;
    _since = null;
    return {'type': 'turn', 'dir': want};
  }

  String _best(
    Map<String, dynamic> seen,
    String me,
    Map<String, dynamic> mine,
    String heading,
    int head,
  ) {
    final snakes = [
      for (final s in seen['snakes'] as List)
        if ((s as Map)['a'] == true) s.cast<String, dynamic>(),
    ];
    final blocked = <int>{};
    for (final s in snakes) {
      final cells = (s['c'] as List).cast<int>();
      for (var i = 0; i < cells.length; i++) {
        // A tail that isn't growing is gone by the time we get there.
        final isTail = i == cells.length - 1 && (s['g'] as int) == 0;
        if (!isTail) blocked.add(cells[i]);
      }
    }
    // Cells another head could step into next: crashing there is a coin flip.
    final contested = <int>{};
    if (difficulty != Difficulty.easy) {
      for (final s in snakes) {
        if (s['id'] == me) continue;
        final h = (s['c'] as List).first as int;
        for (final dir in SnakeArena.heading.values) {
          final x = SnakeArena.xOf(h) + dir.$1, y = SnakeArena.yOf(h) + dir.$2;
          if (_inside(x, y)) contested.add(SnakeArena.cell(x, y));
        }
      }
    }
    final food = {for (final f in seen['food'] as List) f as int};

    final options = <String>[];
    for (final e in SnakeArena.heading.entries) {
      if (e.key == SnakeArena.opposite(heading)) continue;
      final x = SnakeArena.xOf(head) + e.value.$1;
      final y = SnakeArena.yOf(head) + e.value.$2;
      if (_inside(x, y) && !blocked.contains(SnakeArena.cell(x, y))) {
        options.add(e.key);
      }
    }
    if (options.isEmpty) return heading; // nowhere to go: any choice is a crash
    if (options.length == 1) return options.first;
    if (chance(_wander)) return pick(options);

    var best = options.first;
    var bestScore = -1e9;
    for (final dir in options) {
      final d = SnakeArena.heading[dir]!;
      final next = SnakeArena.cell(
        SnakeArena.xOf(head) + d.$1,
        SnakeArena.yOf(head) + d.$2,
      );
      var score = dir == heading ? 2.0 : 0.0; // a mild liking for straight on
      if (contested.contains(next)) {
        score -= difficulty == Difficulty.hard ? 40 : 15;
      }
      if (difficulty == Difficulty.easy) {
        // Looks one cell ahead and no further.
        score += random.nextDouble();
      } else {
        final room = _room(next, blocked, limit: 140);
        // Boxing itself into a small pocket is a slow death.
        final need = (mine['c'] as List).length + 6;
        score += room >= need ? 20 : (room - need) * 3.0;
        score += room * 0.05;
        score += _foodPull(next, blocked, food);
        if (difficulty == Difficulty.hard) {
          score += _territory(next, me, snakes, blocked) * 0.25;
        }
      }
      if (score > bestScore) {
        bestScore = score;
        best = dir;
      }
    }
    return best;
  }

  bool _inside(int x, int y) => x >= 0 && x < _cols && y >= 0 && y < _rows;

  /// Cells reachable from [from] without crossing [blocked], up to [limit].
  int _room(int from, Set<int> blocked, {required int limit}) {
    final seen = {from};
    final queue = Queue<int>()..add(from);
    while (queue.isNotEmpty && seen.length < limit) {
      final c = queue.removeFirst();
      for (final d in SnakeArena.heading.values) {
        final x = SnakeArena.xOf(c) + d.$1, y = SnakeArena.yOf(c) + d.$2;
        if (!_inside(x, y)) continue;
        final n = SnakeArena.cell(x, y);
        if (blocked.contains(n) || !seen.add(n)) continue;
        queue.add(n);
      }
    }
    return seen.length;
  }

  /// A pull towards the nearest food, stronger when it is closer.
  double _foodPull(int from, Set<int> blocked, Set<int> food) {
    if (food.isEmpty) return 0;
    final dist = <int, int>{from: 0};
    final queue = Queue<int>()..add(from);
    while (queue.isNotEmpty) {
      final c = queue.removeFirst();
      if (food.contains(c)) return 12.0 / (1 + dist[c]!);
      if (dist[c]! > 24) break;
      for (final d in SnakeArena.heading.values) {
        final x = SnakeArena.xOf(c) + d.$1, y = SnakeArena.yOf(c) + d.$2;
        if (!_inside(x, y)) continue;
        final n = SnakeArena.cell(x, y);
        if (blocked.contains(n) || dist.containsKey(n)) continue;
        dist[n] = dist[c]! + 1;
        queue.add(n);
      }
    }
    return 0;
  }

  /// How many more cells we would reach first than every rival combined,
  /// if we stepped to [next] (the other heads stay where they are).
  int _territory(
    int next,
    String me,
    List<Map<String, dynamic>> snakes,
    Set<int> blocked,
  ) {
    final owner = <int, int>{};
    final queue = Queue<(int, int)>();
    owner[next] = 0;
    queue.add((next, 0));
    var index = 1;
    for (final s in snakes) {
      if (s['id'] == me) continue;
      final h = (s['c'] as List).first as int;
      owner[h] = index;
      queue.add((h, index));
      index++;
    }
    var mine = 0, others = 0;
    while (queue.isNotEmpty) {
      final (c, who) = queue.removeFirst();
      if (who == 0) {
        mine++;
      } else {
        others++;
      }
      for (final d in SnakeArena.heading.values) {
        final x = SnakeArena.xOf(c) + d.$1, y = SnakeArena.yOf(c) + d.$2;
        if (!_inside(x, y)) continue;
        final n = SnakeArena.cell(x, y);
        if (blocked.contains(n) || owner.containsKey(n)) continue;
        owner[n] = who;
        queue.add((n, who));
      }
    }
    return mine - others;
  }
}
