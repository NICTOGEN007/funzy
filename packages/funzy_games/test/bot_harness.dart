import 'package:funzy_core/funzy_core.dart';

/// Plays [brains] against each other on the real rules, with no room or
/// timers, and returns how it ended. An action the rules reject throws, so a
/// bot that cheats or gets confused fails loudly.
class Played {
  Played(this.result, this.steps, this.names);

  final GameResult result;
  final int steps;

  /// The brain labels, by player id.
  final Map<String, String> names;

  /// The label of the winner, or null for a draw.
  String? get winner =>
      result.winners.length == 1 ? names[result.winners.first] : null;
}

Future<Played> playBots(
  GameLogic Function(List<PlayerInfo> players, int seed) makeLogic,
  Map<String, BotBrain> brains, {
  int seed = 1,
  int maxSteps = 20000,
}) async {
  final players = [
    for (final id in brains.keys) PlayerInfo(id: id, name: id),
  ];
  final logic = makeLogic(players, seed);
  for (final b in brains.values) {
    b.reset();
  }
  var steps = 0;
  while (logic.result == null) {
    if (++steps > maxSteps) {
      throw StateError('game did not finish in $maxSteps steps');
    }
    var acted = false;
    for (final e in brains.entries) {
      final state = logic.stateFor(e.key);
      e.value.observe(state, e.key);
      if (!e.value.wantsToAct(state, e.key)) continue;
      final action = await e.value.decide(state, e.key);
      if (action == null) continue;
      logic.onAction(e.key, action);
      acted = true;
      break;
    }
    // Games with clocks (Memory's peek) move on by themselves.
    if (!acted) logic.tick(const Duration(milliseconds: 100));
  }
  return Played(logic.result!, steps, {for (final id in brains.keys) id: id});
}

/// Like [playBots] for games that run on a clock: steps the rules by [dt]
/// seconds, and after each step every brain looks at its own view and acts.
Future<Played> playRealtime(
  GameLogic Function(List<PlayerInfo> players, int seed) makeLogic,
  Map<String, BotBrain> brains, {
  int seed = 1,
  double dt = 1 / 30,
  double maxSeconds = 900,
}) async {
  final players = [
    for (final id in brains.keys) PlayerInfo(id: id, name: id),
  ];
  final logic = makeLogic(players, seed);
  for (final b in brains.values) {
    b.reset();
  }
  var steps = 0;
  final step = Duration(microseconds: (dt * 1e6).round());
  while (logic.result == null) {
    if (steps * dt > maxSeconds) {
      throw StateError('game did not finish in $maxSeconds seconds');
    }
    steps++;
    for (final e in brains.entries) {
      final state = logic.stateFor(e.key);
      e.value.observe(state, e.key);
      if (!e.value.wantsToAct(state, e.key)) continue;
      final action = await e.value.decide(state, e.key);
      if (action != null) logic.onAction(e.key, action);
    }
    logic.tick(step);
  }
  return Played(logic.result!, steps, {for (final id in brains.keys) id: id});
}
