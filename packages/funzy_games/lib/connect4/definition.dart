import 'package:funzy_core/funzy_core.dart';

import 'logic.dart';

class Connect4 extends GameDefinition {
  const Connect4();

  @override
  String get id => 'connect4';
  @override
  String get name => 'Connect 4';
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
      Connect4Logic(players, seed);
}
