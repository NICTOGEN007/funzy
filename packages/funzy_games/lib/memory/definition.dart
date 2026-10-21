import 'package:funzy_core/funzy_core.dart';

import 'logic.dart';

class MemoryMatch extends GameDefinition {
  const MemoryMatch();

  @override
  String get id => 'memory';
  @override
  String get name => 'Memory Match';
  @override
  int get minPlayers => 2;
  @override
  int get maxPlayers => 6;

  /// Turn-based in spirit, but a mismatched pair has to flip back on its own,
  /// which needs the host's clock; a slow tick is plenty for that.
  @override
  SyncMode get syncMode => SyncMode.realtime;
  @override
  int get tickHz => 10;

  @override
  GameLogic createLogic(
    List<PlayerInfo> players,
    int seed,
    Map<String, dynamic> options,
  ) =>
      MemoryLogic(players, seed, mode: MemoryBoard.modeFor(options['mode']));
}
