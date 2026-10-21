import 'package:funzy_core/funzy_core.dart';

import 'realtime.dart';

/// Tug of War is a tapping race, so the bot is a tapper: it taps at a steady,
/// slightly uneven rate. Hard is close to the fastest a person can sustain
/// (and under the 9 a second the game counts); Easy is easy to out-tap.
class TugOfWarBot extends RealtimeBrain {
  TugOfWarBot(super.difficulty, [super.random]);

  @override
  double get reaction => 0;

  /// Taps a second.
  double get _rate => switch (difficulty) {
        Difficulty.easy => 3.2,
        Difficulty.medium => 5.2,
        Difficulty.hard => 7.2,
      };

  double _lastClock = -1;
  double _owed = 0;

  @override
  void reset() {
    super.reset();
    _lastClock = -1;
    _owed = 0;
  }

  @override
  bool wantsToAct(Map<String, dynamic> state, String me) =>
      state['phase'] == 'play';

  @override
  Map<String, dynamic>? decide(Map<String, dynamic> state, String me) {
    // The round clock counts down while the rope is live: its change is the
    // time that has passed, whatever the poll rate.
    final clock = (state['clock'] as num).toDouble();
    final elapsed =
        _lastClock < 0 || clock > _lastClock ? 0.0 : _lastClock - clock;
    _lastClock = clock;
    _owed += elapsed * _rate * (0.8 + 0.4 * random.nextDouble());
    if (_owed < 1) return null;
    _owed -= 1;
    if (_owed > 2) _owed = 2; // never a burst after a stall
    return {'type': 'tap'};
  }
}
