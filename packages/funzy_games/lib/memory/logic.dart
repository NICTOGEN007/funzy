import 'dart:math';

import 'package:funzy_core/funzy_core.dart';

/// One difficulty: a grid of [cols] x [rows] cards, half as many symbols.
class MemoryMode {
  const MemoryMode(this.name, this.cols, this.rows);

  final String name;
  final int cols;
  final int rows;

  int get cards => cols * rows;
  int get pairs => cards ~/ 2;
}

abstract final class MemoryBoard {
  static const easy = MemoryMode('Easy', 4, 4);
  static const normal = MemoryMode('Normal', 6, 4);
  static const hard = MemoryMode('Hard', 6, 6);
  static const modes = [easy, normal, hard];
  static const defaultMode = 1;

  /// How many different pictures the app can draw (Hard uses 18 of them).
  static const symbolCount = 18;

  /// How long every card is shown face up before the game starts.
  static const preview = Duration(seconds: 1);

  /// How long a mismatched pair stays face up.
  static const peek = Duration(milliseconds: 1300);

  /// The mode named by a lobby option (`mode: 0..2`), normal when missing or
  /// nonsense.
  static MemoryMode modeFor(Object? option) => switch (option) {
        final int i when i >= 0 && i < modes.length => modes[i],
        _ => modes[defaultMode],
      };
}

/// Memory Match for 2-6 players. Every card is shown for a second
/// ([MemoryBoard.preview]) and then turned down. The current player flips two
/// cards (`{card: n}` twice); a match scores and keeps the turn, a mismatch
/// stays face up for a moment ([MemoryBoard.peek], counted by [tick]) and
/// then the turn passes. Apart from that opening glimpse, card faces never
/// leave the host until flipped.
class MemoryLogic extends GameLogic {
  /// [rng] shuffles the deck; by default it can't be predicted from the seed
  /// the clients are given.
  MemoryLogic(
    List<PlayerInfo> players,
    int seed, {
    Random? rng,
    this.mode = MemoryBoard.normal,
  }) {
    _order = [for (final p in players) p.id]..shuffle(Random(seed));
    for (final id in _order) {
      _scores[id] = 0;
    }
    final random = rng ?? Random.secure();
    // This round's pictures: a random handful of the ones we can draw.
    final symbols = [for (var i = 0; i < MemoryBoard.symbolCount; i++) i]
      ..shuffle(random);
    _deck = [
      for (final symbol in symbols.take(mode.pairs)) ...[symbol, symbol],
    ]..shuffle(random);
    _matched = List.filled(mode.cards, false);
  }

  final MemoryMode mode;

  late final List<String> _order;
  late final List<int> _deck;
  final Map<String, int> _scores = {};
  late final List<bool> _matched;
  final List<int> _up = []; // face up this turn, not matched (0, 1 or 2)
  Duration _previewLeft = MemoryBoard.preview;
  Duration _peekLeft = Duration.zero;
  int _turn = 0;
  int _flips = 0;
  GameResult? _result;

  @override
  GameResult? get result => _result;

  String get _current => _order[_turn];
  bool get _previewing => _previewLeft > Duration.zero;
  bool get _peeking => _peekLeft > Duration.zero;

  @override
  void onAction(String playerId, Map<String, dynamic> action) {
    if (_result != null) throw const InvalidActionException('Game is over');
    if (playerId != _current) {
      throw const InvalidActionException('Not your turn');
    }
    if (_previewing) throw const InvalidActionException('Memorise the cards');
    if (_peeking) throw const InvalidActionException('Wait for the cards');
    final card = action['card'];
    if (card is! int || card < 0 || card >= mode.cards) {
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
    if (_result != null) return;
    if (_previewing) {
      _previewLeft -= dt;
      if (!_previewing) _previewLeft = Duration.zero;
      return;
    }
    if (!_peeking) return;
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
        'mode': MemoryBoard.modes.indexOf(mode),
        'cols': mode.cols,
        'rows': mode.rows,
        'phase': _previewing ? 'preview' : 'play',
        // -1 for a face-down card: the host keeps the faces to itself, apart
        // from the opening glimpse everybody gets.
        'cards': [
          for (var i = 0; i < mode.cards; i++)
            _previewing || _matched[i] || _up.contains(i) ? _deck[i] : -1,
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
