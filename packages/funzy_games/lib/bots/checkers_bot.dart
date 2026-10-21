import 'package:funzy_core/funzy_core.dart';

import '../checkers/logic.dart';

/// One whole turn: the squares the piece visits (a plain step is two squares,
/// a jump chain is more) and the squares it captures on the way.
class _Turn {
  _Turn(this.path, this.captured);

  final List<int> path;
  final List<int> captured;
}

/// Checkers by alpha-beta search over whole turns. Easy looks two turns ahead
/// and often just plays a legal move; Hard looks six turns ahead.
class CheckersBot extends BotBrain {
  CheckersBot(super.difficulty, [super.random]);

  int get _depth => switch (difficulty) {
        Difficulty.easy => 2,
        Difficulty.medium => 4,
        Difficulty.hard => 6,
      };

  double get _random => switch (difficulty) {
        Difficulty.easy => 0.3,
        Difficulty.medium => 0.06,
        Difficulty.hard => 0.0,
      };

  /// Hops still to send of the turn already chosen.
  final List<List<int>> _queue = [];

  @override
  void reset() => _queue.clear();

  @override
  Map<String, dynamic>? decide(Map<String, dynamic> state, String me) {
    final legal = [
      for (final m in state['moves'] as List)
        [(m as List)[0] as int, m[1] as int],
    ];
    if (legal.isEmpty) return null;
    bool allowed(List<int> hop) =>
        legal.any((m) => m[0] == hop[0] && m[1] == hop[1]);

    if (state['chain'] != null) {
      // Mid-jump: carry on with the plan if it still fits.
      while (_queue.isNotEmpty) {
        final hop = _queue.removeAt(0);
        if (allowed(hop)) return {'from': hop[0], 'to': hop[1]};
      }
    } else {
      _queue.clear();
      final first = state['first'] == me;
      final board = [for (final p in state['board'] as List) p as int];
      final turn = chance(_random) ? null : _best(board, first);
      if (turn != null) {
        for (var i = 0; i + 1 < turn.path.length; i++) {
          _queue.add([turn.path[i], turn.path[i + 1]]);
        }
        final hop = _queue.removeAt(0);
        if (allowed(hop)) return {'from': hop[0], 'to': hop[1]};
        _queue.clear();
      }
    }
    final m = pick(legal);
    return {'from': m[0], 'to': m[1]};
  }

  _Turn? _best(List<int> board, bool first) {
    final turns = _turns(board, first);
    if (turns.isEmpty) return null;
    var best = -1 << 30;
    final bestTurns = <_Turn>[];
    for (final t in turns) {
      final next = _apply(board, t);
      final score = -_negamax(next, _depth - 1, -(1 << 30), 1 << 30, !first);
      if (score > best) {
        best = score;
        bestTurns
          ..clear()
          ..add(t);
      } else if (score == best) {
        bestTurns.add(t);
      }
    }
    return pick(bestTurns);
  }

  int _negamax(List<int> b, int depth, int alpha, int beta, bool first) {
    final turns = _turns(b, first);
    if (turns.isEmpty) return -100000 - depth; // no moves: lost
    if (depth <= 0) return _eval(b, first);
    var best = -1 << 30;
    for (final t in turns) {
      final score = -_negamax(_apply(b, t), depth - 1, -beta, -alpha, !first);
      if (score > best) best = score;
      if (best > alpha) alpha = best;
      if (alpha >= beta) break;
    }
    return best;
  }

  /// Material, how far the men have come, and a little for the centre.
  int _eval(List<int> b, bool first) {
    var score = 0;
    for (var sq = 0; sq < 64; sq++) {
      final p = b[sq];
      if (p == Checker.empty) continue;
      final mineFirst = Checker.isFirst(p);
      final row = sq ~/ 8, col = sq % 8;
      var v = Checker.isKing(p) ? 175 : 100;
      if (!Checker.isKing(p)) {
        v += (mineFirst ? 7 - row : row) * 4; // men are worth more up the board
      }
      if (col >= 2 && col <= 5 && row >= 2 && row <= 5) v += 3;
      score += mineFirst == first ? v : -v;
    }
    return score;
  }

  bool _on(int r, int c) => r >= 0 && r < 8 && c >= 0 && c < 8;

  List<(int, int)> _dirs(int piece) => [
        if (Checker.isKing(piece) || Checker.isFirst(piece)) ...const [
          (-1, -1),
          (-1, 1)
        ],
        if (Checker.isKing(piece) || !Checker.isFirst(piece)) ...const [
          (1, -1),
          (1, 1)
        ],
      ];

  /// Every legal turn for a side: jump chains if any jump exists, else steps.
  List<_Turn> _turns(List<int> b, bool first) {
    final jumps = <_Turn>[];
    final steps = <_Turn>[];
    for (var sq = 0; sq < 64; sq++) {
      final p = b[sq];
      if (p == Checker.empty || Checker.isFirst(p) != first) continue;
      _chains(b, sq, p, first, [sq], [], jumps);
      final r = sq ~/ 8, c = sq % 8;
      for (final (dr, dc) in _dirs(p)) {
        final to = (r + dr) * 8 + c + dc;
        if (_on(r + dr, c + dc) && b[to] == Checker.empty) {
          steps.add(_Turn([sq, to], const []));
        }
      }
    }
    return jumps.isNotEmpty ? jumps : steps;
  }

  /// Extends the jump chain of the piece now at [sq]. The board is edited in
  /// place and put back.
  void _chains(
    List<int> b,
    int sq,
    int piece,
    bool first,
    List<int> path,
    List<int> captured,
    List<_Turn> out,
  ) {
    final r = sq ~/ 8, c = sq % 8;
    var extended = false;
    for (final (dr, dc) in _dirs(piece)) {
      if (!_on(r + 2 * dr, c + 2 * dc)) continue;
      final mid = (r + dr) * 8 + c + dc;
      final land = (r + 2 * dr) * 8 + c + 2 * dc;
      final victim = b[mid];
      if (victim == Checker.empty || Checker.isFirst(victim) == first) continue;
      if (b[land] != Checker.empty) continue;
      extended = true;
      final origin = b[sq];
      b[sq] = Checker.empty;
      b[mid] = Checker.empty;
      b[land] = piece;
      final crowned = _crowns(piece, land);
      path.add(land);
      captured.add(mid);
      if (crowned) {
        out.add(_Turn([...path], [...captured]));
      } else {
        _chains(b, land, piece, first, path, captured, out);
      }
      path.removeLast();
      captured.removeLast();
      b[land] = Checker.empty;
      b[mid] = victim;
      b[sq] = origin;
    }
    if (!extended && captured.isNotEmpty) {
      out.add(_Turn([...path], [...captured]));
    }
  }

  bool _crowns(int piece, int sq) =>
      (piece == Checker.firstMan && sq ~/ 8 == 0) ||
      (piece == Checker.secondMan && sq ~/ 8 == 7);

  List<int> _apply(List<int> b, _Turn t) {
    final next = [...b];
    final from = t.path.first, to = t.path.last;
    var piece = next[from];
    next[from] = Checker.empty;
    for (final c in t.captured) {
      next[c] = Checker.empty;
    }
    if (_crowns(piece, to)) {
      piece =
          piece == Checker.firstMan ? Checker.firstKing : Checker.secondKing;
    }
    next[to] = piece;
    return next;
  }
}
