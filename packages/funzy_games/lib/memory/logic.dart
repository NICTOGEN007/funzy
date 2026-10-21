import 'dart:math';

import 'package:funzy_core/funzy_core.dart';

abstract final class MemoryBoard {
  static const cols = 6;
  static const rows = 4;
  static const cards = cols * rows;
  static const symbols = cards ~/ 2;

  /// How long a mismatched pair stays face up.
  static const peek = Duration(milliseconds: 1300);
}

/// Memory Match for 2-6 players. The current player flips two cards
/// (`{card: 0..23}` twice); a match scores and keeps the turn, a mismatch
/// stays face up for a moment ([MemoryBoard.peek], counted by [tick]) and
/// then the turn passes. Card faces never leave the host until flipped.
class MemoryLogic extends GameLogic {
  /// [rng] shuffles the deck; by default it can't be predicted from the seed
  /// the clients are given.
  MemoryLogic(List<PlayerInfo> players, int seed, {Random? rng}) {
    _order = [for (final p in players) p.id]..shuffle(Random(seed));
    for (final id in _order) {
      _scores[id] = 0;
    }
    _deck = [
      for (var i = 0; i < MemoryBoard.symbols; i++) ...[i, i],
    ]..shuffle(rng ?? Random.secure());
  }

  late final List<String> _order;
  late final List<int> _deck;
  final Map<String, int> _scores = {};
  final List<bool> _matched = List.filled(MemoryBoard.cards, false);
  final List<int> _up = []; // face up this turn, not matched (0, 1 or 2)
  Duration _peekLeft = Duration.zero;
  int _turn = 0;
  int _flips = 0;
  GameResult? _result;

  @override
  GameResult? get result => _result;

  String get _current => _order[_turn];
  bool get _peeking => _peekLeft > Duration.zero;

  @override
  void onAction(String playerId, Map<String, dynamic> action) {
    if (_result != null) throw const InvalidActionException('Game is over');
    if (playerId != _current) {
      throw const InvalidActionException('Not your turn');
    }
    if (_peeking) throw const InvalidActionException('Wait for the cards');
    final card = action['card'];
    if (card is! int || card < 0 || card >= MemoryBoard.cards) {
      throw const InvalidActionException('Bad card');
    }
    if (_matched[card] || _up.contains(card)) {
      throw const InvalidActionException('Card is already face up');
    }

    _up.add(card);
    _flips++;
    if (_up.length < 2) return;

    if (_deck[_up[0]] == _deck[_up[1]]) {
      for (final c in _up) {
        _matched[c] = true;
      }
      _scores[playerId] = _scores[playerId]! + 1;
      _up.clear();
      if (_matched.every((m) => m)) _finish();
    } else {
      _peekLeft = MemoryBoard.peek;
    }
  }

  @override
  void tick(Duration dt) {
    if (!_peeking || _result != null) return;
    _peekLeft -= dt;
    if (!_peeking) _hideAndPass();
  }

  void _hideAndPass() {
    _peekLeft = Duration.zero;
    _up.clear();
    _turn = (_turn + 1) % _order.length;
  }

  void _finish() {
    final best = _scores.values.fold(0, max);
    final leaders = [
      for (final id in _order)
        if (_scores[id] == best) id,
    ];
    _result = GameResult(
      winners: leaders.length == _order.length ? const [] : leaders,
      reason: leaders.length == _order.length ? 'draw' : null,
    );
  }

  @override
  void onPlayerLeft(String playerId) {
    if (_result != null) return;
    final index = _order.indexOf(playerId);
    if (index < 0) return;
    _order.removeAt(index);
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
      _up.clear();
      _peekLeft = Duration.zero;
    }
  }

  @override
  Map<String, dynamic> stateFor(String playerId) => {
        // -1 for a face-down card: the host keeps the faces to itself.
        'cards': [
          for (var i = 0; i < MemoryBoard.cards; i++)
            _matched[i] || _up.contains(i) ? _deck[i] : -1,
        ],
        'matched': [..._matched],
        'up': [..._up],
        'order': [..._order],
        'scores': {for (final id in _order) id: _scores[id]},
        'turn': _result == null ? _current : null,
        'peeking': _peeking,
        'flips': _flips,
      };
}
