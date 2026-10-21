import 'package:funzy_core/funzy_core.dart';

import 'logic.dart';

class SnakeBattle extends GameDefinition {
  const SnakeBattle();

  @override
  String get id => 'snakebattle';
  @override
  String get name => 'Snake Battle';
  @override
  int get minPlayers => 2;
  @override
  int get maxPlayers => 6;
  @override
  SyncMode get syncMode => SyncMode.realtime;

  @override
  bool get pauseWhenDisconnected => true;

  @override
  GameLogic createLogic(
    List<PlayerInfo> players,
    int seed,
    Map<String, dynamic> options,
  ) =>
      SnakeBattleLogic(players, seed, options);
}
