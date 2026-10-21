import 'package:funzy_core/funzy_core.dart';

import '../battleship/logic.dart';

const _size = BattleshipBoard.size;

/// Battleship. The bot only knows its own shots and what they hit, like a
/// person. Easy fires at random (sometimes next to a hit); Medium hunts on a
/// checkerboard and chases a hit along its line; Hard works out, for every
/// square, in how many places the ships still afloat could be hiding, and
/// fires at the likeliest.
class BattleshipBot extends BotBrain {
  BattleshipBot(super.difficulty, [super.random]);

  @override
  bool wantsToAct(Map<String, dynamic> state, String me) {
    if (state['phase'] == 'placing') {
      return (state['placed'] as Map)[me] != true;
    }
    return state['turn'] == me;
  }

  @override
  Map<String, dynamic>? decide(Map<String, dynamic> state, String me) {
    if (state['phase'] == 'placing') {
      return {'type': 'place', 'ships': _fleet()};
    }
    final theirs = state['theirs'] as Map;
    final hits = {for (final c in theirs['hits'] as List) c as int};
    final misses = {for (final c in theirs['misses'] as List) c as int};
    final sunk = [
      for (final s in theirs['sunk'] as List)
        [for (final c in s as List) c as int],
    ];
    final cell = _target(hits, misses, sunk);
    return cell == null ? null : {'type': 'fire', 'cell': cell};
  }

  // ---- placing ------------------------------------------------------------

  List<Map<String, dynamic>> _fleet() {
    var fleet = BattleshipBoard.randomFleet(random);
    if (difficulty == Difficulty.easy) return fleet;
    // A fleet with no two ships touching is harder to chase.
    for (var i = 0; i < 60 && _touching(fleet); i++) {
      fleet = BattleshipBoard.randomFleet(random);
    }
    return fleet;
  }

  bool _touching(List<Map<String, dynamic>> fleet) {
    final owner = <int, int>{};
    for (final (i, s) in fleet.indexed) {
      final cells = BattleshipBoard.shipCells(
        s['r'] as int,
        s['c'] as int,
        s['len'] as int,
        s['h'] as bool,
      )!;
      for (final c in cells) {
        owner[c] = i;
      }
    }
    for (final e in owner.entries) {
      final r = e.key ~/ _size, c = e.key % _size;
      for (final (dr, dc) in const [
        (-1, -1),
        (-1, 0),
        (-1, 1),
        (0, -1),
        (0, 1),
        (1, -1),
        (1, 0),
        (1, 1),
      ]) {
        final nr = r + dr, nc = c + dc;
        if (nr < 0 || nr >= _size || nc < 0 || nc >= _size) continue;
        final other = owner[nr * _size + nc];
        if (other != null && other != e.value) return true;
      }
    }
    return false;
  }

  // ---- firing -------------------------------------------------------------

  int? _target(Set<int> hits, Set<int> misses, List<List<int>> sunk) {
    final fired = {...hits, ...misses};
    final free = [
      for (var c = 0; c < BattleshipBoard.cells; c++)
        if (!fired.contains(c)) c,
    ];
    if (free.isEmpty) return null;
    final sunkCells = {for (final s in sunk) ...s};
    final open = hits.difference(sunkCells); // hit, but its ship still floats

    return switch (difficulty) {
      Difficulty.easy => _easy(free, open, fired),
      Difficulty.medium => _medium(free, open, fired),
      Difficulty.hard => _hard(free, open, fired, misses, sunk, sunkCells),
    };
  }

  List<int> _neighbours(int cell, Set<int> fired) {
    final r = cell ~/ _size, c = cell % _size;
    return [
      for (final (dr, dc) in const [(-1, 0), (1, 0), (0, -1), (0, 1)])
        if (r + dr >= 0 &&
            r + dr < _size &&
            c + dc >= 0 &&
            c + dc < _size &&
            !fired.contains((r + dr) * _size + c + dc))
          (r + dr) * _size + c + dc,
    ];
  }

  int _easy(List<int> free, Set<int> open, Set<int> fired) {
    if (open.isNotEmpty && chance(0.4)) {
      final near = [for (final h in open) ..._neighbours(h, fired)];
      if (near.isNotEmpty) return pick(near);
    }
    return pick(free);
  }

  int _medium(List<int> free, Set<int> open, Set<int> fired) {
    if (open.isNotEmpty) {
      // Two hits in a row: carry on along that line first.
      final along = <int>[];
      for (final h in open) {
        for (final (dr, dc) in const [(0, 1), (1, 0)]) {
          final r = h ~/ _size + dr, c = h % _size + dc;
          if (r >= _size || c >= _size) continue;
          if (!open.contains(r * _size + c)) continue;
          // Both ends of the pair.
          for (final end in [
            (h ~/ _size - dr, h % _size - dc),
            (r + dr, c + dc),
          ]) {
            final (er, ec) = end;
            if (er >= 0 && er < _size && ec >= 0 && ec < _size) {
              final cell = er * _size + ec;
              if (!fired.contains(cell)) along.add(cell);
            }
          }
        }
      }
      if (along.isNotEmpty) return pick(along);
      final near = [for (final h in open) ..._neighbours(h, fired)];
      if (near.isNotEmpty) return pick(near);
    }
    // Hunting: every ship is at least two long, so a checkerboard finds them.
    final parity = [
      for (final c in free)
        if (((c ~/ _size) + (c % _size)).isEven) c,
    ];
    return pick(parity.isNotEmpty ? parity : free);
  }

  int _hard(
    List<int> free,
    Set<int> open,
    Set<int> fired,
    Set<int> misses,
    List<List<int>> sunk,
    Set<int> sunkCells,
  ) {
    // Ships still afloat: the fleet less the lengths already sunk.
    final afloat = [...BattleshipBoard.fleet];
    for (final s in sunk) {
      afloat.remove(s.length);
    }
    final score = List<int>.filled(BattleshipBoard.cells, 0);
    for (final len in afloat) {
      for (final horizontal in const [true, false]) {
        for (var r = 0; r < _size; r++) {
          for (var c = 0; c < _size; c++) {
            final cells = BattleshipBoard.shipCells(r, c, len, horizontal);
            if (cells == null) continue;
            if (cells.any((x) => misses.contains(x) || sunkCells.contains(x))) {
              continue;
            }
            final covers = cells.where(open.contains).length;
            // A placement that explains a live hit is far likelier.
            final weight = covers > 0 ? 50 * covers : 1;
            for (final x in cells) {
              if (!fired.contains(x)) score[x] += weight;
            }
          }
        }
      }
    }
    var best = -1;
    final bestCells = <int>[];
    for (final c in free) {
      if (score[c] > best) {
        best = score[c];
        bestCells
          ..clear()
          ..add(c);
      } else if (score[c] == best) {
        bestCells.add(c);
      }
    }
    return pick(bestCells);
  }
}
