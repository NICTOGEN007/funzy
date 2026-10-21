import 'dart:math';

import 'package:funzy_core/funzy_core.dart';

import 'rules.dart';

/// Chess for two players with every rule: check, checkmate, stalemate,
/// castling, en passant and promotion. Draws by insufficient material, the
/// fifty-move rule and threefold repetition.
///
/// Actions: `{from, to, promo?}` (squares as in [ChessMove]; `promo` is
/// `q|r|b|n`, queen if left out) and `{type: 'resign'}`.
class ChessLogic extends GameLogic {
  ChessLogic(List<PlayerInfo> players, int seed, {ChessPosition? position}) {
    final order = [for (final p in players) p.id]..shuffle(Random(seed));
    _white = order[0];
    _black = order[1];
    _pos = position ?? ChessPosition.start();
    _seen[_pos.key] = 1;
    _refresh();
  }

  late final String _white;
  late final String _black;
  late ChessPosition _pos;
  final Map<String, int> _seen = {};
  List<ChessMove> _legal = const [];
  Map<String, dynamic>? _last;
  final List<String> _takenByWhite = [];
  final List<String> _takenByBlack = [];
  int _plies = 0;
  GameResult? _result;

  @override
  GameResult? get result => _result;

  String get _turn => _pos.whiteToMove ? _white : _black;

  /// Works out the legal moves and whether the game just ended.
  void _refresh() {
    _legal = _pos.legalMoves();
    final mover = _pos.whiteToMove ? _black : _white; // who just moved
    if (_legal.isEmpty) {
      _result = _pos.inCheck()
          ? GameResult(winners: [mover], reason: 'checkmate')
          : const GameResult(reason: 'stalemate');
    } else if (_pos.insufficientMaterial) {
      _result = const GameResult(reason: 'insufficient_material');
    } else if (_pos.halfmove >= 100) {
      _result = const GameResult(reason: 'fifty_moves');
    } else if ((_seen[_pos.key] ?? 0) >= 3) {
      _result = const GameResult(reason: 'repetition');
    }
  }

  @override
  void onAction(String playerId, Map<String, dynamic> action) {
    if (_result != null) throw const InvalidActionException('Game is over');
    if (playerId != _white && playerId != _black) {
      throw const InvalidActionException('Not in this game');
    }
    if (action['type'] == 'resign') {
      _result = GameResult(
        winners: [playerId == _white ? _black : _white],
        reason: 'resigned',
      );
      return;
    }
    if (playerId != _turn) throw const InvalidActionException('Not your turn');
    final from = action['from'], to = action['to'];
    if (from is! int || to is! int) {
      throw const InvalidActionException('Bad move');
    }
    final promo = switch (action['promo']) {
      final String s when 'qrbn'.contains(s) && s.length == 1 => s,
      null => 'q',
      _ => throw const InvalidActionException('Bad promotion'),
    };
    final matches = _legal.where((m) => m.from == from && m.to == to);
    if (matches.isEmpty) throw const InvalidActionException('Illegal move');
    final move = matches.firstWhere(
      (m) => m.promo == null || m.promo == promo,
      orElse: () => matches.first,
    );

    final movedWhite = _pos.whiteToMove;
    var taken = _pos.board[to];
    if (taken.isEmpty &&
        move.capture &&
        _pos.board[from].toUpperCase() == 'P') {
      taken = movedWhite ? 'p' : 'P'; // en passant
    }
    if (taken.isNotEmpty) {
      (movedWhite ? _takenByWhite : _takenByBlack).add(taken);
    }

    _pos = _pos.apply(move);
    _plies++;
    _seen.update(_pos.key, (n) => n + 1, ifAbsent: () => 1);
    _last = {
      'from': from,
      'to': to,
      'capture': move.capture,
      'promo': move.promo,
    };
    _refresh();
  }

  @override
  void onPlayerLeft(String playerId) {
    if (_result != null) return;
    _result = GameResult(
      winners: [playerId == _white ? _black : _white],
      reason: 'opponent_left',
    );
  }

  @override
  Map<String, dynamic> stateFor(String playerId) {
    final pairs = <List<int>>[];
    for (final m in _legal) {
      if (!pairs.any((p) => p[0] == m.from && p[1] == m.to)) {
        pairs.add([m.from, m.to]);
      }
    }
    return {
      'board': [..._pos.board],
      'white': _white,
      'black': _black,
      'turn': _result == null ? _turn : null,
      'check': _result == null && _pos.inCheck(),
      'moves': _result == null ? pairs : <List<int>>[],
      'last': _last,
      'takenByWhite': [..._takenByWhite],
      'takenByBlack': [..._takenByBlack],
      'plies': _plies,
      // What a player needs to know the position exactly (all public).
      'castle': [..._pos.castle],
      'enPassant': _pos.enPassant,
      'halfmove': _pos.halfmove,
    };
  }
}
