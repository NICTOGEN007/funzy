import 'dart:isolate';
import 'dart:math';

import 'package:funzy_core/funzy_core.dart';

import '../chess/rules.dart';

/// Chess by iterative-deepening alpha-beta search with a capture search at the
/// leaves, run in its own isolate so the screen never stalls. How deep and how
/// long it searches, and how often it plays a weaker move, is the difficulty.
///
/// It reads the position from the state its seat is sent (the board, castling
/// rights and en passant square are all public), nothing else.
class ChessBot extends BotBrain {
  /// [maxDepth] overrides the level's depth and [timed] false removes the
  /// time limit; tests use both so a game is deterministic and fast.
  ChessBot(super.difficulty, [super.random, this.maxDepth, this.timed = true]);

  final int? maxDepth;
  final bool timed;

  int get _depth =>
      maxDepth ??
      switch (difficulty) {
        Difficulty.easy => 1,
        Difficulty.medium => 3,
        Difficulty.hard => 5,
      };

  /// Milliseconds it may think, at most.
  int get _limitMs => !timed
      ? 0
      : switch (difficulty) {
          Difficulty.easy => 250,
          Difficulty.medium => 700,
          Difficulty.hard => 2500,
        };

  /// How far (in hundredths of a pawn) it may misjudge a move.
  int get _noise => switch (difficulty) {
        Difficulty.easy => 120,
        Difficulty.medium => 15,
        Difficulty.hard => 0,
      };

  /// Chance of just playing a legal move.
  double get _random => switch (difficulty) {
        Difficulty.easy => 0.3,
        Difficulty.medium => 0.05,
        Difficulty.hard => 0.0,
      };

  /// How many times each position has been on the board, so a bot that is
  /// winning doesn't let the game slip into a repetition draw.
  final Map<String, int> _seen = {};
  int _lastPlies = -1;

  @override
  void reset() {
    _seen.clear();
    _lastPlies = -1;
  }

  static ChessPosition _position(Map<String, dynamic> state) =>
      ChessPosition.parse(
        _rows([for (final p in state['board'] as List) p as String]),
        whiteToMove: state['turn'] == state['white'],
        castle: [for (final c in state['castle'] as List) c == true],
        enPassant: state['enPassant'] as int,
        halfmove: state['halfmove'] as int,
      );

  static List<String> _rows(List<String> board) => [
        for (var r = 0; r < 8; r++)
          [
            for (var c = 0; c < 8; c++)
              board[r * 8 + c].isEmpty ? '.' : board[r * 8 + c],
          ].join(),
      ];

  @override
  void observe(Map<String, dynamic> state, String me) {
    final plies = state['plies'] as int?;
    if (plies == null || plies == _lastPlies || state['turn'] == null) return;
    _lastPlies = plies;
    _seen.update(_position(state).key, (n) => n + 1, ifAbsent: () => 1);
  }

  @override
  Future<Map<String, dynamic>?> decide(
    Map<String, dynamic> state,
    String me,
  ) async {
    final legal = [
      for (final m in state['moves'] as List)
        [(m as List)[0] as int, m[1] as int],
    ];
    if (legal.isEmpty) return null;
    if (chance(_random)) {
      final m = pick(legal);
      return {'from': m[0], 'to': m[1]};
    }

    final pos = _position(state);
    final repeated = [
      for (final e in _seen.entries)
        if (e.value >= 2) e.key,
    ];
    final args = (
      rows: _rows([for (final p in state['board'] as List) p as String]),
      white: pos.whiteToMove,
      castle: pos.castle,
      ep: pos.enPassant,
      halfmove: pos.halfmove,
      depth: _depth,
      limitMs: _limitMs,
      noise: _noise,
      noiseSeed: random.nextInt(1 << 30),
      repeated: repeated,
    );
    final best = await Isolate.run(() => _bestMove(args));
    final List<int> move = best ?? pick<List<int>>(legal);
    return {'from': move[0], 'to': move[1]};
  }
}

typedef _SearchArgs = ({
  List<String> rows,
  bool white,
  List<bool> castle,
  int ep,
  int halfmove,
  int depth,
  int limitMs,
  int noise,
  int noiseSeed,
  List<String> repeated,
});

/// The best `[from, to]` for the side to move, or null if it has no move.
List<int>? _bestMove(_SearchArgs a) {
  final pos = ChessPosition.parse(
    a.rows,
    whiteToMove: a.white,
    castle: a.castle,
    enPassant: a.ep,
    halfmove: a.halfmove,
  );
  final engine = _Engine(a.limitMs);
  var moves = engine.queenOnly(pos.legalMoves());
  if (moves.isEmpty) return null;
  moves = engine.ordered(pos, moves);

  var scores = <ChessMove, int>{};
  for (var depth = 1; depth <= a.depth; depth++) {
    final round = <ChessMove, int>{};
    var alpha = -_inf;
    var complete = true;
    for (final m in moves) {
      final child = pos.apply(m);
      // With noise every move needs its true score; otherwise a window is fine.
      final s = -engine.search(
        child,
        depth - 1,
        -_inf,
        a.noise > 0 ? _inf : -alpha,
        1,
      );
      if (engine.timeUp) {
        complete = false;
        break;
      }
      round[m] = s;
      if (s > alpha) alpha = s;
    }
    if (!complete) break;
    scores = round;
    moves = [...moves]..sort((x, y) => scores[y]!.compareTo(scores[x]!));
    if (scores[moves.first]! >= _mate - 100) break; // mate found
  }
  if (scores.isEmpty) return [moves.first.from, moves.first.to];

  final rng = Random(a.noiseSeed);
  final repeated = a.repeated.toSet();
  ChessMove? best;
  var bestScore = -_inf;
  for (final e in scores.entries) {
    var s = e.value;
    if (a.noise > 0) s += rng.nextInt(2 * a.noise + 1) - a.noise;
    // Winning but about to repeat: look for something else.
    if (s > 150 && repeated.contains(pos.apply(e.key).key)) s -= 400;
    if (s > bestScore) {
      bestScore = s;
      best = e.key;
    }
  }
  final chosen = best!;
  return [chosen.from, chosen.to];
}

