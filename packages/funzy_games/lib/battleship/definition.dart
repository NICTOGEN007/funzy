import 'package:funzy_core/funzy_core.dart';

import 'logic.dart';

class Battleship extends GameDefinition {
  const Battleship();

  @override
  String get id => 'battleship';
  @override
  String get name => 'Battleship';
  @override
  int get minPlayers => 2;
  @override
  int get maxPlayers => 2;
  @override
  SyncMode get syncMode => SyncMode.turnBased;

  @override
  GameLogic createLogic(
    List<PlayerInfo> players,
    int seed,
    Map<String, dynamic> options,
  ) =>
      BattleshipLogic(players, seed);
}
