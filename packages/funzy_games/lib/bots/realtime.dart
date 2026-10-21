import 'package:funzy_core/funzy_core.dart';

/// A brain for a game that runs on a clock. It looks at the world as it was a
/// moment ago ([reaction]), which is how a bot gets a human's reaction time:
/// an easy one sees the puck late, a hard one almost at once.
abstract class RealtimeBrain extends BotBrain {
  RealtimeBrain(super.difficulty, [super.random]);

  /// How many seconds behind the live game this bot sees.
  double get reaction;

  /// Snapshots, oldest first, keyed by the game clock `t`.
  final List<(double, Map<String, dynamic>)> _history = [];

  @override
  Duration get pollInterval => const Duration(milliseconds: 33);

  @override
  Duration thinkTime(Map<String, dynamic> state) => Duration.zero;

  @override
  int get settleMs => 0;

  @override
  void reset() => _history.clear();

  @override
  void observe(Map<String, dynamic> state, String me) {
    final t = (state['t'] as num?)?.toDouble();
    if (t == null) return;
    if (_history.isNotEmpty && t < _history.last.$1) {
      _history.clear(); // a new game
    }
    if (_history.isNotEmpty && t == _history.last.$1) return;
    _history.add((t, state));
    while (_history.length > 3 && t - _history.first.$1 > 2) {
      _history.removeAt(0);
    }
  }

  /// The newest snapshot at least [reaction] seconds old, or the oldest we
  /// have, or [live] if there is no history yet.
  Map<String, dynamic> delayed(Map<String, dynamic> live) {
    if (_history.isEmpty) return live;
    final t = (live['t'] as num).toDouble() - reaction;
    var seen = _history.first.$2;
    for (final (at, s) in _history) {
      if (at > t) break;
      seen = s;
    }
    return seen;
  }
}