const _inf = 1 << 30;
const _mate = 100000;

class _Engine {
  _Engine(this.limitMs) {
    _clock.start();
  }

  final int limitMs;
  final _clock = Stopwatch();
  bool timeUp = false;
  int _nodes = 0;

  static const _value = {
    'P': 100,
    'N': 320,
    'B': 330,
    'R': 500,
    'Q': 900,
    'K': 0
  };

  bool _expired() {
    if (limitMs > 0 &&
        (++_nodes & 127) == 0 &&
        _clock.elapsedMilliseconds > limitMs) {
      timeUp = true;
    }
    return timeUp;
  }

  /// Only ever promotes to a queen: the others are almost never better.
  List<ChessMove> queenOnly(List<ChessMove> moves) => [
        for (final m in moves)
          if (m.promo == null || m.promo == 'q') m,
      ];

  /// Captures of valuable pieces by cheap ones first, then promotions.
  List<ChessMove> ordered(ChessPosition p, List<ChessMove> moves) {
    int rank(ChessMove m) {
      var s = 0;
      if (m.capture) {
        final victim = p.board[m.to].isEmpty ? 'P' : p.board[m.to];
        s += 10 * _value[victim.toUpperCase()]! -
            _value[p.board[m.from].toUpperCase()]! ~/ 10;
      }
      if (m.promo != null) s += 800;
      return s;
    }

    return [...moves]..sort((a, b) => rank(b).compareTo(rank(a)));
  }

  int search(ChessPosition p, int depth, int alpha, int beta, int ply) {
    if (_expired()) return 0;
    final moves = queenOnly(p.legalMoves());
    if (moves.isEmpty) return p.inCheck() ? -(_mate - ply) : 0;
    if (p.halfmove >= 100 || p.insufficientMaterial) return 0;
    if (depth <= 0) return quiesce(p, alpha, beta, 4);
    var best = -_inf;
    for (final m in ordered(p, moves)) {
      final s = -search(p.apply(m), depth - 1, -beta, -alpha, ply + 1);
      if (timeUp) return 0;
      if (s > best) best = s;
      if (best > alpha) alpha = best;
      if (alpha >= beta) break;
    }
    return best;
  }

  /// Keeps playing out captures so a position isn't judged mid-exchange.
  int quiesce(ChessPosition p, int alpha, int beta, int left) {
    if (_expired()) return 0;
    final stand = evaluate(p);
    if (left <= 0 || stand >= beta) return stand;
    if (stand > alpha) alpha = stand;
    final captures = queenOnly(p.legalMoves()).where((m) => m.capture).toList();
    for (final m in ordered(p, captures)) {
      final s = -quiesce(p.apply(m), -beta, -alpha, left - 1);
      if (timeUp) return 0;
      if (s >= beta) return s;
      if (s > alpha) alpha = s;
    }
    return alpha;
  }

  /// Material plus a feel for where pieces stand, for the side to move.
  int evaluate(ChessPosition p) {
    var score = 0;
    var whiteBishops = 0, blackBishops = 0;
    var material = 0;
    for (final piece in p.board) {
      final t = piece.toUpperCase();
      if (piece.isNotEmpty && t != 'K' && t != 'P') material += _value[t]!;
    }
    final endgame = material < 2600;
    for (var sq = 0; sq < 64; sq++) {
      final piece = p.board[sq];
      if (piece.isEmpty) continue;
      final white = piece == piece.toUpperCase();
      final t = piece.toUpperCase();
      final r = sq ~/ 8, c = sq % 8;
      final centre = 7 - ((2 * r - 7).abs() + (2 * c - 7).abs());
      var v = _value[t]!;
      switch (t) {
        case 'P':
          final advance = white ? 6 - r : r - 1;
          v += advance * 6 + (c == 3 || c == 4 ? advance * 3 : 0);
        case 'N':
          v += centre * 4;
        case 'B':
          v += centre * 2;
          if (white) {
            whiteBishops++;
          } else {
            blackBishops++;
          }
        case 'R':
          if (white ? r == 1 : r == 6) v += 15;
        case 'K':
          if (endgame) {
            v += centre * 4;
          } else {
            final home = white ? r == 7 : r == 0;
            if (home && (c <= 2 || c >= 6)) v += 30;
            if (!home && c >= 3 && c <= 4) v -= 20;
          }
      }
      score += white ? v : -v;
    }
    if (whiteBishops >= 2) score += 30;
    if (blackBishops >= 2) score -= 30;
    return p.whiteToMove ? score : -score;
  }
}
