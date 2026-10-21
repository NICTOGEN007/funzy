import 'dart:math';

import 'package:funzy_core/funzy_core.dart';

abstract final class TugOfWar {
  /// How far one tap moves the rope (rope runs -1..1), shared out between the
  /// team: with [pull] / size each, a team pulls as hard at full effort
  /// whether it has one player or four.
  static const pull = 0.075;

  /// Taps a player can land per second; faster ones are ignored so a macro
  /// or a hammered keyboard can't win it.
  static const maxTapsPerSecond = 9;

  static const roundSeconds = 30.0;
  static const defaultRounds = 2;
  static const firstCountdown = 3.0;
  static const laterCountdown = 2.0;
  static const endSeconds = 2.4;
}

/// Tug of war for 2-8 players split into two teams (alternating through a
/// shuffled order, so the sides differ by at most one player). Everybody
/// taps (`{type: 'tap'}`); each tap drags the rope towards that team's side by
/// an amount shared out over the team. Pull the rope past your end line to
/// win the round, or have it on your side when the 30 s clock runs out. First
/// team to win 2 rounds takes the match.
///
/// Team 0 pulls towards -1, team 1 towards +1. Phases: `countdown`, `play`,
/// `end`, `over`.
class TugOfWarLogic extends GameLogic {
  TugOfWarLogic(List<PlayerInfo> players, int seed, {int? roundsToWin}) {
    final order = [for (final p in players) p.id]..shuffle(Random(seed));
    for (final (i, id) in order.indexed) {
      _team[id] = i % 2;
    }
    _target = (roundsToWin ?? TugOfWar.defaultRounds).clamp(1, 5);
    _tiebreak = Random(seed);
    _left = TugOfWar.firstCountdown;
  }

  final Map<String, int> _team = {};
  final Map<String, int> _taps = {}; // this round
  final Map<String, List<double>> _recent = {}; // tap times, last second
  late final int _target;
  late final Random _tiebreak;
  final List<int> _wins = [0, 0];
  String _phase = 'countdown';
  double _left = 0;
  double _clock = TugOfWar.roundSeconds;
  double _now = 0;
  double _pos = 0;
  int _round = 1;
  int _roundWinner = -1;
  GameResult? _result;

  @override
  GameResult? get result => _result;

  int _size(int team) => _team.values.where((t) => t == team).length;

  @override
  void onAction(String playerId, Map<String, dynamic> action) {
    if (_result != null) throw const InvalidActionException('Game is over');
    final team = _team[playerId];
    if (team == null) throw const InvalidActionException('Not in this game');
    if (action['type'] != 'tap') {
      throw const InvalidActionException('Unknown action');
    }
    if (_phase != 'play') return; // an early tap is just lost, not an error
    final recent = _recent.putIfAbsent(playerId, () => []);
    recent.removeWhere((t) => t < _now - 1);
    if (recent.length >= TugOfWar.maxTapsPerSecond) return;
    recent.add(_now);
    _taps.update(playerId, (n) => n + 1, ifAbsent: () => 1);
    final step = TugOfWar.pull / _size(team);
    _pos = (_pos + (team == 0 ? -step : step)).clamp(-1.0, 1.0);
    if (_pos.abs() >= 1) _endRound(team);
  }

  @override
  void tick(Duration dt) {
    if (_result != null) return;
    var left = dt.inMicroseconds / 1e6;
    while (left > 0 && _result == null) {
      final step = min(left, 1 / 60);
      _advance(step);
      left -= step;
    }
  }

  void _advance(double dt) {
    _now += dt;
    switch (_phase) {
      case 'countdown':
        _left -= dt;
        if (_left <= 0) {
          _phase = 'play';
          _clock = TugOfWar.roundSeconds;
          _left = 0;
        }
      case 'play':
        _clock -= dt;
        if (_clock <= 0) {
          _clock = 0;
          // Whoever has the rope on their side; dead centre goes to the team
          // that tapped more, then to luck.
          final int team;
          if (_pos != 0) {
            team = _pos < 0 ? 0 : 1;
          } else {
            int tapsOf(int t) => _taps.entries
                .where((e) => _team[e.key] == t)
                .fold(0, (a, e) => a + e.value);
            final a = tapsOf(0), b = tapsOf(1);
            team = a == b ? _tiebreak.nextInt(2) : (a > b ? 0 : 1);
          }
          _endRound(team);
        }
      case 'end':
        _left -= dt;
        if (_left <= 0) _nextRound();
    }
  }

  void _endRound(int team) {
    _roundWinner = team;
    _wins[team]++;
    _phase = 'end';
    _left = TugOfWar.endSeconds;
    if (_wins[team] >= _target) {
      _result = GameResult(winners: [
        for (final e in _team.entries)
          if (e.value == team) e.key,
      ]);
    }
  }

  void _nextRound() {
    _round++;
    _roundWinner = -1;
    _pos = 0;
    _taps.clear();
    _recent.clear();
    _phase = 'countdown';
    _left = TugOfWar.laterCountdown;
  }

  @override
  void onPlayerLeft(String playerId) {
    if (_result != null) return;
    final team = _team.remove(playerId);
    _taps.remove(playerId);
    _recent.remove(playerId);
    if (team == null) return;
    if (_size(team) == 0) {
      final other = 1 - team;
      _result = GameResult(winners: [
        for (final e in _team.entries)
          if (e.value == other) e.key,
      ], reason: 'opponent_left');
    }
  }

  @override
  Map<String, dynamic> stateFor(String playerId) => {
        'phase': _result != null ? 'over' : _phase,
        'left': _left,
        'clock': _clock,
        'round': _round,
        'target': _target,
        'wins': [..._wins],
        'pos': _pos,
        'teams': {..._team},
        'taps': {..._taps},
        'roundWinner': _roundWinner,
      };
}
