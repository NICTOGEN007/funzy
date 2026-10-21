import 'package:funzy_core/funzy_core.dart';

import 'logic.dart';

class SnakesLadders extends GameDefinition {
  const SnakesLadders();

  @override
  String get id => 'snakesladders';
  @override
  String get name => 'Snakes & Ladders';
  @override
  int get minPlayers => 2;
  @override
  int get maxPlayers => 8;
  @override
  SyncMode get syncMode => SyncMode.turnBased;

  @override
  GameLogic createLogic(
    List<PlayerInfo> players,
    int seed,
    Map<String, dynamic> options,
  ) =>
      SnakesLaddersLogic(players, seed);
}
